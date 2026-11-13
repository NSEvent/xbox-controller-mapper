import CoreGraphics
import Foundation
import IOKit

/// Left and right click on the MX Master can't be diverted over HID++, so
/// they're taken from the system event stream instead. Each mouse event
/// carries the registry ID of the HID service that produced it (CGEvent
/// field 87), which identifies the MX Master. A click is swallowed and
/// routed to ControllerKeys only while it has something to do; trackpad,
/// other mice and synthetic clicks always pass through untouched.
///
/// The tap is only enabled while the profile references left or right click,
/// and runs on its own thread so HID++ requests never delay a click.
nonisolated final class MXMasterClickTap: @unchecked Sendable {
	private static let runLoop = DedicatedHIDRunLoop(threadName: "ControllerKeys MX Master Clicks")
	/// Undocumented but stable: the sending IOHIDEventService's registry ID.
	private static let senderIDField = CGEventField(rawValue: 87)!
	private static let eventMask: CGEventMask = [
		CGEventType.leftMouseDown, .leftMouseUp, .leftMouseDragged,
		.rightMouseDown, .rightMouseUp, .rightMouseDragged,
	].reduce(0) { $0 | (1 << $1.rawValue) }

	private let onButton: MXMasterHIDPPSession.ButtonHandler
	private let hasBinding: MXMasterHIDPPSession.BindingQuery
	private let lock = NSLock()
	private var lockedPlan: MXMasterDevicePlan

	// Tap-thread state.
	private var tap: CFMachPort?
	private var source: CFRunLoopSource?
	private var retainedSelf: Unmanaged<MXMasterClickTap>?
	private var captured = Set<ControllerButton>()
	private var senderIsMXMaster: [Int64: Bool] = [:]

	init(
		plan: MXMasterDevicePlan,
		onButton: @escaping MXMasterHIDPPSession.ButtonHandler,
		hasBinding: @escaping MXMasterHIDPPSession.BindingQuery
	) {
		self.lockedPlan = plan
		self.onButton = onButton
		self.hasBinding = hasBinding
	}

	private var plan: MXMasterDevicePlan {
		lock.lock()
		defer { lock.unlock() }
		return lockedPlan
	}

	func update(plan: MXMasterDevicePlan) {
		lock.lock()
		lockedPlan = plan
		lock.unlock()
		Self.runLoop.perform { [self] in syncTap() }
	}

	func start() {
		Self.runLoop.perform { [self] in syncTap() }
	}

	func stop() {
		Self.runLoop.performAndWait { [self] in removeTap() }
	}

	// MARK: Tap thread

	/// Creates the tap when clicks are referenced and removes it otherwise,
	/// so an unmapped click never passes through ControllerKeys at all.
	private func syncTap() {
		guard plan.interceptsClicks else {
			removeTap()
			return
		}
		guard tap == nil else { return }
		let retained = Unmanaged.passRetained(self)
		guard let port = CGEvent.tapCreate(
			tap: .cgSessionEventTap,
			place: .headInsertEventTap,
			options: .defaultTap,
			eventsOfInterest: Self.eventMask,
			callback: { _, type, event, userInfo in
				guard let userInfo else { return Unmanaged.passUnretained(event) }
				return Unmanaged<MXMasterClickTap>.fromOpaque(userInfo).takeUnretainedValue().handle(type: type, event: event)
			},
			userInfo: retained.toOpaque()
		) else {
			retained.release()
			NSLog("[ControllerKeys] MX Master click tap unavailable (Accessibility not granted?)")
			return
		}
		let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
		CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
		CGEvent.tapEnable(tap: port, enable: true)
		tap = port
		source = runLoopSource
		retainedSelf = retained
	}

	private func removeTap() {
		releaseCaptured()
		guard let tap else { return }
		CGEvent.tapEnable(tap: tap, enable: false)
		if let source { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes) }
		CFMachPortInvalidate(tap)
		self.tap = nil
		source = nil
		retainedSelf?.release()
		retainedSelf = nil
	}

	private func releaseCaptured() {
		for button in captured { onButton(button, false) }
		captured.removeAll()
	}

	private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
		let pass = Unmanaged.passUnretained(event)
		switch type {
		case .tapDisabledByTimeout, .tapDisabledByUserInput:
			// A disabled tap means the system let some ups through unseen.
			releaseCaptured()
			if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
			return pass
		case .leftMouseDown, .rightMouseDown:
			let button: ControllerButton = type == .leftMouseDown ? .mxMasterLeftClick : .mxMasterRightClick
			guard isMXMaster(sender: event.getIntegerValueField(Self.senderIDField)),
				  !plan.usesNativeBehavior(button, hasBinding: hasBinding) else { return pass }
			captured.insert(button)
			onButton(button, true)
			return nil
		case .leftMouseUp, .rightMouseUp:
			let button: ControllerButton = type == .leftMouseUp ? .mxMasterLeftClick : .mxMasterRightClick
			guard captured.remove(button) != nil else { return pass }
			onButton(button, false)
			return nil
		case .leftMouseDragged, .rightMouseDragged:
			let button: ControllerButton = type == .leftMouseDragged ? .mxMasterLeftClick : .mxMasterRightClick
			// Keep the pointer moving without a drag apps never saw start.
			if captured.contains(button) { event.type = .mouseMoved }
			return pass
		default:
			return pass
		}
	}

	private func isMXMaster(sender: Int64) -> Bool {
		guard sender != 0 else { return false }
		if let known = senderIsMXMaster[sender] { return known }
		if senderIsMXMaster.count > 64 { senderIsMXMaster.removeAll() }
		let result = Self.serviceIsMXMaster(registryID: UInt64(bitPattern: sender))
		senderIsMXMaster[sender] = result
		return result
	}

	/// The sending service is the mouse itself over Bluetooth, or a Logitech
	/// receiver it's paired to.
	static func serviceIsMXMaster(registryID: UInt64) -> Bool {
		let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(registryID))
		guard service != 0 else { return false }
		defer { IOObjectRelease(service) }
		func property(_ key: String) -> Any? {
			IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
		}
		return MXMasterIdentity.isMXMasterService(
			vendorID: property("VendorID") as? Int,
			productID: property("ProductID") as? Int,
			product: property("Product") as? String
		)
	}
}
