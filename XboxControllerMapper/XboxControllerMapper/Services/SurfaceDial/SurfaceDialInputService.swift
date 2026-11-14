import Combine
import CoreGraphics
import Foundation
import IOKit
import IOKit.hid

// MARK: - Service (MainActor wiring)

/// Owns the Surface Dial's lifecycle, mirroring `FootPedalInputService`:
/// starts HID I/O once Input Monitoring is granted and mapping is enabled,
/// stops it (releasing a held press and the exclusive seize) when mapping is
/// disabled or the app quits, and forwards presses and rotation taps into
/// `ControllerService` like any other controller input.
@MainActor
final class SurfaceDialInputService {
	private let controllerService: ControllerService
	private let mappingEngine: MappingEngine
	private let hardwareMonitoringEnabled: Bool
	private var session: SurfaceDialHIDSession?
	private var mappingEnabled = true
	private var mappingEnabledCancellable: AnyCancellable?

	init(controllerService: ControllerService, mappingEngine: MappingEngine, hardwareMonitoringEnabled: Bool = true) {
		self.controllerService = controllerService
		self.mappingEngine = mappingEngine
		self.hardwareMonitoringEnabled = hardwareMonitoringEnabled && !AppRuntime.isRunningTests
	}

	func bindMappingEnabled<P: Publisher>(_ publisher: P) where P.Output == Bool, P.Failure == Never {
		mappingEnabledCancellable = publisher
			.removeDuplicates()
			.receive(on: DispatchQueue.main)
			.sink { [weak self] enabled in
				self?.setMappingEnabled(enabled)
			}
	}

	/// Opening the Dial needs Input Monitoring; callers re-invoke this when the
	/// permission is granted. Idempotent.
	func startIfPermitted() {
		guard hardwareMonitoringEnabled,
			  mappingEnabled,
			  session == nil,
			  SystemPermission.inputMonitoringGranted else { return }

		let controllerService = controllerService
		let mappingEngine = mappingEngine
		let session = SurfaceDialHIDSession(
			onButton: { button, pressed in
				controllerService.handleSurfaceDialInput(button: button, pressed: pressed)
			},
			binding: { button in
				SurfaceDialRotationBinding(mappingEngine.effectiveMappingInActiveProfile(for: button))
			},
			onConnectionChanged: { connected in
				DispatchQueue.main.async {
					MainActor.assumeIsolated {
						controllerService.setSurfaceDialConnected(connected)
					}
				}
			}
		)
		self.session = session
		session.start()
	}

	/// Releases a held press, unregisters callbacks, and closes/unseizes the
	/// Dial. Safe to call repeatedly.
	func stop() {
		guard let session else { return }
		self.session = nil
		session.stop()
		controllerService.setSurfaceDialConnected(false)
	}

	private func setMappingEnabled(_ enabled: Bool) {
		mappingEnabled = enabled
		if enabled {
			startIfPermitted()
		} else {
			stop()
		}
	}
}

// MARK: - HID session (dedicated run-loop thread)

/// All IOKit work for the Dial runs on one dedicated run-loop thread, so the
/// decoder is only touched from that thread and a press release never queues
/// behind a main-thread hitch.
nonisolated final class SurfaceDialHIDSession: @unchecked Sendable {
	typealias ButtonHandler = @Sendable (ControllerButton, Bool) -> Void
	typealias BindingQuery = @Sendable (ControllerButton) -> SurfaceDialRotationBinding
	typealias ConnectionHandler = @Sendable (Bool) -> Void

	private static let minimumReportBufferSize = 16
	private static let runLoop = DedicatedHIDRunLoop(threadName: "ControllerKeys Surface Dial HID")
	private static let glideFrameInterval: CFTimeInterval = 1.0 / 120
	/// Haptic writes block for a BLE connection interval (~30 ms measured),
	/// so they run here, never on the HID thread ahead of the scroll.
	private static let hapticQueue = DispatchQueue(label: "ControllerKeys Surface Dial haptics", qos: .userInteractive)

	private let onButton: ButtonHandler
	private let binding: BindingQuery
	private let onConnectionChanged: ConnectionHandler

	private struct OpenDevice {
		let device: IOHIDDevice
		let reportBuffer: UnsafeMutablePointer<UInt8>
		let reportBufferSize: Int
	}

	// Run-loop-thread state. One Dial at a time: a second one is ignored.
	private var manager: IOHIDManager?
	private var callbackContext: UnsafeMutableRawPointer?
	private var open: OpenDevice?
	private var decoder = SurfaceDialReportDecoder()
	private var scrollModel = SurfaceDialScrollModel()
	private var glideTimer: CFRunLoopTimer?
	private var pixelRemainder: Double = 0
	/// A press that caught a glide; its release is swallowed too.
	private var pressCaughtGlide = false
	private let hapticLock = NSLock()
	private var hapticInFlight = false
	private var hapticQueued = false

	init(onButton: @escaping ButtonHandler, binding: @escaping BindingQuery, onConnectionChanged: @escaping ConnectionHandler) {
		self.onButton = onButton
		self.binding = binding
		self.onConnectionChanged = onConnectionChanged
	}

	func start() {
		Self.runLoop.perform { [self] in
			startOnRunLoop()
		}
	}

	/// Blocks until teardown has run on the HID thread, so the Dial is
	/// unseized and a held press released before this returns.
	func stop() {
		let completed = Self.runLoop.performAndWait { [self] in
			stopOnRunLoop()
		}
		if !completed {
			NSLog("[ControllerKeys] Surface Dial HID teardown timed out; it will finish on the HID thread")
		}
	}

	// MARK: Lifecycle (HID thread)

	private func startOnRunLoop() {
		guard manager == nil else { return }

		let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
		let context = Unmanaged.passRetained(SurfaceDialHIDCallbackBox(session: self)).toOpaque()
		self.manager = manager
		self.callbackContext = context

		IOHIDManagerSetDeviceMatching(manager, [
			kIOHIDVendorIDKey: SurfaceDialIdentity.vendorID,
			kIOHIDProductIDKey: SurfaceDialIdentity.productID,
		] as CFDictionary)
		IOHIDManagerRegisterDeviceMatchingCallback(manager, surfaceDialDeviceMatchedCallback, context)
		IOHIDManagerRegisterDeviceRemovalCallback(manager, surfaceDialDeviceRemovedCallback, context)
		IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)

		if let matched = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
			for device in matched {
				deviceMatched(device)
			}
		}
	}

	private func stopOnRunLoop() {
		stopGlide()
		if let open {
			deliver(decoder.reset())
			teardown(open, close: true)
			self.open = nil
			onConnectionChanged(false)
		}

		if let manager {
			IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
			IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
			IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		}
		manager = nil

		if let callbackContext {
			Unmanaged<SurfaceDialHIDCallbackBox>.fromOpaque(callbackContext).release()
		}
		callbackContext = nil
	}

	// MARK: Device matching (HID thread)

	fileprivate func deviceMatched(_ device: IOHIDDevice) {
		guard let callbackContext, open == nil, SurfaceDialIdentity.matches(device: device) else { return }

		let maxReportSize = IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 0
		let bufferSize = max(Self.minimumReportBufferSize, maxReportSize)
		let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
		buffer.initialize(repeating: 0, count: bufferSize)

		IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, surfaceDialInputReportCallback, callbackContext)

		// Exclusive open: macOS gives the Dial no behavior of its own, and a
		// refused seize means another process (usually Karabiner-Elements)
		// already holds it.
		let openResult = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
		guard openResult == kIOReturnSuccess else {
			NSLog(
				"[ControllerKeys] Surface Dial open returned 0x%08X; if Karabiner-Elements is running, turn off Modify events for \"Surface Dial\" in Karabiner → Devices",
				openResult
			)
			IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, nil, nil)
			IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
			buffer.deallocate()
			return
		}

		open = OpenDevice(device: device, reportBuffer: buffer, reportBufferSize: bufferSize)
		let fine = setStepsPerTurn(SurfaceDialResolution.fineStepsPerTurn, on: device)
		decoder = SurfaceDialReportDecoder(ticksPerDetent: fine ? SurfaceDialResolution.fineTicksPerDetent : 1)
		NSLog("[ControllerKeys] Surface Dial opened (%@ resolution)", fine ? "fine" : "standard")
		onConnectionChanged(true)
	}

	fileprivate func deviceRemoved(_ device: IOHIDDevice) {
		guard let open, open.device == device else { return }
		stopGlide()
		deliver(decoder.reset())
		// The device is already gone; closing would just fail.
		teardown(open, close: false)
		self.open = nil
		NSLog("[ControllerKeys] Surface Dial disconnected")
		onConnectionChanged(false)
	}

	/// Sets the Dial's rotation resolution and confirms it took. Fine
	/// resolution is what lets a small turn back catch a glide.
	@discardableResult
	private func setStepsPerTurn(_ steps: Int, on device: IOHIDDevice) -> Bool {
		func readFeature() -> [UInt8]? {
			var buffer = [UInt8](repeating: 0, count: 16)
			var length = CFIndex(buffer.count)
			let result = IOHIDDeviceGetReport(
				device, kIOHIDReportTypeFeature, CFIndex(SurfaceDialResolution.featureReportID), &buffer, &length
			)
			return result == kIOReturnSuccess ? Array(buffer.prefix(length)) : nil
		}
		guard let current = readFeature(),
			  let updated = SurfaceDialResolution.report(current, settingStepsPerTurn: steps) else { return false }
		if updated != current {
			IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(updated[0]), updated, updated.count)
		}
		return readFeature().flatMap(SurfaceDialResolution.stepsPerTurn(in:)) == steps
	}

	private func teardown(_ open: OpenDevice, close: Bool) {
		IOHIDDeviceRegisterInputReportCallback(open.device, open.reportBuffer, open.reportBufferSize, nil, nil)
		if close {
			// Leave the Dial as other apps expect it.
			setStepsPerTurn(SurfaceDialResolution.standardStepsPerTurn, on: open.device)
			IOHIDDeviceClose(open.device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
		}
		IOHIDDeviceUnscheduleFromRunLoop(open.device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		open.reportBuffer.deallocate()
	}

	// MARK: Input (HID thread)

	fileprivate func handleInputReport(report: UnsafeMutablePointer<UInt8>, length: Int) {
		guard open != nil, length > 0 else { return }
		deliver(decoder.process(report: Array(UnsafeBufferPointer(start: report, count: length))))
	}

	private func deliver(_ events: [SurfaceDialReportDecoder.Event]) {
		let now = CFAbsoluteTimeGetCurrent()
		for event in events {
			switch event {
			case .press(true) where scrollModel.isGliding:
				// Pressing during a glide just stops it, like touching a
				// trackpad to stop momentum; Press doesn't fire.
				stopGlide()
				pressCaughtGlide = true
			case .press(false) where pressCaughtGlide:
				pressCaughtGlide = false
			case .press(let pressed):
				onButton(.surfaceDialPress, pressed)
			case .turnedBack:
				// A small turn against a glide catches it, well before the
				// turn adds up to a detent.
				if scrollModel.isGliding { stopGlide() }
			case .motion(let ticks):
				scrollModel.motion(ticks: ticks, ticksPerDetent: decoder.ticksPerDetent, at: now)
			case .rotate(let detents):
				let button = SurfaceDialRotationRouter.button(forDetents: detents)
				for output in SurfaceDialRotationRouter.route(detents: detents, binding: binding(button)) {
					switch output {
					case .tap(let button):
						onButton(button, true)
						onButton(button, false)
						if SurfaceDialSettings.hapticDetentsEnabled { playClick() }
					case .scroll(let scrollDetents):
						scroll(detents: scrollDetents, at: now)
					}
				}
			}
		}
	}

	/// A haptic click on each step, like the Dial's detents on Windows. Sent
	/// after the step's input, off the HID thread; clicks requested while one
	/// is in flight collapse into a single follow-up so they never back up.
	private func playClick() {
		guard let device = open?.device else { return }
		let shouldStart = hapticLock.withLock {
			if hapticInFlight {
				hapticQueued = true
				return false
			}
			hapticInFlight = true
			return true
		}
		guard shouldStart else { return }
		Self.hapticQueue.async { [self] in
			let report = SurfaceDialHaptics.clickReport()
			repeat {
				IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(report[0]), report, report.count)
			} while hapticLock.withLock({
				guard hapticQueued else {
					hapticInFlight = false
					return false
				}
				hapticQueued = false
				return true
			})
		}
	}

	// MARK: Scrolling (HID thread)

	/// Unmapped or plain-scroll detents: discrete steps when turned slowly,
	/// smooth accelerated gliding when spun (`SurfaceDialScrollModel`).
	private func scroll(detents: Int, at now: Double) {
		for _ in 0..<abs(detents) {
			postPixels(scrollModel.detent(direction: detents > 0 ? 1 : -1, at: now))
		}
		if scrollModel.isGliding { startGlide() }
		if SurfaceDialSettings.hapticDetentsEnabled { playClick() }
	}

	private func startGlide() {
		guard glideTimer == nil else { return }
		let timer = CFRunLoopTimerCreateWithHandler(
			kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + Self.glideFrameInterval, Self.glideFrameInterval, 0, 0
		) { [weak self] _ in
			guard let self else { return }
			self.postPixels(self.scrollModel.frame(at: CFAbsoluteTimeGetCurrent()))
			if !self.scrollModel.isGliding { self.invalidateGlideTimer() }
		}
		glideTimer = timer
		CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .defaultMode)
	}

	private func invalidateGlideTimer() {
		if let glideTimer { CFRunLoopTimerInvalidate(glideTimer) }
		glideTimer = nil
	}

	private func stopGlide() {
		invalidateGlideTimer()
		scrollModel.reset()
		pixelRemainder = 0
	}

	/// Posts a continuous (trackpad-style, pixel-precise) scroll. Positive
	/// moves the page down, which is a negative wheel delta. A dial has no
	/// finger direction to follow, so natural scrolling doesn't apply.
	private func postPixels(_ pixels: Double) {
		pixelRemainder += pixels
		let whole = pixelRemainder.rounded(.towardZero)
		guard whole != 0 else { return }
		pixelRemainder -= whole
		let delta = Int32(-whole)
		guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0) else { return }
		event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
		event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(delta))
		event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(delta))
		event.post(tap: .cghidEventTap)
	}
}

// MARK: - IOKit C callbacks

/// Weak box handed to IOKit as callback context, so a late callback can never
/// touch a deallocated session.
nonisolated private final class SurfaceDialHIDCallbackBox {
	weak var session: SurfaceDialHIDSession?
	init(session: SurfaceDialHIDSession) { self.session = session }
}

nonisolated private func surfaceDialSession(from context: UnsafeMutableRawPointer?) -> SurfaceDialHIDSession? {
	guard let context else { return nil }
	return Unmanaged<SurfaceDialHIDCallbackBox>.fromOpaque(context).takeUnretainedValue().session
}

nonisolated private func surfaceDialDeviceMatchedCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	device: IOHIDDevice
) {
	surfaceDialSession(from: context)?.deviceMatched(device)
}

nonisolated private func surfaceDialDeviceRemovedCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	device: IOHIDDevice
) {
	surfaceDialSession(from: context)?.deviceRemoved(device)
}

nonisolated private func surfaceDialInputReportCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	type: IOHIDReportType,
	reportID: UInt32,
	report: UnsafeMutablePointer<UInt8>,
	reportLength: CFIndex
) {
	guard result == kIOReturnSuccess else { return }
	surfaceDialSession(from: context)?.handleInputReport(report: report, length: Int(reportLength))
}
