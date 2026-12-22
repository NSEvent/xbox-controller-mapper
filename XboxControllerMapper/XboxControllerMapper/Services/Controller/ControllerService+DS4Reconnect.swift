import Foundation
import GameController
import IOKit
import IOKit.hid

/// Per HID registration, independent of GCController object lifetime. A DS4
/// may reconnect in basic Bluetooth mode (0x01, no touch samples). Reading
/// calibration feature 0x02 enables extended input without changing LEDs or
/// rumble. See Linux hid-sony.c, dualshock4_get_calibration_data().
nonisolated final class DS4BluetoothInputRecovery: @unchecked Sendable {
	private static let queue = DispatchQueue(label: "com.controllerkeys.ds4.feature", qos: .utility)
	private let lock = NSLock()
	private var finished = false
	private var inFlight = false
	private var remainingAttempts = 2
	private var sawBasic = false
	private var sawExtended = false
	private var sawTouchSamples = false

	/// Aggregate flags for this registration only. No HID data or identifiers.
	var reportStatus: [String: Any] {
		lock.withLock {
			["basicReportsReceived": sawBasic, "extendedReportsReceived": sawExtended,
			 "touchSamplesReceived": sawTouchSamples, "extendedModeRequests": 2 - remainingAttempts]
		}
	}

	static func matches(vendorID: Int, productID: Int, transport: String?) -> Bool {
		vendorID == 0x054C && (productID == 0x05C4 || productID == 0x09CC)
			&& transport?.lowercased() == "bluetooth"
	}

	func observe(reportID: UInt32, length: Int, firstByte: UInt8, sampleCount: UInt8 = 0) {
		if reportID == 1, length > 0, firstByte == 1 { lock.withLock { sawBasic = true } }
		// Zero touch samples is normal when idle. Do not require a finger
		// on the pad to recognize that the extended stream is already live.
		guard reportID == 0x11, length == 78, firstByte == 0x11 else { return }
		let first = lock.withLock {
			sawExtended = true
			if (1...4).contains(sampleCount) { sawTouchSamples = true }
			guard !finished else { return false }
			finished = true
			return true
		}
		if first { NSLog("[ControllerKeys] DS4 extended Bluetooth input received") }
	}

	func cancel() {
		lock.withLock { finished = true }
	}

	func attempt(quadrantsEnabled: Bool, read: () -> Void) {
		let shouldRead = lock.withLock {
			guard quadrantsEnabled, !finished, !inFlight, remainingAttempts > 0 else { return false }
			remainingAttempts -= 1
			inFlight = true
			return true
		}
		guard shouldRead else { return }
		defer { lock.withLock { inFlight = false } }
		read()
	}

	@MainActor
	func arm(device: IOHIDDevice, service: ControllerService) {
		for delay in [0.2, 1.2] {
			DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak service] in
				guard let self, let service, service.threadSafeIsDualShock else { return }
				let quadrantsEnabled = service.touchpadInputMode == .quadrants
				// The synchronous Bluetooth request can block. Check cancellation
				// on the worker too in case this registration has been retired.
				Self.queue.async { [weak self] in
					self?.attempt(quadrantsEnabled: quadrantsEnabled) {
						var bytes = [UInt8](repeating: 0, count: 37)
						bytes[0] = 0x02
						var length = CFIndex(bytes.count)
						let result = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0x02, &bytes, &length)
						NSLog("[ControllerKeys] DS4 requested extended Bluetooth input result=0x%08X", result)
					}
				}
			}
		}
	}
}

@MainActor
extension ControllerService {
	/// The generic HID manager sees gamepad arrivals independently of GC.
	/// macOS can keep the old GCController alive across a Bluetooth cycle
	/// while replacing its IORegistry service. Rebind a stale registration
	/// even if no new GC notification has arrived.
	func ds4HIDAppeared(_ device: IOHIDDevice) {
		guard let controller = connectedController,
			  let gamepad = controller.extendedGamepad as? GCDualShockGamepad,
			  threadSafeIsDualShock,
			  !psHIDRegistrations.contains(where: {
				  IOHIDDeviceGetService($0.device) == IOHIDDeviceGetService(device)
			  }) else { return }
		setupTouchpadHandlers(for: controller, primary: gamepad.touchpadPrimary,
							  secondary: gamepad.touchpadSecondary, button: gamepad.touchpadButton)
		setupPlayStationHIDMonitoring()
		startKeepAliveTimer()
	}
}
