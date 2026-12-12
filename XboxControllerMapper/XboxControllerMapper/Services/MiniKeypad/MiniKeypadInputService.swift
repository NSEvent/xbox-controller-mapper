import Combine
import Foundation
import IOKit
import IOKit.hid

// MARK: - Service (MainActor wiring)

/// Owns the 3-key keypad's lifecycle, mirroring `FootPedalInputService`:
/// starts HID I/O once Input Monitoring is granted and mapping is enabled,
/// stops it (releasing held keys and restoring the keypad's native typing)
/// when mapping is disabled or the app quits, and forwards key edges into
/// `ControllerService` like any other controller input.
@MainActor
final class MiniKeypadInputService {
	private let controllerService: ControllerService
	private let hardwareMonitoringEnabled: Bool
	private var session: MiniKeypadHIDSession?
	/// Identifies the live session, so a connection callback queued by a
	/// stopped one (mapping toggled off and on) can't undo the new state.
	private var sessionGeneration = 0
	private var nativeKeyMap: MiniKeypadNativeKeyMap?
	private var mappingEnabled = true
	private var mappingEnabledCancellable: AnyCancellable?

	init(controllerService: ControllerService, hardwareMonitoringEnabled: Bool = true) {
		self.controllerService = controllerService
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

	/// Opening the keypad needs Input Monitoring; callers re-invoke this when
	/// the permission is granted. Idempotent.
	func startIfPermitted() {
		guard hardwareMonitoringEnabled,
			  mappingEnabled,
			  session == nil,
			  SystemPermission.inputMonitoringGranted else { return }

		let controllerService = controllerService
		sessionGeneration += 1
		let generation = sessionGeneration
		let session = MiniKeypadHIDSession(
			matching: MiniKeypadHIDDriverDescriptor().matchingCFArray,
			onEvent: { event in
				controllerService.handleMiniKeypadInput(event)
			},
			onConnectionChanged: { [weak self] connected in
				DispatchQueue.main.async {
					MainActor.assumeIsolated {
						self?.connectionChanged(connected, generation: generation)
					}
				}
			}
		)
		self.session = session
		session.start()
	}

	/// Releases held keys, closes the keypad and restores its native typing.
	/// Safe to call repeatedly.
	func stop() {
		guard let session else { return }
		self.session = nil
		session.stop()
		releaseNativeKeyMap()
		controllerService.setMiniKeypadConnected(false)
	}

	private func connectionChanged(_ connected: Bool, generation: Int) {
		// A late callback from a stopped session must not re-block the keys
		// or release the live session's block. `stop()` handles its own.
		guard session != nil, generation == sessionGeneration else { return }
		if connected {
			let map = nativeKeyMap ?? MiniKeypadNativeKeyMap()
			if !map.acquire() {
				NSLog("[ControllerKeys] Could not turn off the 3-key keypad's native keys; they may also type while mapped")
			}
			nativeKeyMap = map
		} else {
			releaseNativeKeyMap()
		}
		controllerService.setMiniKeypadConnected(connected)
	}

	private func releaseNativeKeyMap() {
		nativeKeyMap?.release()
		nativeKeyMap = nil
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

/// All IOKit work for the keypad runs on one dedicated run-loop thread, so the
/// decoders are only ever touched from that thread. A release report must
/// never queue behind a main-thread hitch, or a held key sticks down.
///
/// One USB keypad enumerates as two keyboard interfaces (boot + NKRO) that
/// share a location ID; both feed one decoder, keyed by that location, so two
/// keypads plugged in at once keep independent held state.
nonisolated final class MiniKeypadHIDSession: @unchecked Sendable {
	typealias EventHandler = @Sendable (MiniKeypadReportDecoder.Event) -> Void
	typealias ConnectionHandler = @Sendable (Bool) -> Void

	private static let minimumReportBufferSize = 64
	private static let runLoop = DedicatedHIDRunLoop(threadName: "ControllerKeys Mini Keypad HID")

	private let matching: CFArray
	private let onEvent: EventHandler
	private let onConnectionChanged: ConnectionHandler

	private struct OpenInterface {
		let device: IOHIDDevice
		let location: Int
		let openOptions: IOOptionBits
		let reportBuffer: UnsafeMutablePointer<UInt8>
		let reportBufferSize: Int
	}

	// Run-loop-thread state.
	private var manager: IOHIDManager?
	private var callbackContext: UnsafeMutableRawPointer?
	private var interfaces: [OpenInterface] = []
	private var decoders: [Int: MiniKeypadReportDecoder] = [:]

	init(
		matching: CFArray,
		onEvent: @escaping EventHandler,
		onConnectionChanged: @escaping ConnectionHandler
	) {
		self.matching = matching
		self.onEvent = onEvent
		self.onConnectionChanged = onConnectionChanged
	}

	func start() {
		Self.runLoop.perform { [self] in
			startOnRunLoop()
		}
	}

	/// Blocks until teardown has run on the HID thread, so every held key is
	/// released before this returns.
	func stop() {
		let completed = Self.runLoop.performAndWait { [self] in
			stopOnRunLoop()
		}
		if !completed {
			NSLog("[ControllerKeys] Mini keypad HID teardown timed out; it will finish on the HID thread")
		}
	}

	// MARK: Lifecycle (HID thread)

	private func startOnRunLoop() {
		guard manager == nil else { return }

		let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
		let context = Unmanaged.passRetained(MiniKeypadHIDCallbackBox(session: self)).toOpaque()
		self.manager = manager
		self.callbackContext = context

		IOHIDManagerSetDeviceMatchingMultiple(manager, matching)
		IOHIDManagerRegisterDeviceMatchingCallback(manager, miniKeypadDeviceMatchedCallback, context)
		IOHIDManagerRegisterDeviceRemovalCallback(manager, miniKeypadDeviceRemovedCallback, context)
		IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)

		if let matched = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
			for device in matched {
				deviceMatched(device)
			}
		}
	}

	private func stopOnRunLoop() {
		let wasConnected = !interfaces.isEmpty
		for location in decoders.keys.sorted() {
			deliver(decoders[location]?.reset() ?? [])
		}
		decoders.removeAll()
		for interface in interfaces {
			teardown(interface, close: true)
		}
		interfaces.removeAll()

		if let manager {
			IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
			IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
			IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		}
		manager = nil

		if let callbackContext {
			Unmanaged<MiniKeypadHIDCallbackBox>.fromOpaque(callbackContext).release()
		}
		callbackContext = nil

		if wasConnected {
			onConnectionChanged(false)
		}
	}

	// MARK: Device matching (HID thread)

	fileprivate func deviceMatched(_ device: IOHIDDevice) {
		// Only the keyboard interfaces; the vendor configuration channel
		// carries no key presses.
		guard let callbackContext,
			  MiniKeypadIdentity.matches(device: device),
			  IOHIDDeviceConformsTo(device, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)),
			  !interfaces.contains(where: { $0.device == device }) else { return }

		let location = IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? Int ?? 0
		let maxReportSize = IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 0
		let bufferSize = max(Self.minimumReportBufferSize, maxReportSize)
		let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
		buffer.initialize(repeating: 0, count: bufferSize)

		// Keyboards refuse a seize without root (0xE00002C1), so this is
		// normally a shared open with native typing turned off by
		// `MiniKeypadNativeKeyMap`. A refused shared open (0xE00002C5) means
		// another process, usually Karabiner-Elements, holds the keypad.
		var openOptions = IOOptionBits(kIOHIDOptionsTypeSeizeDevice)
		var openResult = IOHIDDeviceOpen(device, openOptions)
		if openResult != kIOReturnSuccess {
			openOptions = IOOptionBits(kIOHIDOptionsTypeNone)
			openResult = IOHIDDeviceOpen(device, openOptions)
		}
		guard openResult == kIOReturnSuccess else {
			NSLog(
				"[ControllerKeys] 3-key keypad open returned 0x%08X; if Karabiner-Elements is running, turn off Modify events for \"MK321U\" in Karabiner → Devices",
				openResult
			)
			buffer.deallocate()
			return
		}

		IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, miniKeypadInputReportCallback, callbackContext)

		interfaces.append(OpenInterface(
			device: device,
			location: location,
			openOptions: openOptions,
			reportBuffer: buffer,
			reportBufferSize: bufferSize
		))
		if decoders[location] == nil {
			decoders[location] = MiniKeypadReportDecoder()
		}
		NSLog("[ControllerKeys] 3-key keypad interface opened (%d open)", interfaces.count)
		// Announced per interface, not just the first, so the native key map
		// also covers an interface (or a second keypad) that enumerates later.
		onConnectionChanged(true)
	}

	fileprivate func deviceRemoved(_ device: IOHIDDevice) {
		guard let index = interfaces.firstIndex(where: { $0.device == device }) else { return }
		let removed = interfaces.remove(at: index)
		// The device is already gone; closing would just fail.
		teardown(removed, close: false)
		if !interfaces.contains(where: { $0.location == removed.location }) {
			var decoder = decoders.removeValue(forKey: removed.location)
			deliver(decoder?.reset() ?? [])
		}
		guard interfaces.isEmpty else { return }
		NSLog("[ControllerKeys] 3-key keypad disconnected")
		onConnectionChanged(false)
	}

	private func teardown(_ interface: OpenInterface, close: Bool) {
		IOHIDDeviceRegisterInputReportCallback(interface.device, interface.reportBuffer, interface.reportBufferSize, nil, nil)
		if close {
			IOHIDDeviceClose(interface.device, interface.openOptions)
		}
		IOHIDDeviceUnscheduleFromRunLoop(interface.device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		interface.reportBuffer.deallocate()
	}

	// MARK: Input (HID thread)

	fileprivate func handleInputReport(
		from sender: UnsafeMutableRawPointer?,
		reportID: UInt32,
		report: UnsafeMutablePointer<UInt8>,
		length: Int
	) {
		guard length > 0,
			  let interface = interfaces.first(where: { Unmanaged.passUnretained($0.device).toOpaque() == sender })
				?? (interfaces.count == 1 ? interfaces.first : nil) else { return }
		let bytes = Array(UnsafeBufferPointer(start: report, count: length))
		guard var decoder = decoders[interface.location] else { return }
		let events = decoder.process(report: bytes, reportID: reportID)
		decoders[interface.location] = decoder
		deliver(events)
	}

	private func deliver(_ events: [MiniKeypadReportDecoder.Event]) {
		for event in events {
			onEvent(event)
		}
	}
}

// MARK: - IOKit C callbacks

/// Weak box handed to IOKit as callback context, so a late callback can never
/// touch a deallocated session.
nonisolated private final class MiniKeypadHIDCallbackBox {
	weak var session: MiniKeypadHIDSession?
	init(session: MiniKeypadHIDSession) { self.session = session }
}

nonisolated private func miniKeypadSession(from context: UnsafeMutableRawPointer?) -> MiniKeypadHIDSession? {
	guard let context else { return nil }
	return Unmanaged<MiniKeypadHIDCallbackBox>.fromOpaque(context).takeUnretainedValue().session
}

nonisolated private func miniKeypadDeviceMatchedCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	device: IOHIDDevice
) {
	miniKeypadSession(from: context)?.deviceMatched(device)
}

nonisolated private func miniKeypadDeviceRemovedCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	device: IOHIDDevice
) {
	miniKeypadSession(from: context)?.deviceRemoved(device)
}

nonisolated private func miniKeypadInputReportCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	type: IOHIDReportType,
	reportID: UInt32,
	report: UnsafeMutablePointer<UInt8>,
	reportLength: CFIndex
) {
	guard result == kIOReturnSuccess else { return }
	miniKeypadSession(from: context)?.handleInputReport(
		from: sender,
		reportID: reportID,
		report: report,
		length: Int(reportLength)
	)
}
