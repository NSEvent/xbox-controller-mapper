import CoreGraphics
import Foundation
import IOKit
import IOKit.hid

/// All HID++ I/O for MX Master mice, on one dedicated run-loop thread.
///
/// The mouse is opened shared, never seized, so the pointer never depends on
/// ControllerKeys. Left/right click are handled by `MXMasterClickTap`. Requests are synchronous: the
/// session spins its own run loop in a private mode until the reply arrives,
/// and only from blocks queued with `perform` (never from inside an IOKit
/// callback, whose source can't re-fire while it is still running).
nonisolated final class MXMasterHIDPPSession: @unchecked Sendable {
	typealias ButtonHandler = @Sendable (ControllerButton, Bool) -> Void
	typealias BindingQuery = @Sendable (ControllerButton) -> Bool
	typealias ConnectionHandler = @Sendable (Bool) -> Void

	private static let runLoop = DedicatedHIDRunLoop(threadName: "ControllerKeys MX Master HID")
	private static let requestMode = "ControllerKeysMXMasterHIDPPRequest" as CFString
	private static let requestTimeout: CFTimeInterval = 0.5
	private static let reportBufferSize = 64
	/// A Bluetooth mouse that sleeps can drop its volatile diversion without
	/// re-enumerating; the first report after this much silence re-applies it.
	private static let idleReapplyInterval: CFAbsoluteTime = 45
	/// Backstop for resets no notification announces (receivers only send
	/// connect notifications when a host enables them).
	private static let verifyInterval: CFTimeInterval = 30
	/// Receivers often hold only a keyboard; don't keep polling them.
	private static let rediscoveryInterval: CFAbsoluteTime = 300

	private let onButton: ButtonHandler
	private let hasBinding: BindingQuery
	private let onConnectionChanged: ConnectionHandler

	private final class Endpoint {
		let device: IOHIDDevice
		let connection: MXMasterIdentity.Connection
		let reportBuffer: UnsafeMutablePointer<UInt8>
		var deviceIndex: UInt8
		var features: [HIDPP.Feature: UInt8] = [:]
		var divertableControls = Set<HIDPP.ControlID>()
		var dpiRange = MXMasterSettings.dpiRange
		var dpiStep = MXMasterSettings.dpiStep
		var originalWheelMode: HIDPP.WheelMode?
		var originalThumbWheel: HIDPP.ThumbWheelReporting?

		/// The user's reverse setting, else whatever the mouse already had.
		func invertsVerticalWheel(_ settings: MXMasterSettings) -> Bool {
			settings.invertVerticalWheel ?? originalWheelMode?.contains(.inverted) ?? false
		}

		func invertsThumbWheel(_ settings: MXMasterSettings) -> Bool {
			settings.invertThumbWheel ?? originalThumbWheel?.inverted ?? false
		}
		var appliedPlan: MXMasterDevicePlan?
		var tracker = MXMasterControlTracker()
		/// Held buttons whose press was given the mouse's native behavior.
		var nativeHeld = Set<ControllerButton>()
		var wheelRouter = MXMasterWheelRouter()
		var lastReportTime = CFAbsoluteTimeGetCurrent()
		var lastDiscoveryTime: CFAbsoluteTime = 0
		var loggedMissingMouse = false
		var isReady = false

		init(device: IOHIDDevice, connection: MXMasterIdentity.Connection) {
			self.device = device
			self.connection = connection
			self.deviceIndex = connection == .bluetooth ? HIDPP.directDeviceIndex : 1
			reportBuffer = .allocate(capacity: MXMasterHIDPPSession.reportBufferSize)
			reportBuffer.initialize(repeating: 0, count: MXMasterHIDPPSession.reportBufferSize)
		}
	}

	// Run-loop-thread state.
	private var manager: IOHIDManager?
	private var verifyTimer: CFRunLoopTimer?
	private var callbackContext: UnsafeMutableRawPointer?
	private var endpoints: [Endpoint] = []
	private var plan: MXMasterDevicePlan
	private var pendingReply: (endpoint: Endpoint, featureIndex: UInt8, function: UInt8, reply: HIDPP.Reply?)?

	init(
		plan: MXMasterDevicePlan,
		onButton: @escaping ButtonHandler,
		hasBinding: @escaping BindingQuery,
		onConnectionChanged: @escaping ConnectionHandler
	) {
		self.plan = plan
		self.onButton = onButton
		self.hasBinding = hasBinding
		self.onConnectionChanged = onConnectionChanged
	}

	func start() {
		Self.runLoop.perform { [self] in startOnRunLoop() }
	}

	func update(plan: MXMasterDevicePlan) {
		Self.runLoop.perform { [self] in
			self.plan = plan
			for endpoint in endpoints where endpoint.isReady {
				apply(plan, to: endpoint)
			}
		}
	}

	/// Blocks until every diverted control is handed back to the mouse and
	/// held controls are released.
	func stop() {
		let completed = Self.runLoop.performAndWait { [self] in stopOnRunLoop() }
		if !completed {
			NSLog("[ControllerKeys] MX Master HID teardown timed out; it will finish on the HID thread")
		}
	}

	// MARK: Lifecycle (HID thread)

	private func startOnRunLoop() {
		guard manager == nil else { return }
		let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
		let context = Unmanaged.passRetained(MXMasterHIDCallbackBox(session: self)).toOpaque()
		self.manager = manager
		callbackContext = context

		IOHIDManagerSetDeviceMatchingMultiple(manager, MXMasterIdentity.matchingCriteria as CFArray)
		IOHIDManagerRegisterDeviceMatchingCallback(manager, mxMasterDeviceMatchedCallback, context)
		IOHIDManagerRegisterDeviceRemovalCallback(manager, mxMasterDeviceRemovedCallback, context)
		// Devices are serviced in default mode and while a synchronous
		// request spins requestMode; timers and queued blocks only in default.
		CFRunLoopAddCommonMode(CFRunLoopGetCurrent(), CFRunLoopMode(Self.requestMode))
		IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)

		if let matched = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
			for device in matched {
				deviceMatched(device)
			}
		}

		let timer = CFRunLoopTimerCreateWithHandler(
			kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + Self.verifyInterval, Self.verifyInterval, 0, 0
		) { [weak self] _ in self?.verifyEndpoints() }
		CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, CFRunLoopMode.defaultMode)
		verifyTimer = timer
	}

	private func stopOnRunLoop() {
		if let verifyTimer { CFRunLoopTimerInvalidate(verifyTimer) }
		verifyTimer = nil
		let wasConnected = endpoints.contains(where: \.isReady)
		for endpoint in endpoints {
			releaseHeldControls(on: endpoint)
			if endpoint.isReady { restore(endpoint) }
			teardown(endpoint)
		}
		endpoints.removeAll()

		if let manager {
			IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
			IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
			IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		}
		manager = nil
		if let callbackContext {
			Unmanaged<MXMasterHIDCallbackBox>.fromOpaque(callbackContext).release()
		}
		callbackContext = nil
		if wasConnected { onConnectionChanged(false) }
	}

	// MARK: Device matching (HID thread, IOKit callbacks)

	fileprivate func deviceMatched(_ device: IOHIDDevice) {
		guard let callbackContext,
			  let connection = MXMasterIdentity.connection(for: device),
			  !endpoints.contains(where: { $0.device == device }) else { return }

		let endpoint = Endpoint(device: device, connection: connection)
		// A device holds one run-loop schedule (a second call replaces the
		// first), so it goes on the common modes, which include requestMode.
		IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.commonModes.rawValue)
		IOHIDDeviceRegisterInputReportCallback(device, endpoint.reportBuffer, Self.reportBufferSize, mxMasterInputReportCallback, callbackContext)
		let openResult = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
		guard openResult == kIOReturnSuccess else {
			NSLog("[ControllerKeys] MX Master open returned 0x%08X", openResult)
			teardown(endpoint, close: false)
			return
		}
		endpoints.append(endpoint)
		// Discovery issues synchronous requests; run it outside this callback.
		Self.runLoop.perform { [weak self, weak endpoint] in
			guard let self, let endpoint else { return }
			self.configure(endpoint)
		}
	}

	fileprivate func deviceRemoved(_ device: IOHIDDevice) {
		guard let index = endpoints.firstIndex(where: { $0.device == device }) else { return }
		let endpoint = endpoints.remove(at: index)
		releaseHeldControls(on: endpoint)
		teardown(endpoint, close: false)
		if endpoint.isReady && !endpoints.contains(where: \.isReady) {
			NSLog("[ControllerKeys] MX Master disconnected")
			onConnectionChanged(false)
		}
	}

	private func teardown(_ endpoint: Endpoint, close: Bool = true) {
		IOHIDDeviceRegisterInputReportCallback(endpoint.device, endpoint.reportBuffer, Self.reportBufferSize, nil, nil)
		if close { IOHIDDeviceClose(endpoint.device, IOOptionBits(kIOHIDOptionsTypeNone)) }
		IOHIDDeviceUnscheduleFromRunLoop(endpoint.device, CFRunLoopGetCurrent(), CFRunLoopMode.commonModes.rawValue)
		endpoint.reportBuffer.deallocate()
	}

	// MARK: Discovery and configuration (HID thread, outside callbacks)

	private func configure(_ endpoint: Endpoint) {
		guard endpoints.contains(where: { $0 === endpoint }) else { return }
		endpoint.isReady = false
		endpoint.features.removeAll()
		endpoint.lastDiscoveryTime = CFAbsoluteTimeGetCurrent()

		if endpoint.connection == .receiver {
			guard let slot = findMXMasterSlot(on: endpoint) else {
				if !endpoint.loggedMissingMouse {
					endpoint.loggedMissingMouse = true
					NSLog("[ControllerKeys] No MX Master 3 connected to this Logitech receiver")
				}
				return
			}
			endpoint.deviceIndex = slot
		}

		for feature in HIDPP.Feature.allCases where feature != .root {
			if let index = featureIndex(feature, on: endpoint) {
				endpoint.features[feature] = index
			}
		}
		guard endpoint.features[.reprogControls] != nil else {
			NSLog("[ControllerKeys] MX Master did not answer HID++ feature discovery")
			return
		}
		endpoint.divertableControls = discoverDivertableControls(on: endpoint)
		if let dpi = endpoint.features[.adjustableDPI],
		   let list = request(endpoint, feature: dpi, function: 1, params: [0]),
		   let range = HIDPP.dpiRange(fromListPayload: list) {
			endpoint.dpiRange = range
			endpoint.dpiStep = HIDPP.dpiStep(fromListPayload: list) ?? MXMasterSettings.dpiStep
		}
		if let wheel = endpoint.features[.hiResWheel],
		   let mode = request(endpoint, feature: wheel, function: 1)?.first {
			endpoint.originalWheelMode = HIDPP.WheelMode(rawValue: mode).subtracting(.diverted)
		}
		if let thumb = endpoint.features[.thumbWheel],
		   let status = request(endpoint, feature: thumb, function: 1) {
			var original = HIDPP.ThumbWheelReporting(statusPayload: status)
			original.diverted = false
			endpoint.originalThumbWheel = original
		}

		let wasConnected = endpoints.contains(where: \.isReady)
		endpoint.isReady = true
		endpoint.appliedPlan = nil
		apply(plan, to: endpoint)
		NSLog("[ControllerKeys] MX Master ready (%@, %d divertable controls)",
			  endpoint.connection == .bluetooth ? "Bluetooth" : "receiver", endpoint.divertableControls.count)
		if !wasConnected { onConnectionChanged(true) }
	}

	private func findMXMasterSlot(on endpoint: Endpoint) -> UInt8? {
		for slot in UInt8(1)...UInt8(6) {
			endpoint.deviceIndex = slot
			guard let nameIndex = featureIndex(.deviceName, on: endpoint),
				  let name = deviceName(on: endpoint, featureIndex: nameIndex),
				  MXMasterIdentity.isMXMaster3(name: name) else { continue }
			return slot
		}
		return nil
	}

	private func deviceName(on endpoint: Endpoint, featureIndex: UInt8) -> String? {
		guard let length = request(endpoint, feature: featureIndex, function: 0)?.first, length > 0 else { return nil }
		var bytes: [UInt8] = []
		while bytes.count < Int(length) {
			guard let chunk = request(endpoint, feature: featureIndex, function: 1, params: [UInt8(bytes.count)]) else { return nil }
			bytes += chunk.prefix(Int(length) - bytes.count)
		}
		return String(decoding: bytes, as: UTF8.self)
	}

	private func featureIndex(_ feature: HIDPP.Feature, on endpoint: Endpoint) -> UInt8? {
		guard let reply = request(endpoint, feature: 0, function: 0, params: HIDPP.bigEndian(feature.rawValue)),
			  let index = reply.first, index != 0 else { return nil }
		return index
	}

	private func discoverDivertableControls(on endpoint: Endpoint) -> Set<HIDPP.ControlID> {
		guard let reprog = endpoint.features[.reprogControls],
			  let count = request(endpoint, feature: reprog, function: 0)?.first else { return [] }
		var controls = Set<HIDPP.ControlID>()
		for index in 0..<count {
			guard let info = request(endpoint, feature: reprog, function: 1, params: [index]),
				  let control = HIDPP.ControlID(rawValue: HIDPP.uint16(info, at: 0)),
				  info.count > 4, info[4] & HIDPP.controlFlagDivertable != 0 else { continue }
			controls.insert(control)
		}
		return controls
	}

	private func apply(_ plan: MXMasterDevicePlan, to endpoint: Endpoint) {
		let previous = endpoint.appliedPlan
		if let reprog = endpoint.features[.reprogControls] {
			for control in endpoint.divertableControls {
				let divert = plan.divertedControls.contains(control)
				guard previous == nil || previous!.divertedControls.contains(control) != divert else { continue }
				if !divert { releaseControl(control, on: endpoint) }
				request(endpoint, feature: reprog, function: 3, params: HIDPP.setControlReportingParams(control.rawValue, divert: divert))
			}
		}
		if let wheel = endpoint.features[.hiResWheel], let original = endpoint.originalWheelMode {
			// A diverted wheel reports physical direction; the user's reverse
			// setting is applied to fallback scrolling in software instead.
			var mode = original.subtracting([.diverted, .highResolution, .inverted])
			if plan.divertVerticalWheel {
				mode.insert(.diverted)
			} else {
				if original.contains(.highResolution) { mode.insert(.highResolution) }
				if endpoint.invertsVerticalWheel(plan.settings) { mode.insert(.inverted) }
			}
			if previous == nil || previous!.divertVerticalWheel != plan.divertVerticalWheel
				|| previous!.settings.invertVerticalWheel != plan.settings.invertVerticalWheel {
				request(endpoint, feature: wheel, function: 2, params: [mode.rawValue])
			}
		}
		if let thumb = endpoint.features[.thumbWheel], endpoint.originalThumbWheel != nil {
			let reporting = HIDPP.ThumbWheelReporting(
				diverted: plan.divertThumbWheel,
				inverted: !plan.divertThumbWheel && endpoint.invertsThumbWheel(plan.settings)
			)
			if previous == nil || previous!.divertThumbWheel != plan.divertThumbWheel
				|| previous!.settings.invertThumbWheel != plan.settings.invertThumbWheel {
				request(endpoint, feature: thumb, function: 2, params: reporting.params)
				endpoint.wheelRouter.reset()
			}
		}
		if let dpi = plan.settings.dpi, let feature = endpoint.features[.adjustableDPI],
		   previous?.settings.dpi != dpi {
			let value = UInt16(MXMasterSettings.clampedDPI(dpi, range: endpoint.dpiRange, step: endpoint.dpiStep))
			request(endpoint, feature: feature, function: 3, params: [0] + HIDPP.bigEndian(value))
		}
		if let threshold = plan.settings.smartShiftParam, let feature = endpoint.features[.smartShift],
		   previous?.settings.smartShiftParam != threshold {
			// Mode 0 = unchanged; only the auto-disengage speed is written.
			request(endpoint, feature: feature, function: 1, params: [0, threshold])
		}
		endpoint.appliedPlan = plan
	}

	/// Hands every control and wheel back to the mouse, as it was before
	/// ControllerKeys diverted anything. DPI and SmartShift are device
	/// settings and stay as configured.
	private func restore(_ endpoint: Endpoint) {
		if let reprog = endpoint.features[.reprogControls] {
			for control in endpoint.divertableControls {
				request(endpoint, feature: reprog, function: 3, params: HIDPP.setControlReportingParams(control.rawValue, divert: false))
			}
		}
		if let wheel = endpoint.features[.hiResWheel], let original = endpoint.originalWheelMode {
			request(endpoint, feature: wheel, function: 2, params: [original.rawValue])
		}
		if let thumb = endpoint.features[.thumbWheel], let original = endpoint.originalThumbWheel {
			request(endpoint, feature: thumb, function: 2, params: original.params)
		}
		endpoint.appliedPlan = nil
	}

	// MARK: Requests (HID thread)

	@discardableResult
	private func request(_ endpoint: Endpoint, feature: UInt8, function: UInt8, params: [UInt8] = []) -> [UInt8]? {
		let report = HIDPP.request(device: endpoint.deviceIndex, featureIndex: feature, function: function, params: params)
		pendingReply = (endpoint, feature, function, nil)
		defer { pendingReply = nil }
		let result = report.withUnsafeBufferPointer {
			IOHIDDeviceSetReport(endpoint.device, kIOHIDReportTypeOutput, CFIndex(HIDPP.longReportID), $0.baseAddress!, $0.count)
		}
		guard result == kIOReturnSuccess else { return nil }

		let deadline = CFAbsoluteTimeGetCurrent() + Self.requestTimeout
		while pendingReply?.reply == nil {
			let remaining = deadline - CFAbsoluteTimeGetCurrent()
			guard remaining > 0 else { return nil }
			CFRunLoopRunInMode(CFRunLoopMode(Self.requestMode), remaining, true)
		}
		if case .response(_, _, let payload) = pendingReply?.reply { return payload }
		return nil
	}

	// MARK: Input (HID thread, IOKit callback)

	fileprivate func handleInputReport(from sender: UnsafeMutableRawPointer?, report: UnsafeMutablePointer<UInt8>, length: Int) {
		guard length > 0,
			  let endpoint = endpoints.first(where: { Unmanaged.passUnretained($0.device).toOpaque() == sender })
				?? (endpoints.count == 1 ? endpoints[0] : nil) else { return }

		let now = CFAbsoluteTimeGetCurrent()
		let wasIdle = now - endpoint.lastReportTime > Self.idleReapplyInterval
		endpoint.lastReportTime = now
		if wasIdle, endpoint.connection == .bluetooth {
			scheduleReapply(on: endpoint)
		}

		let bytes = Array(UnsafeBufferPointer(start: report, count: length))
		// Receiver: a device (re)connection notification (sub-ID 0x41) means
		// the mouse woke or re-paired and lost its volatile diversion.
		// Bit 6 of byte 4 set means the link dropped; an unready receiver
		// (mouse off at launch) accepts a connect from any slot.
		if endpoint.connection == .receiver, bytes.count > 4, bytes[0] == HIDPP.shortReportID, bytes[2] == 0x41 {
			if bytes[4] & 0x40 == 0, !endpoint.isReady || bytes[1] == endpoint.deviceIndex {
				scheduleReapply(on: endpoint, rediscover: true)
			}
			return
		}
		guard let reply = HIDPP.parse(report: bytes, device: endpoint.deviceIndex) else { return }

		if let pending = pendingReply, pending.endpoint === endpoint {
			switch reply {
			case .response(let feature, let function, _) where feature == pending.featureIndex && function == pending.function,
				 .error(let feature, let function, _) where feature == pending.featureIndex && function == pending.function:
				pendingReply?.reply = reply
				return
			default:
				break
			}
		}
		if case .notification(let feature, let function, let payload) = reply {
			handleNotification(feature: feature, function: function, payload: payload, on: endpoint)
		}
	}

	private func handleNotification(feature: UInt8, function: UInt8, payload: [UInt8], on endpoint: Endpoint) {
		guard endpoint.isReady else { return }
		guard function == 0 else { return }
		if feature == endpoint.features[.reprogControls] {
			let held = HIDPP.heldControls(fromDivertedButtonsPayload: payload)
			for event in endpoint.tracker.process(heldControls: held) {
				emit(event, on: endpoint)
			}
		} else if feature == endpoint.features[.hiResWheel] {
			let outputs = endpoint.wheelRouter.route(
				verticalNotches: HIDPP.verticalWheelDelta(fromPayload: payload),
				hasBinding: hasBinding
			)
			deliver(outputs, horizontal: false, reversed: endpoint.invertsVerticalWheel(plan.settings))
		} else if feature == endpoint.features[.thumbWheel] {
			let outputs = endpoint.wheelRouter.route(
				thumbUnits: HIDPP.thumbWheelDelta(fromPayload: payload),
				hasBinding: hasBinding
			)
			deliver(outputs, horizontal: true, reversed: endpoint.invertsThumbWheel(plan.settings))
		} else if feature == endpoint.features[.wirelessDeviceStatus] {
			// The device reconnected and asks hosts to reconfigure it.
			scheduleReapply(on: endpoint)
		}
	}

	/// Every press reaches ControllerKeys; one with nothing to do right now
	/// also gets the mouse's native behavior, released with the button.
	private func emit(_ event: MXMasterControlTracker.Event, on endpoint: Endpoint) {
		onButton(event.button, event.pressed)
		if event.pressed {
			guard plan.usesNativeBehavior(event.button, hasBinding: hasBinding) else { return }
			endpoint.nativeHeld.insert(event.button)
			if event.button == .mxMasterModeShift {
				// HID++ requests can't run inside the report callback.
				Self.runLoop.perform { [weak self, weak endpoint] in
					guard let self, let endpoint else { return }
					self.toggleRatchet(on: endpoint)
				}
			} else {
				MXMasterNativeInput.postMouseButton(for: event.button, down: true)
			}
		} else if endpoint.nativeHeld.remove(event.button) != nil {
			MXMasterNativeInput.postMouseButton(for: event.button, down: false)
		}
	}

	private func toggleRatchet(on endpoint: Endpoint) {
		guard endpoint.isReady, let feature = endpoint.features[.smartShift],
			  let mode = request(endpoint, feature: feature, function: 0)?.first else { return }
		request(endpoint, feature: feature, function: 1, params: [HIDPP.toggledRatchetMode(mode)])
	}

	private func deliver(_ outputs: [MXMasterWheelRouter.Output], horizontal: Bool, reversed: Bool) {
		for output in outputs {
			switch output {
			case .tap(let button):
				onButton(button, true)
				onButton(button, false)
			case .scroll(let lines):
				postScroll(lines: lines, horizontal: horizontal, reversed: reversed)
			}
		}
	}

	/// Fallback for a diverted wheel direction with nothing mapped: scroll
	/// like the native wheel would, honoring the reverse setting and macOS
	/// natural scrolling (which synthetic events don't get automatically).
	private func postScroll(lines: Int, horizontal: Bool, reversed: Bool) {
		let natural = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["com.apple.swipescrolldirection"] as? Bool ?? true
		var amount = Int32(lines)
		if reversed { amount = -amount }
		if natural { amount = -amount }
		// Thumb wheel forward scrolls right, which is a negative wheel2 delta.
		let event = horizontal
			? CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 0, wheel2: -amount, wheel3: 0)
			: CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: amount, wheel2: 0, wheel3: 0)
		event?.post(tap: .cghidEventTap)
	}

	/// Re-applies the plan when the mouse silently dropped its diversion, and
	/// retries discovery for a receiver whose mouse was off.
	private func verifyEndpoints() {
		for endpoint in endpoints {
			guard endpoint.isReady else {
				let interval = endpoint.connection == .receiver ? Self.rediscoveryInterval : Self.verifyInterval
				if CFAbsoluteTimeGetCurrent() - endpoint.lastDiscoveryTime >= interval {
					configure(endpoint)
				}
				continue
			}
			if !diversionIsIntact(on: endpoint) {
				NSLog("[ControllerKeys] MX Master lost its button diversion; re-applying")
				releaseHeldControls(on: endpoint)
				endpoint.appliedPlan = nil
				apply(plan, to: endpoint)
			}
		}
	}

	/// Spot-checks one diverted control or wheel. A request that times out
	/// (mouse asleep) counts as intact; the next wake re-checks.
	private func diversionIsIntact(on endpoint: Endpoint) -> Bool {
		if let control = plan.divertedControls.intersection(endpoint.divertableControls).min(by: { $0.rawValue < $1.rawValue }),
		   let reprog = endpoint.features[.reprogControls] {
			guard let reporting = request(endpoint, feature: reprog, function: 2, params: HIDPP.bigEndian(control.rawValue)),
				  reporting.count > 2 else { return true }
			return reporting[2] & 0x01 != 0
		}
		if plan.divertVerticalWheel, let wheel = endpoint.features[.hiResWheel] {
			guard let mode = request(endpoint, feature: wheel, function: 1)?.first else { return true }
			return HIDPP.WheelMode(rawValue: mode).contains(.diverted)
		}
		if plan.divertThumbWheel, let thumb = endpoint.features[.thumbWheel] {
			guard let status = request(endpoint, feature: thumb, function: 1) else { return true }
			return HIDPP.ThumbWheelReporting(statusPayload: status).diverted
		}
		return true
	}

	private func scheduleReapply(on endpoint: Endpoint, rediscover: Bool = false) {
		Self.runLoop.perform { [weak self, weak endpoint] in
			guard let self, let endpoint, self.endpoints.contains(where: { $0 === endpoint }) else { return }
			self.releaseHeldControls(on: endpoint)
			if rediscover || !endpoint.isReady {
				self.configure(endpoint)
			} else {
				endpoint.appliedPlan = nil
				self.apply(self.plan, to: endpoint)
			}
		}
	}

	private func releaseControl(_ control: HIDPP.ControlID, on endpoint: Endpoint) {
		guard endpoint.tracker.held.contains(control.rawValue) else { return }
		let remaining = endpoint.tracker.held.subtracting([control.rawValue])
		for event in endpoint.tracker.process(heldControls: remaining) {
			emit(event, on: endpoint)
		}
	}

	private func releaseHeldControls(on endpoint: Endpoint) {
		for event in endpoint.tracker.reset() {
			emit(event, on: endpoint)
		}
		endpoint.wheelRouter.reset()
	}
}

// MARK: - IOKit C callbacks

/// Weak box handed to IOKit as callback context, so a late callback can never
/// touch a deallocated session.
nonisolated private final class MXMasterHIDCallbackBox {
	weak var session: MXMasterHIDPPSession?
	init(session: MXMasterHIDPPSession) { self.session = session }
}

nonisolated private func mxMasterSession(from context: UnsafeMutableRawPointer?) -> MXMasterHIDPPSession? {
	guard let context else { return nil }
	return Unmanaged<MXMasterHIDCallbackBox>.fromOpaque(context).takeUnretainedValue().session
}

nonisolated private func mxMasterDeviceMatchedCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	device: IOHIDDevice
) {
	mxMasterSession(from: context)?.deviceMatched(device)
}

nonisolated private func mxMasterDeviceRemovedCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	device: IOHIDDevice
) {
	mxMasterSession(from: context)?.deviceRemoved(device)
}

nonisolated private func mxMasterInputReportCallback(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	type: IOHIDReportType,
	reportID: UInt32,
	report: UnsafeMutablePointer<UInt8>,
	reportLength: CFIndex
) {
	guard result == kIOReturnSuccess else { return }
	mxMasterSession(from: context)?.handleInputReport(from: sender, report: report, length: Int(reportLength))
}
