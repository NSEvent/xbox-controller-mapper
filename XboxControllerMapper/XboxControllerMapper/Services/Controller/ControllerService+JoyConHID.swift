import Combine
import Foundation
import GameController
import IOKit
import IOKit.hid

// MARK: - Single Joy-Con raw HID input

/// Joy-Cons — one on its own, or both combined by macOS into "Joy-Con (L/R)"
/// — are driven from their raw HID input reports, not GameController. Apple's
/// driver claims them (so they still show up as a GCController and own
/// connection/activation), but its profiles don't expose SL/SR, its single
/// Joy-Con profile is sideways, and it reports 0% battery. Each Joy-Con's raw
/// report carries every control, its stick and its battery in a fixed layout
/// (see JoyConHIDParser), so a passive, non-exclusive IOKit listener alongside
/// Apple's driver gives a deterministic pad with Pro Controller identities
/// plus four SL/SR buttons (see JoyConMapping).
///
/// This listener is independent of which controller is active: an idle
/// Joy-Con's press must be able to take over the active slot (exactly like a
/// GameController pad's input does via prepareGameControllerInput), so it is
/// not torn down by prepareForActiveControllerSwitch.
///
/// Requires Input Monitoring. Without it, a single Joy-Con falls back to the
/// GameController physicalInputProfile binding and a pair to the regular
/// extended-gamepad (Pro Controller) binding.

fileprivate final class JoyConHIDCallbackContext {
	weak var service: ControllerService?
	let key: String
	let side: JoyConSide?
	init(service: ControllerService, key: String = "", side: JoyConSide? = nil) {
		self.service = service
		self.key = key
		self.side = side
	}
}

struct JoyConHIDRegistration {
	let device: IOHIDDevice
	let reportBuffer: UnsafeMutablePointer<UInt8>
	let callbackContext: UnsafeMutableRawPointer
	let key: String
	let side: JoyConSide
}

struct JoyConHIDDriverDescriptor: HIDControllerDriverDescriptor {
	let displayName = "Nintendo Switch Joy-Con"

	var matchingCriteria: [HIDMatchingCriterion] {
		[JoyConSide.leftProductID, JoyConSide.rightProductID].map {
			.vendorProduct(vendorID: NintendoHIDDriverDescriptor.vendorID, productID: $0)
		}
	}
}

// Never the main run loop — see DedicatedHIDRunLoop.
private let joyConHIDRunLoop = DedicatedHIDRunLoop(threadName: "ControllerKeys Joy-Con HID")

private nonisolated func joyConHIDDeviceMatched(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	device: IOHIDDevice
) {
	guard result == kIOReturnSuccess, let context else { return }
	let holder = Unmanaged<JoyConHIDCallbackContext>.fromOpaque(context).takeUnretainedValue()
	guard let service = holder.service else { return }
	DispatchQueue.main.async {
		service.joyConDeviceAppeared(device)
	}
}

private nonisolated func joyConHIDDeviceRemoved(
	context: UnsafeMutableRawPointer?,
	result: IOReturn,
	sender: UnsafeMutableRawPointer?,
	device: IOHIDDevice
) {
	guard let context else { return }
	let holder = Unmanaged<JoyConHIDCallbackContext>.fromOpaque(context).takeUnretainedValue()
	guard let service = holder.service else { return }
	DispatchQueue.main.async {
		service.joyConDeviceRemoved(device)
	}
}

@MainActor
extension ControllerService {

	nonisolated private static let joyConHIDReportBufferSize = 64

	/// Joy-Con layout from GameController metadata. productCategory is
	/// "Nintendo Switch Joy-Con (L)" / "(R)", or "(L/R)" for a pair macOS
	/// combined. vendorName ("Joy-Con (L)") is a fallback only — it is nil for
	/// a combined pair and may be localized.
	nonisolated static func joyConLayout(vendorName: String?, productCategory: String) -> JoyConLayout? {
		let combined = ((vendorName ?? "") + " " + productCategory).lowercased()
		guard combined.contains("joy-con") || combined.contains("joycon") else { return nil }
		if combined.contains("(l/r)") { return .pair }
		let isLeft = combined.contains("(l)")
		let isRight = combined.contains("(r)")
		switch (isLeft, isRight) {
		case (true, false): return .left
		case (false, true): return .right
		default: return nil
		}
	}

	/// Side of a single (uncombined) Joy-Con; nil for a pair or anything else.
	nonisolated static func joyConSide(vendorName: String?, productCategory: String) -> JoyConSide? {
		switch joyConLayout(vendorName: vendorName, productCategory: productCategory) {
		case .left?: return .left
		case .right?: return .right
		default: return nil
		}
	}

	/// Layout the active controller's GameController metadata reports.
	var gameControllerJoyConLayout: JoyConLayout? {
		guard let controller = connectedController else { return nil }
		return Self.joyConLayout(vendorName: controller.vendorName, productCategory: controller.productCategory)
	}

	/// Layout of the active controller, if it is made of Joy-Cons, narrowed to
	/// the halves actually attached: macOS keeps a combined "Joy-Con (L/R)"
	/// controller alive after one half powers off, so only the raw HID
	/// devices tell us a pair has become a single Joy-Con.
	var activeJoyConLayout: JoyConLayout? {
		guard let layout = gameControllerJoyConLayout else { return nil }
		return Self.effectiveJoyConLayout(layout, attachedSides: Set(joyConHIDRegistrations.map(\.side)))
	}

	/// A pair with exactly one half attached is that half. With both, or none
	/// read yet (HID not started / no Input Monitoring), trust GameController.
	nonisolated static func effectiveJoyConLayout(_ layout: JoyConLayout, attachedSides: Set<JoyConSide>) -> JoyConLayout {
		guard layout == .pair else { return layout }
		switch (attachedSides.contains(.left), attachedSides.contains(.right)) {
		case (true, false): return .left
		case (false, true): return .right
		default: return .pair
		}
	}

	/// Re-publishes the controller type and name when a pair loses or regains
	/// a half, so the minimap, labels and battery follow the attached halves.
	func refreshActiveJoyConLayout() {
		guard let layout = activeJoyConLayout else { return }
		let type = ControllerTypeState.nintendo(
			ControllerJoyConSide(isLeft: layout.includes(.left), isRight: layout.includes(.right))
		)
		let changed = storage.lock.withLock { () -> Bool in
			guard storage.controllerTypeStateLocked != type else { return false }
			storage.applyControllerTypeLocked(type)
			return true
		}
		controllerName = layout.displayName
		guard changed else { return }
		NSLog("[ControllerKeys] Joy-Con layout now %@", layout.displayName)
		updateBatteryInfo()
		objectWillChange.send()
	}

	/// True when Joy-Cons are read from raw HID (and so must not also bind
	/// GameController handlers, which would double-fire).
	var joyConRawHIDAvailable: Bool {
		hardwareMonitoringEnabled && SystemPermission.inputMonitoringGranted
	}

	func startJoyConHIDMonitoringIfNeeded() {
		guard joyConRawHIDAvailable, joyConHIDManager == nil else { return }

		let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
		joyConHIDManager = manager

		let retainedContext = Unmanaged.passRetained(JoyConHIDCallbackContext(service: self)).toOpaque()
		joyConHIDCallbackContext = retainedContext

		IOHIDManagerSetDeviceMatchingMultiple(manager, JoyConHIDDriverDescriptor().matchingCFArray)
		IOHIDManagerRegisterDeviceMatchingCallback(manager, joyConHIDDeviceMatched, retainedContext)
		IOHIDManagerRegisterDeviceRemovalCallback(manager, joyConHIDDeviceRemoved, retainedContext)

		joyConHIDRunLoop.perform {
			IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
			let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
			if result != kIOReturnSuccess {
				NSLog("[ControllerKeys] Joy-Con HID manager open failed: 0x%08X", result)
			}
			// Already-attached Joy-Cons (duplicates are ignored on arrival).
			if let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
				for device in devices {
					joyConHIDDeviceMatched(context: retainedContext, result: kIOReturnSuccess, sender: nil, device: device)
				}
			}
		}
		NSLog("[ControllerKeys] Joy-Con raw HID monitoring started")
	}

	/// Collapses duplicate IOHID interfaces of one physical Joy-Con (Bluetooth
	/// HID can surface the same remote twice — see the Wiimote backend).
	nonisolated private static func joyConDeviceKey(_ device: IOHIDDevice) -> String {
		let identity = ControllerIdentityResolver.identity(for: device)
		if let stableId = identity.stableId { return stableId }
		return "registry:\(IOHIDDeviceGetService(device))"
	}

	func joyConDeviceAppeared(_ device: IOHIDDevice) {
		guard joyConHIDManager != nil else { return }
		guard !joyConHIDRegistrations.contains(where: { $0.device == device }) else { return }
		let productID = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue ?? 0
		guard let side = JoyConSide(productID: productID) else { return }
		let key = Self.joyConDeviceKey(device)
		guard !joyConHIDRegistrations.contains(where: { $0.key == key }) else {
			NSLog("[ControllerKeys] Joy-Con duplicate HID interface skipped (%@)", key)
			return
		}

		let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.joyConHIDReportBufferSize)
		let retainedContext = Unmanaged.passRetained(
			JoyConHIDCallbackContext(service: self, key: key, side: side)
		).toOpaque()
		joyConHIDRegistrations.append(
			JoyConHIDRegistration(device: device, reportBuffer: buffer, callbackContext: retainedContext, key: key, side: side)
		)

		IOHIDDeviceRegisterInputReportCallback(device, buffer, Self.joyConHIDReportBufferSize, { context, _, _, _, reportID, report, reportLength in
			guard let context else { return }
			let holder = Unmanaged<JoyConHIDCallbackContext>.fromOpaque(context).takeUnretainedValue()
			guard let service = holder.service, let side = holder.side else { return }
			service.handleJoyConHIDReport(key: holder.key, side: side, reportID: reportID, report: report, length: Int(reportLength))
		}, retainedContext)

		joyConHIDRunLoop.perform {
			IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		}
		NSLog("[ControllerKeys] Joy-Con (%@) raw HID registered (%@)", side == .left ? "L" : "R", key)
		refreshActiveJoyConLayout()
	}

	func joyConDeviceRemoved(_ device: IOHIDDevice) {
		guard let index = joyConHIDRegistrations.firstIndex(where: { $0.device == device }) else { return }
		let registration = joyConHIDRegistrations.remove(at: index)
		let buffer = registration.reportBuffer
		let completed = joyConHIDRunLoop.performAndWait {
			IOHIDDeviceRegisterInputReportCallback(device, buffer, Self.joyConHIDReportBufferSize, nil, nil)
			IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		}
		if completed {
			Unmanaged<JoyConHIDCallbackContext>.fromOpaque(registration.callbackContext).release()
			registration.reportBuffer.deallocate()
		} else {
			NSLog("[ControllerKeys] Joy-Con HID teardown timed out; leaking buffer to avoid use-after-free")
		}
		releaseJoyConButtons(joyConHIDInputTracker.remove(key: registration.key), side: registration.side)
		if !joyConHIDRegistrations.contains(where: { $0.side == registration.side }) {
			joyConBatteries[registration.side] = nil
			updateBatteryInfo()
		}
		refreshActiveJoyConLayout()
	}

	func cleanupJoyConHIDMonitoring() {
		guard joyConHIDManager != nil || !joyConHIDRegistrations.isEmpty else { return }
		let registrations = joyConHIDRegistrations
		joyConHIDRegistrations.removeAll()
		let manager = joyConHIDManager
		joyConHIDManager = nil

		let completed = joyConHIDRunLoop.performAndWait {
			for registration in registrations {
				IOHIDDeviceRegisterInputReportCallback(registration.device, registration.reportBuffer, Self.joyConHIDReportBufferSize, nil, nil)
				IOHIDDeviceUnscheduleFromRunLoop(registration.device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
			}
			if let manager {
				IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
				IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
			}
		}
		if completed {
			for registration in registrations {
				Unmanaged<JoyConHIDCallbackContext>.fromOpaque(registration.callbackContext).release()
				registration.reportBuffer.deallocate()
			}
			if let ctx = joyConHIDCallbackContext {
				Unmanaged<JoyConHIDCallbackContext>.fromOpaque(ctx).release()
			}
		} else {
			NSLog("[ControllerKeys] Joy-Con HID manager teardown timed out; leaking registrations to avoid use-after-free")
		}
		joyConHIDCallbackContext = nil
		_ = joyConHIDInputTracker.removeAll()
		joyConBatteries.removeAll()
	}

	/// Runs on the Joy-Con HID thread.
	nonisolated func handleJoyConHIDReport(key: String, side: JoyConSide, reportID: UInt32, report: UnsafeMutablePointer<UInt8>, length: Int) {
		if Self.hidDumpEnabled {
			Self.logChangedReport(reportID: reportID, report: report, length: length)
		}
		if joyConHIDInputTracker.isFirstReport(key: key, reportID: reportID) {
			NSLog("[ControllerKeys] Joy-Con (%@) first report id=0x%02X len=%d", side == .left ? "L" : "R", reportID, length)
		}
		guard let state = JoyConHIDParser(side: side).parse(reportID: reportID, report: UnsafePointer(report), length: length) else { return }
		let update = joyConHIDInputTracker.process(key: key, side: side, state: state)
		guard !update.isEmpty else { return }
		// FIFO hop (unlike Task) so a press can never overtake its release.
		DispatchQueue.main.async { [weak self] in
			MainActor.assumeIsolated {
				self?.routeJoyConHIDUpdate(update, side: side)
			}
		}
	}

	/// The GameController object Apple's driver created for this Joy-Con
	/// half: the half on its own, else the combined pair it belongs to. Two
	/// same-side Joy-Cons both route to the first — the GameController API
	/// exposes no HID device to tell them apart.
	func joyConGameController(for side: JoyConSide) -> GCController? {
		let controllers = GCController.controllers()
		let layouts = controllers.map { Self.joyConLayout(vendorName: $0.vendorName, productCategory: $0.productCategory) }
		if let index = layouts.firstIndex(where: { $0 == (side == .left ? .left : .right) }) {
			return controllers[index]
		}
		if let index = layouts.firstIndex(of: .pair) { return controllers[index] }
		return nil
	}

	func routeJoyConHIDUpdate(_ update: JoyConHIDInputTracker.Update, side: JoyConSide) {
		if let battery = update.battery {
			joyConBatteries[side] = battery
			if activeJoyConLayout?.includes(side) == true { updateBatteryInfo() }
		}
		guard !update.buttonChanges.isEmpty || update.stick != nil else { return }
		guard let controller = joyConGameController(for: side) else { return }
		guard prepareGameControllerInput(from: controller, meaningful: update.meaningful) else { return }
		// prepareGameControllerInput activates this Joy-Con when its input may
		// take over; otherwise another controller is in use — drop it.
		guard connectedController === controller else { return }

		for change in update.buttonChanges {
			switch change.button {
			// ZL/ZR are digital, but drive the trigger path like a Pro
			// Controller's so trigger displays and settings apply.
			case .leftTrigger:
				updateLeftTrigger(change.pressed ? 1 : 0, pressed: change.pressed)
			case .rightTrigger:
				updateRightTrigger(change.pressed ? 1 : 0, pressed: change.pressed)
			default:
				controllerQueue.async { [weak self] in
					self?.handleButton(change.button, pressed: change.pressed)
				}
			}
		}
		if let stick = update.stick {
			updateStick(side: side, x: stick.x, y: stick.y)
		}
	}

	private func updateStick(side: JoyConSide, x: Float, y: Float) {
		switch side {
		case .left: updateLeftStick(x: x, y: y)
		case .right: updateRightStick(x: x, y: y)
		}
	}

	private func releaseJoyConButtons(_ buttons: [ControllerButton], side: JoyConSide) {
		// GameController's layout: the departing half is already gone from
		// the attached set, but its held buttons still need releasing.
		guard gameControllerJoyConLayout?.includes(side) == true else { return }
		for button in buttons {
			switch button {
			case .leftTrigger: updateLeftTrigger(0, pressed: false)
			case .rightTrigger: updateRightTrigger(0, pressed: false)
			default:
				controllerQueue.async { [weak self] in
					self?.handleButton(button, pressed: false)
				}
			}
		}
		updateStick(side: side, x: 0, y: 0)
	}

	/// Battery for the active Joy-Con controller from raw reports: the lower of
	/// the two halves for a pair. Nil when no 0x30 report has arrived yet
	/// (GameController reports a meaningless 0% for Joy-Cons).
	func joyConBatteryReading(for layout: JoyConLayout) -> (level: Float, state: GCDeviceBattery.State)? {
		let readings = layout.sides.compactMap { joyConBatteries[$0] }
		guard readings.count == layout.sides.count, let lowest = readings.min(by: { $0.level < $1.level }) else { return nil }
		let state: GCDeviceBattery.State = readings.contains(where: \.isCharging)
			? (readings.allSatisfy { $0.level >= 1 } ? .full : .charging)
			: .discharging
		return (lowest.level, state)
	}
}
