import Foundation
import IOKit
import IOKit.hid

// MARK: - Nintendo Pro Controller HID Monitoring (Home and Capture)


/// The Home button on the Nintendo Switch Pro Controller is intercepted by macOS
/// and not exposed via GCExtendedGamepad or physicalInputProfile.
/// We monitor raw HID input reports to detect it directly.
///
/// Pro Controller Bluetooth HID report formats:
///
/// Simple report (Report ID 0x3F, 11 bytes) — default Bluetooth mode:
///   Bytes 0-1: 16 button bits (Usage Page 9, Usages 1-16)
///     Byte 0: Y(0x01) B(0x02) A(0x04) X(0x08) L(0x10) R(0x20) ZL(0x40) ZR(0x80)
///     Byte 1: Minus(0x01) Plus(0x02) LStick(0x04) RStick(0x08) Home(0x10) Capture(0x20)
///   Byte 2: Hat switch (4 bits) + padding (4 bits)
///   Bytes 3-10: 4x 16-bit axes (sticks)
///
/// Standard full report (Report ID 0x30, 49 bytes) — enabled by subcommand:
///   Byte 0: Timer
///   Byte 1: Battery/connection info
///   Byte 2: buttons1 — Y(0x01) X(0x02) B(0x04) A(0x08) SR_R(0x10) SL_R(0x20) R(0x40) ZR(0x80)
///   Byte 3: buttons2 — Minus(0x01) Plus(0x02) RStick(0x04) LStick(0x08) Home(0x10) Capture(0x20)
///   Byte 4: buttons3 — Down(0x01) Up(0x02) Right(0x04) Left(0x08) SR_L(0x10) SL_L(0x20) L(0x40) ZL(0x80)
///   Bytes 5-10: Stick data
///   Bytes 11+: IMU data

/// Neutral reports alone do not prove a clone sends Capture. Until the first
/// raw press, keep GameController working. After that, ignore its delayed
/// screenshot callbacks, even if they arrive after the raw release.
nonisolated struct NintendoCaptureState {
	let session = UUID()
	private(set) var usesHID = false
	private(set) var isPressed = false
	private(set) var hasDeliveredInput = false

	mutating func accept(pressed: Bool, raw: Bool) -> Bool {
		if raw && pressed { usesHID = true }
		guard raw == usesHID, pressed != isPressed else { return false }
		isPressed = pressed
		hasDeliveredInput = true
		return true
	}
}

/// Weak callback context to prevent use-after-free when ControllerService is deallocated.
fileprivate final class NintendoHIDCallbackContext {
	weak var service: ControllerService?
	let readCapture: Bool
	init(service: ControllerService, readCapture: Bool) {
		self.service = service
		self.readCapture = readCapture
	}
}

/// Per-device registration state. Mirrors PlayStationHIDRegistration: each
/// matched device gets its own report buffer and callback context so multiple
/// devices never share a buffer, and cleanup can unregister every registration.
struct NintendoHIDRegistration {
    let device: IOHIDDevice
    let reportBuffer: UnsafeMutablePointer<UInt8>
	let reportBufferSize: Int
    let callbackContext: UnsafeMutableRawPointer
}

@MainActor
extension ControllerService {

	// Switch-mode clones can advertise 362 bytes even though 0x30 uses 49.
	nonisolated static func nintendoReportBufferSize(maximum: Int?) -> Int {
		min(4096, max(64, maximum ?? 0))
	}

    func setupNintendoHIDMonitoring() {
        // Clean up any previous monitoring
        if nintendoHIDManager != nil || !nintendoHIDRegistrations.isEmpty {
            cleanupNintendoHIDMonitoring()
        }

        nintendoHIDManager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        guard let manager = nintendoHIDManager else { return }

		IOHIDManagerSetDeviceMatchingMultiple(manager, NintendoHIDDriverDescriptor().matchingCFArray)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))

        if let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
            for device in devices {
				// Multiple Pro-compatible pads share a VID/PID. Only the
				// framework can identify the active one in that case.
				setupNintendoHIDDeviceCallback(device, readCapture: devices.count == 1)
            }
        }
    }

    private func setupNintendoHIDDeviceCallback(_ device: IOHIDDevice, readCapture: Bool) {
        // Whether this is a genuine Pro Controller or an 8BitDo clone is decided
        // behaviorally by SticklessDpadCloneDetector (fed clean raw-HID stick
        // axes in handleNintendoHIDReport), not from the unreliable manufacturer
        // string — a genuine pad over Bluetooth can report an empty manufacturer
        // too. Once the detector latches, handleNintendoHIDReport drives the
        // left stick from raw HID and the GameController phantom stick is ignored.

		let maximum = IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int
		let size = Self.nintendoReportBufferSize(maximum: maximum)
		let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
		let ctx = NintendoHIDCallbackContext(service: self, readCapture: readCapture)
        let retainedContext = Unmanaged.passRetained(ctx).toOpaque()
        nintendoHIDRegistrations.append(
            NintendoHIDRegistration(
                device: device,
                reportBuffer: buffer,
				reportBufferSize: size,
                callbackContext: retainedContext
            )
        )

		IOHIDDeviceRegisterInputReportCallback(device, buffer, size, { context, result, sender, type, reportID, report, reportLength in
			guard result == kIOReturnSuccess, let context else { return }
            let holder = Unmanaged<NintendoHIDCallbackContext>.fromOpaque(context).takeUnretainedValue()
            guard let service = holder.service else { return }
			service.handleNintendoHIDReport(
				reportID: reportID, report: report, length: Int(reportLength), readCapture: holder.readCapture
			)
        }, retainedContext)

        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
		NSLog("[ControllerKeys] Nintendo HID monitoring started (direct Capture: %d)", readCapture)
    }

    func cleanupNintendoHIDMonitoring() {
        // Same ordering as cleanupHIDMonitoring — unregister callbacks first,
        // then unschedule, close the manager, and only then release contexts
        // and deallocate buffers.

        for registration in nintendoHIDRegistrations {
            IOHIDDeviceRegisterInputReportCallback(
                registration.device,
                registration.reportBuffer,
				registration.reportBufferSize,
                nil,
                nil
            )
        }

        for registration in nintendoHIDRegistrations {
            IOHIDDeviceUnscheduleFromRunLoop(
                registration.device,
                CFRunLoopGetCurrent(),
                CFRunLoopMode.defaultMode.rawValue
            )
        }

        if let manager = nintendoHIDManager {
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        }
        nintendoHIDManager = nil

        for registration in nintendoHIDRegistrations {
            Unmanaged<NintendoHIDCallbackContext>.fromOpaque(registration.callbackContext).release()
            registration.reportBuffer.deallocate()
        }
        nintendoHIDRegistrations.removeAll()
		let releaseCapture = storage.lock.withLock {
			// The release edge may still be queued for the outgoing session.
			let held = storage.nintendoCapture.hasDeliveredInput && storage.activeButtons.contains(.share)
			storage.nintendoCapture = NintendoCaptureState()
			return held
		}
		if releaseCapture { handleButton(.share, pressed: false) }
    }

    /// Parse Nintendo Pro Controller HID input reports for Home, Capture and,
    /// on stickless clones, the d-pad-driven left stick.
	nonisolated func handleNintendoHIDReport(
		reportID: UInt32, report: UnsafeMutablePointer<UInt8>, length: Int, readCapture: Bool
	) {
        // Diagnostic aid for bringing up new clone controllers: set CK_HID_DUMP=1
        // to log raw report bytes whenever they change (deduped). Off by default;
        // HID reports arrive regardless of app focus, so launch the app binary
        // directly and read its stderr while pressing buttons.
        if Self.hidDumpEnabled {
            Self.logChangedReport(reportID: reportID, report: report, length: length)
        }
        guard let parsed = NintendoHIDParser().parse(
            reportID: reportID,
            report: UnsafePointer(report),
            length: length
        ) else { return }

        // Raw-HID left-stick override for stickless clones (8BitDo Zero 2 etc.).
        // macOS funnels the d-pad through the phantom Pro-Controller stick and
        // mis-calibrates its sign per connection; the raw 0x3F/0x30 axes are
        // deterministic, so once we've identified a clone we drive the left
        // stick from them directly. The raw axes are also the cleanest signal
        // for clone detection (exact digital values — a genuine analog stick
        // sweeps through intermediate magnitudes), so we always feed them to the
        // detector; genuine Pro Controllers reveal their analog stick and never
        // latch, so their stick keeps coming from GameController.
        if let x = parsed.leftStickX, let y = parsed.leftStickY {
            sticklessCloneDetector.noteLeftStick(CGPoint(x: CGFloat(x), y: CGFloat(y)))
            if sticklessCloneDetector.isSticklessClone {
                updateLeftStick(x: x, y: y)
            }
        }

		if readCapture, let pressed = parsed.nintendoCapture {
			routeNintendoCapture(pressed: pressed, raw: true)
		}

        guard let homePressed = parsed.nintendoHome else { return }

        storage.lock.lock()
        let homeChanged = homePressed != storage.lastNintendoHomeState
        if homeChanged {
            storage.lastNintendoHomeState = homePressed
        }
        storage.lastInputTime = CFAbsoluteTimeGetCurrent()
        storage.lock.unlock()

        if homeChanged {
            controllerQueue.async { [weak self] in
                self?.handleButton(.xbox, pressed: homePressed)
            }
        }
    }

	nonisolated func routeNintendoCapture(pressed: Bool, raw: Bool) {
		storage.lock.withLock {
			guard storage.nintendoCapture.accept(pressed: pressed, raw: raw) else { return }
			let session = storage.nintendoCapture.session
			controllerQueue.async { [weak self] in
				guard let self, self.storage.lock.withLock({ self.storage.nintendoCapture.session == session }) else { return }
				self.handleButton(.share, pressed: pressed)
			}
		}
	}

    // MARK: - Raw report diagnostic (CK_HID_DUMP=1)

    nonisolated static let hidDumpEnabled = ProcessInfo.processInfo.environment["CK_HID_DUMP"] == "1"
    nonisolated(unsafe) private static var lastDumpBytes: [UInt8] = []
    private static let dumpLock = NSLock()

    nonisolated static func logChangedReport(reportID: UInt32, report: UnsafeMutablePointer<UInt8>, length: Int) {
        let n = min(length, 16)
        var bytes = [UInt8](repeating: 0, count: n)
        for i in 0..<n { bytes[i] = report[i] }
        dumpLock.lock()
        let changed = bytes != lastDumpBytes
        if changed { lastDumpBytes = bytes }
        dumpLock.unlock()
        guard changed else { return }
        let hex = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        NSLog("[CK_HID_DUMP] id=0x%02X len=%d  %@", reportID, length, hex)
    }
}
