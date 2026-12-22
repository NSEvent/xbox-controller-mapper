import Foundation

/// DualShock 4 Bluetooth extended input (0x11). See hid-playstation.c,
/// dualshock4_input_report_bt. The 32-byte common payload follows 3 header
/// bytes. Each touch sample contains a timestamp and 2 packed contact slots.
private struct DS4TouchSample: Sendable {
	struct Point: Sendable {
		let x: Float
		let y: Float

		nonisolated init?(_ bytes: UnsafePointer<UInt8>) {
			guard bytes[0] & 0x80 == 0 else { return nil }
			let rawX = Int(bytes[1]) | (Int(bytes[2] & 0x0f) << 8)
			let rawY = Int(bytes[2] >> 4) | (Int(bytes[3]) << 4)
			guard rawX < 1920, rawY < 942 else { return nil }
			// Match GameController: center origin, positive y points up.
			x = 2 * Float(rawX) / 1919 - 1
			y = 1 - 2 * Float(rawY) / 941
		}
	}

	let primary: Point?
	let secondary: Point?

	nonisolated init(_ sample: UnsafePointer<UInt8>) {
		primary = Point(sample + 1)
		secondary = Point(sample + 5)
	}
}

extension ControllerService {
	/// Raw reports arrive every few milliseconds during a touch. Keep a
	/// short grace period for queued framework events after the final lift.
	nonisolated func usesRawDS4Touchpad(now: TimeInterval) -> Bool {
		storage.lock.withLock {
			guard storage.isDualShock, let time = storage.ds4TouchReportTime else { return false }
			if now - time < 0.1 { return true }
			storage.ds4TouchReportTime = nil
			storage.ds4TouchClickHeld = false
			return false
		}
	}

	/// GameController can withhold touchpad callbacks after reconnecting in
	/// the background (#227). A real HID contact bit also lets us accept the
	/// first stationary touch instead of treating it as an idle axis value.
	/// The PlayStation HID callbacks and routed GC events run on the main loop.
	nonisolated func handleDS4BluetoothTouchpad(_ report: UnsafePointer<UInt8>, length: Int) {
		guard length == 78, report[0] == 0x11, report[35] <= 4 else { return }
		let count = Int(report[35])
		let clicked = report[9] & 0x02 != 0
		let eligible = storage.lock.withLock {
			guard storage.isBluetoothConnection, storage.isDualShock else { return false }
			// Finish any press or gesture already underway after a mode switch.
			let finishingTouch = storage.ds4TouchReportTime != nil &&
				(storage.isTouchpadTouching || storage.isTouchpadSecondaryTouching)
			return storage.touchpadInputMode == .quadrants || storage.ds4TouchClickHeld || finishingTouch
		}
		guard eligible else { return }

		// A button edge can arrive without a new sample for a stationary
		// finger. Do not reinterpret zero samples as a finger lift.
		if clicked && count == 0 { pressDS4TouchpadIfNeeded() }
		for index in 0..<count {
			let sample = DS4TouchSample(report + 36 + 9 * index)
			let (hadPrimary, hadSecondary, held) = storage.lock.withLock {
				(storage.isTouchpadTouching, storage.isTouchpadSecondaryTouching, storage.ds4TouchClickHeld)
			}
			guard sample.primary != nil || sample.secondary != nil || hadPrimary || hadSecondary || held else { continue }
			storage.lock.withLock { storage.ds4TouchReportTime = CFAbsoluteTimeGetCurrent() }

			if let point = sample.primary {
				updateTouchpad(x: point.x, y: point.y, isTouching: true)
			}
			if let point = sample.secondary {
				updateTouchpadSecondary(x: point.x, y: point.y, isTouching: true)
			} else if hadSecondary {
				updateTouchpadSecondary(x: 0, y: 0, isTouching: false)
				storage.lock.withLock { storage.touchpadSecondaryLastTouchTime = 0 }
			}

			// Register the click before a simultaneous lift can emit a tap.
			if clicked && !held { pressDS4TouchpadIfNeeded() }
			if sample.primary == nil && hadPrimary {
				updateTouchpad(x: 0, y: 0, isTouching: false)
			}
		}

		if !clicked {
			let release = storage.lock.withLock {
				guard storage.ds4TouchClickHeld else { return false }
				storage.ds4TouchClickHeld = false
				storage.ds4TouchReportTime = CFAbsoluteTimeGetCurrent()
				return true
			}
			if release { updateTouchpadClick(pressed: false) }
		}
	}

	private nonisolated func pressDS4TouchpadIfNeeded() {
		let shouldPress = storage.lock.withLock {
			guard storage.isTouchpadTouching, !storage.ds4TouchClickHeld else { return false }
			storage.ds4TouchClickHeld = true
			storage.ds4TouchReportTime = CFAbsoluteTimeGetCurrent()
			// The framework might have delivered this edge first.
			return storage.activeTouchpadClickButton == nil && !storage.touchpadTwoFingerClickArmed
		}
		if shouldPress { updateTouchpadClick(pressed: true) }
	}
}
