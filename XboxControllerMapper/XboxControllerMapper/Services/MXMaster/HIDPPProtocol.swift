import Foundation

/// Logitech HID++ 2.0, the vendor protocol the MX Master family speaks
/// alongside its normal HID mouse reports. Only the slice ControllerKeys needs
/// lives here: long-report framing, feature lookup, and decoding the
/// notifications a diverted control or wheel sends.
///
/// Every request is a 20-byte long report (ID 0x11):
///
///     11 <device> <featureIndex> <function << 4 | softwareID> <16 param bytes>
///
/// A reply echoes the first four bytes; an error reply uses feature index 0xFF
/// and carries the error code in byte 5. Notifications (diverted buttons,
/// wheel motion) use software ID 0, which is how they're told apart from
/// replies to our own requests.
nonisolated enum HIDPP {
	static let longReportID: UInt8 = 0x11
	static let shortReportID: UInt8 = 0x10
	static let longReportLength = 20
	/// Direct Bluetooth devices answer on 0xFF; receiver-paired devices on 1…6.
	static let directDeviceIndex: UInt8 = 0xFF
	static let errorFeatureIndex: UInt8 = 0xFF
	/// Any non-zero nibble works; distinct from Options+ (0x01) so replies to
	/// another app's requests are never mistaken for ours.
	static let softwareID: UInt8 = 0x0B

	enum Feature: UInt16, CaseIterable, Sendable {
		case root = 0x0000
		case deviceName = 0x0005
		case wirelessDeviceStatus = 0x1D4B
		case reprogControls = 0x1B04
		case smartShift = 0x2110
		case hiResWheel = 0x2121
		case thumbWheel = 0x2150
		case adjustableDPI = 0x2201
	}

	static func request(device: UInt8, featureIndex: UInt8, function: UInt8, params: [UInt8] = []) -> [UInt8] {
		var report = [UInt8](repeating: 0, count: longReportLength)
		report[0] = longReportID
		report[1] = device
		report[2] = featureIndex
		report[3] = (function << 4) | softwareID
		for (offset, byte) in params.prefix(longReportLength - 4).enumerated() {
			report[4 + offset] = byte
		}
		return report
	}

	enum Reply: Equatable {
		/// Reply to our request; payload starts at byte 4.
		case response(featureIndex: UInt8, function: UInt8, payload: [UInt8])
		case error(featureIndex: UInt8, function: UInt8, code: UInt8)
		/// Device-initiated report (software ID 0).
		case notification(featureIndex: UInt8, function: UInt8, payload: [UInt8])
	}

	static func parse(report: [UInt8], device: UInt8) -> Reply? {
		guard report.count >= 7,
			  report[0] == longReportID || report[0] == shortReportID,
			  report[1] == device else { return nil }
		// HID++ 1.0 error (0x8F), e.g. from an empty receiver slot.
		if report[0] == shortReportID, report[2] == 0x8F {
			guard report[4] & 0x0F == softwareID else { return nil }
			return .error(featureIndex: report[3], function: report[4] >> 4, code: report[5])
		}
		if report[2] == errorFeatureIndex {
			guard report[4] & 0x0F == softwareID else { return nil }
			return .error(featureIndex: report[3], function: report[4] >> 4, code: report[5])
		}
		let function = report[3] >> 4
		let payload = Array(report[4...])
		switch report[3] & 0x0F {
		case softwareID:
			return .response(featureIndex: report[2], function: function, payload: payload)
		case 0:
			return .notification(featureIndex: report[2], function: function, payload: payload)
		default:
			return nil
		}
	}

	static func uint16(_ bytes: [UInt8], at index: Int) -> UInt16 {
		guard bytes.count > index + 1 else { return 0 }
		return UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1])
	}

	static func int16(_ bytes: [UInt8], at index: Int) -> Int {
		Int(Int16(bitPattern: uint16(bytes, at: index)))
	}

	static func bigEndian(_ value: UInt16) -> [UInt8] {
		[UInt8(value >> 8), UInt8(value & 0xFF)]
	}
}

// MARK: - REPROG_CONTROLS_V4 (0x1B04)

nonisolated extension HIDPP {
	/// Control IDs on the MX Master 3 / 3S. Left and right click (0x50, 0x51)
	/// report as not divertable, so they always keep their native behavior.
	enum ControlID: UInt16, CaseIterable, Sendable {
		case middle = 0x0052
		case back = 0x0053
		case forward = 0x0056
		case gesture = 0x00C3
		case modeShift = 0x00C4
	}

	/// Flags byte of getCidInfo: bit 5 marks a divertable control.
	static let controlFlagDivertable: UInt8 = 0x20

	/// setCidReporting: divert (bit 0) with its "valid" bit (bit 1), so the
	/// write touches nothing else (no persist, raw XY or remap).
	static func setControlReportingParams(_ control: UInt16, divert: Bool) -> [UInt8] {
		bigEndian(control) + [divert ? 0x03 : 0x02, 0x00, 0x00]
	}

	/// The divertedButtonsEvent payload lists up to four held control IDs;
	/// an empty list means every diverted control is up.
	static func heldControls(fromDivertedButtonsPayload payload: [UInt8]) -> Set<UInt16> {
		var held = Set<UInt16>()
		for offset in stride(from: 0, to: min(payload.count, 8) - 1, by: 2) {
			let control = uint16(payload, at: offset)
			if control != 0 { held.insert(control) }
		}
		return held
	}
}

// MARK: - HIRES_WHEEL (0x2121) and THUMB_WHEEL (0x2150)

nonisolated extension HIDPP {
	/// getWheelMode / setWheelMode byte: bit 0 sends motion as HID++
	/// notifications instead of HID scroll, bit 1 is high-resolution
	/// reporting, bit 2 inverts direction.
	struct WheelMode: OptionSet, Equatable, Sendable {
		let rawValue: UInt8
		static let diverted = WheelMode(rawValue: 0x01)
		static let highResolution = WheelMode(rawValue: 0x02)
		static let inverted = WheelMode(rawValue: 0x04)
	}

	/// Signed wheel motion from a diverted wheel's notification. In low
	/// resolution each unit is one ratchet notch; positive is away from the
	/// user (scroll up).
	static func verticalWheelDelta(fromPayload payload: [UInt8]) -> Int {
		int16(payload, at: 1)
	}

	/// Thumb wheel status: reporting mode (0 = HID, 1 = diverted) and invert.
	struct ThumbWheelReporting: Equatable, Sendable {
		var diverted: Bool
		var inverted: Bool

		init(diverted: Bool, inverted: Bool) {
			self.diverted = diverted
			self.inverted = inverted
		}

		init(statusPayload payload: [UInt8]) {
			diverted = payload.first == 1
			inverted = payload.count > 1 && payload[1] & 0x01 != 0
		}

		var params: [UInt8] { [diverted ? 1 : 0, inverted ? 1 : 0] }
	}

	/// Signed thumb-wheel rotation from a diverted notification. Positive is
	/// toward the front of the mouse, which scrolls content right.
	static func thumbWheelDelta(fromPayload payload: [UInt8]) -> Int {
		int16(payload, at: 0)
	}
}

// MARK: - ADJUSTABLE_DPI (0x2201)

nonisolated extension HIDPP {
	/// getSensorDpiList: a zero-terminated list of DPI values, where an entry
	/// with the top three bits set (0xE000) is a step between its neighbors,
	/// e.g. `00 C8 E0 32 1F 40` = 200…8000 in steps of 50.
	static func dpiRange(fromListPayload payload: [UInt8]) -> ClosedRange<Int>? {
		// Byte 0 echoes the sensor index.
		var values: [Int] = []
		var offset = 1
		while offset + 1 < payload.count {
			let value = uint16(payload, at: offset)
			if value == 0 { break }
			if value & 0xE000 == 0xE000 {
				offset += 2
				continue
			}
			values.append(Int(value))
			offset += 2
		}
		guard let low = values.min(), let high = values.max(), low < high else { return nil }
		return low...high
	}

	static func dpiStep(fromListPayload payload: [UInt8]) -> Int? {
		var offset = 1
		while offset + 1 < payload.count {
			let value = uint16(payload, at: offset)
			if value == 0 { return nil }
			if value & 0xE000 == 0xE000 { return Int(value & 0x1FFF) }
			offset += 2
		}
		return nil
	}
}

// MARK: - SMART_SHIFT (0x2110)

nonisolated extension HIDPP {
	/// Ratchet-control modes: 1 = free spin, 2 = ratchet.
	static let smartShiftFreeSpin: UInt8 = 1
	static let smartShiftRatchet: UInt8 = 2

	/// What the mode-shift button does natively: flip between ratchet and
	/// free spin. An unknown mode counts as ratchet.
	static func toggledRatchetMode(_ mode: UInt8) -> UInt8 {
		mode == smartShiftFreeSpin ? smartShiftRatchet : smartShiftFreeSpin
	}
}
