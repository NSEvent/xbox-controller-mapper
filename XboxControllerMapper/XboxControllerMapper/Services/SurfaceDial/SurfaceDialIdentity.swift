import Foundation
import IOKit.hid

/// Identity of the Microsoft Surface Dial over Bluetooth LE.
///
/// It enumerates as a Generic Desktop "System Multi-Axis Controller" (0x0E)
/// with a Digitizer puck collection, a Simple Haptic Controller and a System
/// Control collection. macOS gives it no native behavior, so ControllerKeys
/// opens it exclusively while mapping is enabled; that also keeps the System
/// Wake usage it sends on every press away from the OS.
nonisolated enum SurfaceDialIdentity {
	static let vendorID = 0x045E
	static let productID = 0x091B

	static let displayName = "Surface Dial"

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

/// The Dial's input report 1 (with report ID), captured from the device:
///
///     01 03 ff ff 0a 0b 0c 0d 3a
///     │  │  └─┬─┘ └──────────── X / Y / width (unused constants)
///     │  │    └ Dial (GD 0x37): signed 16-bit LE, ±1 per 10° detent
///     │  └ bit 0 = press (Button 1), bit 1 = hand on the dial (in range)
///     └ report ID
///
/// The press bit repeats every ~45 ms while held, so only edges are emitted.
/// Report 50 (System Control) is ignored.
nonisolated struct SurfaceDialReportDecoder {
	enum Event: Equatable {
		case press(Bool)
		/// Detents turned since the last report; positive is clockwise.
		case rotate(Int)
	}

	static let inputReportID: UInt8 = 1

	private(set) var isPressed = false

	mutating func process(report: [UInt8]) -> [Event] {
		guard report.count >= 4, report[0] == Self.inputReportID else { return [] }
		var events: [Event] = []
		let pressed = report[1] & 0x01 != 0
		if pressed != isPressed {
			isPressed = pressed
			events.append(.press(pressed))
		}
		let detents = Int(Int16(bitPattern: UInt16(report[2]) | UInt16(report[3]) << 8))
		if detents != 0 { events.append(.rotate(detents)) }
		return events
	}

	/// Releases a held press (disconnect / stop).
	mutating func reset() -> [Event] {
		guard isPressed else { return [] }
		isPressed = false
		return [.press(false)]
	}
}

/// What a rotation direction currently resolves to (active layers included).
nonisolated enum SurfaceDialRotationBinding: Equatable {
	/// Nothing mapped: scroll, clockwise moving the page down.
	case unmapped
	/// A plain Scroll Up / Scroll Down mapping (e.g. the Scroll presets):
	/// scrolled smoothly by `SurfaceDialScrollModel` instead of fixed taps.
	case scroll(pageDown: Bool)
	/// Anything else: tap the rotation button once per detent.
	case action

	init(_ mapping: KeyMapping?) {
		guard let mapping, mapping.hasConfiguredBehavior else {
			self = .unmapped
			return
		}
		let plain = mapping.modifiers == ModifierFlags()
			&& mapping.macroId == nil && mapping.scriptId == nil
			&& mapping.systemCommand == nil && mapping.midiControlChange == nil
			&& !mapping.isHoldModifier
			&& mapping.longHoldMapping?.isEmpty != false
			&& mapping.doubleTapMapping?.isEmpty != false
			&& mapping.releaseMapping?.isEmpty != false
		switch mapping.keyCode {
		case KeyCodeMapping.scrollDown? where plain: self = .scroll(pageDown: true)
		case KeyCodeMapping.scrollUp? where plain: self = .scroll(pageDown: false)
		default: self = .action
		}
	}
}

/// Turns detents into taps of the rotation buttons, like the MX Master wheel,
/// or into scroll detents when the direction is unmapped or plain scroll.
nonisolated enum SurfaceDialRotationRouter {
	enum Output: Equatable {
		case tap(ControllerButton)
		/// Scroll detents; positive moves the page down.
		case scroll(detents: Int)
	}

	static func button(forDetents detents: Int) -> ControllerButton {
		detents > 0 ? .surfaceDialRotateClockwise : .surfaceDialRotateCounterclockwise
	}

	static func route(detents: Int, binding: SurfaceDialRotationBinding) -> [Output] {
		guard detents != 0 else { return [] }
		switch binding {
		case .unmapped:
			return [.scroll(detents: detents)]
		case .scroll(let pageDown):
			return [.scroll(detents: pageDown ? abs(detents) : -abs(detents))]
		case .action:
			return Array(repeating: .tap(button(forDetents: detents)), count: abs(detents))
		}
	}
}

/// Output report 1 drives the Simple Haptic Controller (page 0x0E):
/// [report ID, repeat count, manual trigger waveform, retrigger period LE16].
/// Waveform ordinal 3 is the device's "click" (feature report 2 lists 3, 4, 5
/// = click, buzz, rumble).
nonisolated enum SurfaceDialHaptics {
	static let clickWaveform: UInt8 = 3

	static func clickReport() -> [UInt8] {
		[0x01, 0x00, clickWaveform, 0x00, 0x00]
	}
}
