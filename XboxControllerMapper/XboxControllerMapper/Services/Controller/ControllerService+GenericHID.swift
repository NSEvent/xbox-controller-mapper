import Foundation
import GameController
import IOKit
import IOKit.hid

// MARK: - Generic HID Controller Fallback

/// Weak callback context for generic HID device matching/removal callbacks.
/// Prevents use-after-free when ControllerService is deallocated while a HID
/// callback fires on the run loop.
fileprivate final class GenericHIDCallbackContext {
    weak var service: ControllerService?
    init(service: ControllerService) { self.service = service }
}

private let genericHIDSetupQueue = DispatchQueue(label: "com.controllerkeys.generic-hid.setup", qos: .utility)

@MainActor
extension ControllerService {

    func setupGenericHIDMonitoring() {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        genericHIDManager = manager

        let ctx = GenericHIDCallbackContext(service: self)
        let retainedContext = Unmanaged.passRetained(ctx).toOpaque()
        genericHIDCallbackContext = retainedContext
        let context = UnsafeMutableRawPointer(retainedContext)

        genericHIDSetupQueue.async {
			let knownMappingCriteria = GameControllerDatabase.shared
				.knownVendorProductPairs(excludingVendors: GenericHIDDriverDescriptor.excludedVendorIDs)
			let descriptor = GenericHIDDriverDescriptor(knownVendorProductPairs: knownMappingCriteria)
			let criteria = descriptor.matchingCFArray

            guard CFArrayGetCount(criteria) > 0 else { return }
            IOHIDManagerSetDeviceMatchingMultiple(manager, criteria)

            IOHIDManagerRegisterDeviceMatchingCallback(manager, genericHIDDeviceMatched, context)
            IOHIDManagerRegisterDeviceRemovalCallback(manager, genericHIDDeviceRemoved, context)

            IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    func cleanupGenericHIDMonitoring() {
        genericHIDFallbackTimer?.cancel()
        genericHIDFallbackTimer = nil
        genericHIDPendingFallbackDevice = nil
        genericHIDController?.stop()
        genericHIDController = nil

        let manager = genericHIDManager
        let context = genericHIDCallbackContext
        genericHIDManager = nil
        genericHIDCallbackContext = nil

        // Tear down on the same serial queue used by setup so cleanup can never
        // overtake an in-flight registration (which would unregister/release a
        // context IOKit is about to retain). Order: unregister → unschedule → close.
        genericHIDSetupQueue.async {
            if let manager {
                IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
                IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
                IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
                IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            }
            if let context {
                // Release on the main queue: callbacks fire on the main run loop,
                // so any callback already executing when we unscheduled has
                // finished by the time this block runs.
                DispatchQueue.main.async {
                    Unmanaged<GenericHIDCallbackContext>.fromOpaque(context).release()
                }
            }
        }
    }

	// A software joystick named VirtualHID can arrive through either IOKit or
	// GameController. Keep it usable by itself, but never let callback order
	// decide whether the physical Cyborg gets its numbered-button driver.
	enum GenericHIDConnectionPlan: Equatable {
		case ignore, waitForGameController, openCyborg
	}

	static func genericHIDConnectionPlan(
		vendorID: Int, productID: Int, activeName: String?
	) -> GenericHIDConnectionPlan {
		if AzeronCyborgIdentity.matches(vendorID: vendorID, productID: productID),
		   activeName == nil || isVirtualHID(activeName) {
			return .openCyborg
		}
		return activeName == nil ? .waitForGameController : .ignore
	}

	static func isVirtualHID(_ name: String?) -> Bool {
		name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "virtualhid"
	}

	private static func isVirtualGameController(_ controller: GCController) -> Bool {
		isVirtualHID(ControllerIdentityResolver.displayName(
			vendorName: controller.vendorName, productCategory: controller.productCategory
		))
	}

	func shouldDeferToCyborg(_ controller: GCController) -> Bool {
		isGenericController && Self.isVirtualGameController(controller)
			&& storage.lock.withLock { storage.numberedHIDDevice?.kind == .azeronCyborg }
	}

    func genericDeviceAppeared(_ device: IOHIDDevice) {
        // The S29 ring rides the Bluetooth LE matching criteria too; it has its
        // own seized decoder (S29RingInputService) and must never be adopted
        // as a generic gamepad.
        guard !S29RingIdentity.matches(device: device) else { return }
		guard !XiaomiRemoteIdentity.matches(device) else { return }

        let vendorID = IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int ?? 0
        let productID = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int ?? 0
		if DS4BluetoothInputRecovery.matches(
			vendorID: vendorID, productID: productID,
			transport: IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String
		) {
			ds4HIDAppeared(device)
		}
		let plan = Self.genericHIDConnectionPlan(
			vendorID: vendorID, productID: productID, activeName: isConnected ? controllerName : nil
		)
		guard plan != .ignore else { return }
        let version = IOHIDDeviceGetProperty(device, kIOHIDVersionNumberKey as CFString) as? Int ?? 0
        let transport = IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String
		let hasKnownMapping = GameControllerDatabase.shared.hasKnownVendorProduct(
		    vendorID: vendorID,
		    productID: productID
		)
		let canUseKnownMapping = hasKnownMapping && GenericHIDController.canUseKnownMapping(from: device)
		guard canUseKnownMapping || GenericHIDController.canInferMapping(from: device) else { return }

		if plan == .openCyborg {
			// Open immediately. A later match must not replace this candidate in
			// the shared one-second fallback timer, even during startup.
			attemptGenericFallback(device: device, vendorID: vendorID, productID: productID,
								   version: version, transport: transport)
			return
		}

        // Wait 1 second to give GameController framework priority
        genericHIDFallbackTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            self?.attemptGenericFallback(device: device, vendorID: vendorID,
                                         productID: productID, version: version,
                                         transport: transport)
        }
        genericHIDFallbackTimer = timer
        genericHIDPendingFallbackDevice = device
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: timer)
    }

    func attemptGenericFallback(device: IOHIDDevice, vendorID: Int, productID: Int,
                                         version: Int, transport: String?) {
		if genericHIDPendingFallbackDevice == device {
			genericHIDPendingFallbackDevice = nil
			genericHIDFallbackTimer = nil
		}
		guard Self.genericHIDConnectionPlan(
			vendorID: vendorID, productID: productID, activeName: isConnected ? controllerName : nil
		) != .ignore else { return }

	let guid = GameControllerDatabase.constructGUID(
		vendorID: vendorID,
		productID: productID,
		version: version,
		transport: transport
	)
	let productName = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String
	let fallbackName = productName?.isEmpty == false ? productName! : "Generic HID Controller"
	let layout = HIDElementLayout.layout(for: device)
	let sdlMapping = AzeronCyborgIdentity.matches(vendorID: vendorID, productID: productID)
		? nil
		: GameControllerDatabase.shared.lookup(
			vendorID: vendorID, productID: productID,
			version: version, transport: transport,
			compatibleWith: layout
		)
	let numberedDevice = NumberedHIDDevice.resolve(
		vendorID: vendorID,
		productID: productID,
		layout: layout,
		hasSDLMapping: sdlMapping != nil
	)
	let resolvedMapping: SDLControllerMapping?
	switch numberedDevice?.kind {
	case .azeronCyborg?, .joystick?:
		let name = numberedDevice?.kind == .azeronCyborg
			? AzeronCyborgIdentity.controllerName(productID: productID)
			: fallbackName
		resolvedMapping = layout.map { GenericHIDController.numberedMapping(layout: $0, name: name, guid: guid) }
	case .gamepadExtras?, nil:
		resolvedMapping = sdlMapping ?? GenericHIDController.inferredMapping(
			for: device,
			fallbackName: fallbackName,
			guid: guid
		)
	}
	guard let mapping = resolvedMapping else {
            #if DEBUG
            print("[GenericHID] No mapping found for GUID: \(guid) (vendor=0x\(String(vendorID, radix: 16)), product=0x\(String(productID, radix: 16)))")
            #endif
            return
        }

        guard let controller = GenericHIDController(
			device: device,
			mapping: mapping,
			emitsNumberedButtons: numberedDevice != nil
		) else {
            #if DEBUG
            print("[GenericHID] Failed to initialize controller for: \(mapping.name)")
            #endif
            return
        }

        // Wire callbacks through existing input handling
		controller.onButtonAction = { [weak self, weak controller] button, pressed in
			// GenericHIDController schedules its callbacks on the main run loop.
			guard let self, let controller, self.genericHIDController === controller else { return }
			self.routeActiveControllerButton(button, pressed: pressed)
		}
        controller.onLeftStickMoved = { [weak self] x, y in
            self?.updateLeftStick(x: x, y: y)
        }
        controller.onRightStickMoved = { [weak self] x, y in
            self?.updateRightStick(x: x, y: y)
        }
        controller.onLeftTriggerChanged = { [weak self] value, pressed in
            self?.updateLeftTrigger(value, pressed: pressed)
        }
        controller.onRightTriggerChanged = { [weak self] value, pressed in
            self?.updateRightTrigger(value, pressed: pressed)
        }

        guard controller.start() else {
            #if DEBUG
            print("[GenericHID] Failed to open device for: \(mapping.name)")
            #endif
            return
        }
		// Open first so a failed claim leaves a working virtual source intact.
		genericHIDFallbackTimer?.cancel()
		genericHIDFallbackTimer = nil
		genericHIDPendingFallbackDevice = nil
		if isConnected {
			genericHIDController?.stop()
			relinquishVirtualHIDForCyborg()
		}
        genericHIDController = controller
        resetControllerTypeState()
		// In the background the generic one-second fallback may win before
		// GameController publishes a DS4. Keep its ordinary controls intact
		// and attach only the missing touch report to this exact device.
		if DS4BluetoothInputRecovery.matches(vendorID: vendorID, productID: productID, transport: transport) {
			storage.lock.withLock {
				storage.applyControllerTypeLocked(.dualShock)
				resetTouchpadStateLocked()
			}
			setupHIDDeviceCallback(device, touchpadOnly: true)
		}
        currentControllerIdentity = ControllerIdentityResolver.identity(for: device, fallbackName: mapping.name)
        isGenericController = true
        controllerName = mapping.name
		if let numberedDevice {
			storage.lock.lock()
			storage.numberedHIDDevice = numberedDevice
			storage.lock.unlock()
		}
        if let model = Self.eightBitDoMinimapModel(forControllerName: mapping.name) {
            storage.lock.lock()
            storage.eightBitDoModel = model
            storage.lock.unlock()
        }
        // Ultimate 2 on the SDL path: its row already maps guide + paddle1-4,
        // so no raw-HID side channel is needed — only the Elite-style preview.
        if Self.isEightBitDoUltimate2(controllerName: mapping.name) {
            storage.lock.lock()
            storage.isEightBitDoUltimate2 = true
            storage.lock.unlock()
        }
		controllerMappingSource = mapping.platform == "Mac OS X" ? nil : "SDL \(mapping.platform) fallback"
		// Observers need the numbered-device descriptor when the connection publishes.
		isConnected = true
        reportControllerConnectionForTelemetry(fallback: .generic)
		recordCurrentControllerConnectionPreview()
        startDisplayUpdateTimer()

        #if DEBUG
        print("[GenericHID] Connected: \(mapping.name)")
        #endif
    }

    func genericDeviceRemoved(_ device: IOHIDDevice) {
        // Cancel a pending fallback armed for this device — otherwise the timer
        // could later promote a device that is already gone.
        if genericHIDPendingFallbackDevice == device {
            genericHIDFallbackTimer?.cancel()
            genericHIDFallbackTimer = nil
            genericHIDPendingFallbackDevice = nil
        }

        // Only handle if this is our active generic controller's device
        guard let controller = genericHIDController, controller.device == device else { return }
		let wasCyborg = storage.lock.withLock { storage.numberedHIDDevice?.kind == .azeronCyborg }
        controller.stop()
        genericHIDController = nil
		storage.lock.withLock { storage.numberedHIDDevice = nil }
        controllerDisconnected()

		// A still-present virtual device won't send another arrival notification.
		guard wasCyborg, !isConnected else { return }
		if let controller = GCController.controllers().first(where: { Self.isVirtualGameController($0) }) {
			activateGameController(controller, reason: "Cyborg removed")
		} else if let manager = genericHIDManager,
				  let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
			for candidate in devices where Self.isVirtualHID(
				IOHIDDeviceGetProperty(candidate, kIOHIDProductKey as CFString) as? String
			) {
				genericDeviceAppeared(candidate)
			}
		}
    }
}

// MARK: - Generic HID C Callbacks

private nonisolated func genericHIDDeviceMatched(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice) {
    guard let context = context else { return }
    let holder = Unmanaged<GenericHIDCallbackContext>.fromOpaque(context).takeUnretainedValue()
    guard let service = holder.service else { return }
    DispatchQueue.main.async {
        service.genericDeviceAppeared(device)
    }
}

private nonisolated func genericHIDDeviceRemoved(context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice) {
    guard let context = context else { return }
    let holder = Unmanaged<GenericHIDCallbackContext>.fromOpaque(context).takeUnretainedValue()
    guard let service = holder.service else { return }
    DispatchQueue.main.async {
        service.genericDeviceRemoved(device)
    }
}
