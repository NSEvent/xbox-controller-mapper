import Foundation
import IOKit.hid

/// Identity of the PCsensor 3-Key Mini Keypad (MK321U, USB-C wired; sold on
/// Amazon as "PCsensor 3-Key Mini Keypad … Hot Key Customized Program").
///
/// It is a programmable USB keyboard, not a gamepad: one USB device exposes a
/// boot keyboard (with consumer and mouse collections), an NKRO keyboard
/// bitmap and a vendor configuration channel. Every key sends whatever its
/// firmware is programmed to send, so ControllerKeys tells the keys apart by
/// their output (see `MiniKeypadReportDecoder.factoryKeySignatures`).
nonisolated enum MiniKeypadIdentity {
	static let vendorID = 0x3553
	static let productID = 0xC011

	static let displayName = "PCsensor 3-Key Keypad"

	static func matches(vendorID: Int?, productID: Int?) -> Bool {
		vendorID == Self.vendorID && productID == Self.productID
	}

	static func matches(device: IOHIDDevice) -> Bool {
		matches(
			vendorID: IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int,
			productID: IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int
		)
	}
}

/// Decodes the keypad's keyboard, consumer and mouse reports into presses of
/// its three physical keys.
///
/// Report formats, from the device's report descriptors (MK321U, 2026-12-11):
///
/// - Boot keyboard interface (report IDs; macOS keeps the ID byte):
///   - `01 mods 00 k1 k2 k3 k4 k5 k6` — keyboard: modifier bits E0–E7 plus
///     six keycodes.
///   - `03 sys consumerLo consumerHi` — System Control power/sleep bits and
///     one 16-bit Consumer usage.
///   - `02 buttons x y wheel` — mouse, five buttons.
/// - NKRO keyboard interface (no report ID): a 27-byte bitmap in which bit
///   `n` is Keyboard usage `0x04 + n`.
///
/// Holds send one press and one release (no hardware repeat), and a
/// three-key chord fills three keycode slots of one report.
///
/// Each interface reports its own complete snapshot, so the decoder keeps the
/// latest snapshot per channel and resolves the union. A physical key is down
/// while every token of its signature is present, so combinations
/// (Ctrl+C on one key, Ctrl+V on another) and chords of several keys work.
nonisolated struct MiniKeypadReportDecoder: Sendable {
	struct Event: Equatable, Sendable {
		let button: ControllerButton
		let pressed: Bool
	}

	enum Token: Hashable, Sendable {
		/// Keyboard/Keypad page usage, including modifiers (0xE0–0xE7).
		case key(UInt16)
		/// Consumer page usage (media keys).
		case consumer(UInt16)
		/// Generic Desktop System Control usage (0x81 power down, 0x82 sleep).
		case system(UInt16)
		/// Mouse button number, 1-based.
		case mouse(UInt8)
	}

	enum Channel: Hashable, Sendable {
		case bootKeyboard, consumer, mouse, nkroKeyboard
	}

	/// The keys left to right, as the keypad sits with its cable at the back.
	static let buttons: [ControllerButton] = [.miniKeypadLeft, .miniKeypadMiddle, .miniKeypadRight]

	/// What each key sends as shipped: A, B and C, left to right. Captured
	/// from labelled presses on Kevin's MK321U, 2026-12-11 (see
	/// `Docs/pcsensor-mk321u-keypad.md`); every report arrived on the boot
	/// keyboard interface, report 1.
	static let factoryKeySignatures: [ControllerButton: Set<Token>] = [
		.miniKeypadLeft: [.key(0x04)],
		.miniKeypadMiddle: [.key(0x05)],
		.miniKeypadRight: [.key(0x06)],
	]

	static let nkroReportLength = 27
	private static let errorRollOver: UInt8 = 0x01

	let keySignatures: [ControllerButton: Set<Token>]
	private var tokensByChannel: [Channel: Set<Token>] = [:]
	private(set) var pressedButtons: Set<ControllerButton> = []

	init(keySignatures: [ControllerButton: Set<Token>] = Self.factoryKeySignatures) {
		self.keySignatures = keySignatures.filter { !$0.value.isEmpty }
	}

	/// Splits one raw input report into the channel it updates and that
	/// channel's complete new snapshot. Nil for vendor, malformed and
	/// rollover-error reports, which must not release a held key.
	static func snapshot(report: [UInt8], reportID: UInt32) -> (channel: Channel, tokens: Set<Token>)? {
		if reportID == 0 {
			guard report.count == nkroReportLength else { return nil }
			var tokens = Set<Token>()
			for (index, byte) in report.enumerated() where byte != 0 {
				for bit in 0..<8 where byte & (1 << bit) != 0 {
					tokens.insert(.key(UInt16(0x04 + index * 8 + bit)))
				}
			}
			return (.nkroKeyboard, tokens)
		}

		// IOKit hands report-ID interfaces the ID as the first byte.
		guard report.first.map(UInt32.init) == reportID else { return nil }
		let payload = Array(report.dropFirst())
		switch reportID {
		case 1:
			guard payload.count >= 8 else { return nil }
			let keycodes = payload[2..<8]
			guard !keycodes.contains(errorRollOver) else { return nil }
			var tokens = Set<Token>()
			for bit in 0..<8 where payload[0] & (1 << bit) != 0 {
				tokens.insert(.key(0xE0 + UInt16(bit)))
			}
			for keycode in keycodes where keycode > 0x03 {
				tokens.insert(.key(UInt16(keycode)))
			}
			return (.bootKeyboard, tokens)
		case 2:
			guard let buttons = payload.first else { return nil }
			var tokens = Set<Token>()
			for bit in 0..<5 where buttons & (1 << bit) != 0 {
				tokens.insert(.mouse(UInt8(bit + 1)))
			}
			return (.mouse, tokens)
		case 3:
			guard payload.count >= 3 else { return nil }
			var tokens = Set<Token>()
			if payload[0] & 0x01 != 0 { tokens.insert(.system(0x81)) }
			if payload[0] & 0x02 != 0 { tokens.insert(.system(0x82)) }
			let usage = UInt16(payload[1]) | UInt16(payload[2]) << 8
			if usage != 0 { tokens.insert(.consumer(usage)) }
			return (.consumer, tokens)
		default:
			return nil
		}
	}

	mutating func process(report: [UInt8], reportID: UInt32) -> [Event] {
		guard let (channel, tokens) = Self.snapshot(report: report, reportID: reportID) else { return [] }
		tokensByChannel[channel] = tokens
		return transition(to: resolvedButtons())
	}

	/// Releases every held key (disconnect / stop).
	mutating func reset() -> [Event] {
		tokensByChannel.removeAll()
		return transition(to: [])
	}

	private func resolvedButtons() -> Set<ControllerButton> {
		let active = tokensByChannel.values.reduce(into: Set<Token>()) { $0.formUnion($1) }
		guard !active.isEmpty else { return [] }
		return Set(keySignatures.compactMap { button, signature in
			signature.isSubset(of: active) ? button : nil
		})
	}

	private mutating func transition(to next: Set<ControllerButton>) -> [Event] {
		let released = pressedButtons.subtracting(next)
		let pressed = next.subtracting(pressedButtons)
		pressedButtons = next
		return Self.buttons.filter(released.contains).map { Event(button: $0, pressed: false) }
			+ Self.buttons.filter(pressed.contains).map { Event(button: $0, pressed: true) }
	}
}
