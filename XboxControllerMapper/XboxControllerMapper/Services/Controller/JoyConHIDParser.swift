import Foundation

/// One physical Joy-Con half.
enum JoyConSide: String, Equatable, Sendable {
	case left
	case right

	static let leftProductID = 0x2006
	static let rightProductID = 0x2007

	init?(productID: Int) {
		switch productID {
		case Self.leftProductID: self = .left
		case Self.rightProductID: self = .right
		default: return nil
		}
	}
}

/// Which Joy-Cons make up the active controller: one on its own (held
/// vertically, like a remote) or both together, which macOS combines into a
/// single "Joy-Con (L/R)" pad.
enum JoyConLayout: String, Equatable, Sendable {
	case left
	case right
	case pair

	var sides: [JoyConSide] {
		switch self {
		case .left: return [.left]
		case .right: return [.right]
		case .pair: return [.left, .right]
		}
	}

	func includes(_ side: JoyConSide) -> Bool { sides.contains(side) }

	var displayName: String {
		switch self {
		case .left: return "Joy-Con (L)"
		case .right: return "Joy-Con (R)"
		case .pair: return "Joy-Con (L/R)"
		}
	}
}

/// Every physical control on one Joy-Con, named by its printed label.
enum JoyConPhysicalButton: String, CaseIterable, Sendable {
	// Joy-Con (L) face
	case up, down, left, right
	case minus, capture
	case l, zl
	// Joy-Con (R) face
	case a, b, x, y
	case plus, home
	case r, zr
	// Both: rail buttons and stick click
	case sl, sr
	case stick

	static func buttons(for side: JoyConSide) -> [JoyConPhysicalButton] {
		switch side {
		case .left: return [.up, .down, .left, .right, .minus, .capture, .l, .zl, .sl, .sr, .stick]
		case .right: return [.a, .b, .x, .y, .plus, .home, .r, .zr, .sl, .sr, .stick]
		}
	}
}

/// Coarse battery reading from the 0x30 report (Joy-Cons report 5 steps).
struct JoyConBattery: Equatable, Sendable {
	/// 0...1 in quarter steps (empty, critical, low, medium, full).
	let level: Float
	let isCharging: Bool
}

/// One decoded Joy-Con input report, in the controller's own vertical frame.
struct JoyConHIDState: Equatable, Sendable {
	var pressed: Set<JoyConPhysicalButton> = []
	/// Raw 12-bit stick sample (0...4095, +y = up) from the full 0x30 report.
	/// Nil for the simple 0x3F report, which only carries an 8-way hat.
	var rawStick: (x: Int, y: Int)?
	/// Digital stick direction from the simple 0x3F report's hat, converted
	/// to the vertical frame (+y = up).
	var hatStick: (x: Float, y: Float)?
	/// Nil for the simple 0x3F report, which carries no battery.
	var battery: JoyConBattery?

	static func == (lhs: JoyConHIDState, rhs: JoyConHIDState) -> Bool {
		lhs.pressed == rhs.pressed
			&& lhs.rawStick?.x == rhs.rawStick?.x && lhs.rawStick?.y == rhs.rawStick?.y
			&& lhs.hatStick?.x == rhs.hatStick?.x && lhs.hatStick?.y == rhs.hatStick?.y
			&& lhs.battery == rhs.battery
	}
}

/// Decodes single Joy-Con Bluetooth input reports as delivered by
/// IOHIDDeviceRegisterInputReportCallback (byte 0 is the report ID).
///
/// Standard full report 0x30 (macOS's Joy-Con driver enables it on connect):
///   2: battery level in the high nibble (8 full, 6 medium, 4 low, 2 critical,
///      0 empty), bit 0x10 = charging
///   3: right  — Y 0x01, X 0x02, B 0x04, A 0x08, SR 0x10, SL 0x20, R 0x40, ZR 0x80
///   4: shared — Minus 0x01, Plus 0x02, RStick 0x04, LStick 0x08, Home 0x10, Capture 0x20
///   5: left   — Down 0x01, Up 0x02, Right 0x04, Left 0x08, SR 0x10, SL 0x20, L 0x40, ZL 0x80
///   6-8: left stick, 9-11: right stick (12-bit packed X, Y; up is the high value)
/// Each Joy-Con only fills its own half; SL/SR come from its own byte.
///
/// Simple report 0x3F (power-on default before a driver switches modes) is
/// laid out for a sideways Joy-Con:
///   1: Joy-Con (L) Left 0x01, Down 0x02, Up 0x04, Right 0x08, SL 0x10, SR 0x20
///      Joy-Con (R) A 0x01, X 0x02, B 0x04, Y 0x08, SL 0x10, SR 0x20
///   2: Minus 0x01, Plus 0x02, LStick 0x04, RStick 0x08, Home 0x10, Capture 0x20,
///      L/R 0x40, ZL/ZR 0x80
///   3: stick hat 0...7 clockwise from sideways-up, 8 = centered
/// (dekuNukem Nintendo_Switch_Reverse_Engineering bluetooth_hid_notes.md,
/// SDL src/joystick/hidapi/SDL_hidapi_switch.c.)
struct JoyConHIDParser: Sendable {
	let side: JoyConSide

	func parse(reportID: UInt32, report: UnsafePointer<UInt8>, length: Int) -> JoyConHIDState? {
		switch reportID {
		case 0x30 where length >= 12:
			return parseFull(report)
		case 0x3F where length >= 4:
			return parseSimple(report)
		default:
			return nil
		}
	}

	private func parseFull(_ report: UnsafePointer<UInt8>) -> JoyConHIDState {
		var state = JoyConHIDState()
		let shared = report[4]
		switch side {
		case .left:
			insert(&state, report[5], [
				(0x01, .down), (0x02, .up), (0x04, .right), (0x08, .left),
				(0x10, .sr), (0x20, .sl), (0x40, .l), (0x80, .zl),
			])
			insert(&state, shared, [(0x01, .minus), (0x08, .stick), (0x20, .capture)])
			state.rawStick = Self.unpackStick(report, offset: 6)
		case .right:
			insert(&state, report[3], [
				(0x01, .y), (0x02, .x), (0x04, .b), (0x08, .a),
				(0x10, .sr), (0x20, .sl), (0x40, .r), (0x80, .zr),
			])
			insert(&state, shared, [(0x02, .plus), (0x04, .stick), (0x10, .home)])
			state.rawStick = Self.unpackStick(report, offset: 9)
		}
		state.battery = Self.battery(report[2])
		return state
	}

	private func parseSimple(_ report: UnsafePointer<UInt8>) -> JoyConHIDState {
		var state = JoyConHIDState()
		let face = report[1]
		let other = report[2]
		switch side {
		case .left:
			insert(&state, face, [(0x01, .left), (0x02, .down), (0x04, .up), (0x08, .right), (0x10, .sl), (0x20, .sr)])
			insert(&state, other, [(0x01, .minus), (0x04, .stick), (0x20, .capture), (0x40, .l), (0x80, .zl)])
		case .right:
			insert(&state, face, [(0x01, .a), (0x02, .x), (0x04, .b), (0x08, .y), (0x10, .sl), (0x20, .sr)])
			insert(&state, other, [(0x02, .plus), (0x08, .stick), (0x10, .home), (0x40, .r), (0x80, .zr)])
		}
		let sideways = Self.hatVector(report[3])
		state.hatStick = JoyConMapping.verticalStick(fromSideways: sideways, side: side)
		return state
	}

	private func insert(_ state: inout JoyConHIDState, _ byte: UInt8, _ table: [(UInt8, JoyConPhysicalButton)]) {
		for (mask, button) in table where byte & mask != 0 {
			state.pressed.insert(button)
		}
	}

	static func unpackStick(_ report: UnsafePointer<UInt8>, offset: Int) -> (x: Int, y: Int) {
		let b0 = Int(report[offset]), b1 = Int(report[offset + 1]), b2 = Int(report[offset + 2])
		return (b0 | ((b1 & 0x0F) << 8), (b1 >> 4) | (b2 << 4))
	}

	static func battery(_ byte: UInt8) -> JoyConBattery {
		let nibble = byte >> 4
		let step = Float(min(nibble & 0x0E, 8))  // 0, 2, 4, 6, 8
		return JoyConBattery(level: step / 8, isCharging: nibble & 0x01 != 0)
	}

	/// Hat 0 = up, clockwise in 45° steps; anything ≥ 8 is centered.
	static func hatVector(_ hat: UInt8) -> (x: Float, y: Float) {
		let d: Float = 0.7071
		switch hat {
		case 0: return (0, 1)
		case 1: return (d, d)
		case 2: return (1, 0)
		case 3: return (d, -d)
		case 4: return (0, -1)
		case 5: return (-d, -d)
		case 6: return (-1, 0)
		case 7: return (-d, d)
		default: return (0, 0)
		}
	}
}

/// Self-calibrating normalizer for one Joy-Con's raw 12-bit stick. Reading
/// the factory calibration needs SPI subcommands, which would fight macOS's
/// own Joy-Con driver for the device, so instead: the resting sample at
/// connect is the center (sticks rest within a few percent of it), and each
/// direction's reach starts at a conservative throw and widens to whatever
/// the stick actually reaches.
struct JoyConStickCalibration: Sendable {
	static let nominalCenter = 2048
	/// Starting throw from center. Real sticks reach ~1300-1600; starting low
	/// (SDL's uncalibrated fallback is ~1000) guarantees full deflection on a
	/// stiff stick, and the reach widens as soon as a larger value arrives.
	static let defaultReach = 1000
	/// Ignore a first sample this far from nominal — the stick was being held.
	static let maxCenterOffset = 450

	private var center: (x: Int, y: Int)?
	private var reach = (posX: defaultReach, negX: defaultReach, posY: defaultReach, negY: defaultReach)

	/// Returns the stick in -1...1, +x = right, +y = up.
	mutating func normalize(x: Int, y: Int) -> (x: Float, y: Float) {
		if center == nil {
			let nearNominal = abs(x - Self.nominalCenter) <= Self.maxCenterOffset
				&& abs(y - Self.nominalCenter) <= Self.maxCenterOffset
			center = nearNominal ? (x, y) : (Self.nominalCenter, Self.nominalCenter)
		}
		let c = center!
		let dx = x - c.x, dy = y - c.y
		if dx > reach.posX { reach.posX = dx }
		if -dx > reach.negX { reach.negX = -dx }
		if dy > reach.posY { reach.posY = dy }
		if -dy > reach.negY { reach.negY = -dy }
		let nx = Float(dx) / Float(dx >= 0 ? reach.posX : reach.negX)
		let ny = Float(dy) / Float(dy >= 0 ? reach.posY : reach.negY)
		return (max(-1, min(1, nx)), max(-1, min(1, ny)))
	}
}

/// Joy-Cons are held vertically and keep the Pro Controller's identities, so
/// one profile drives a Pro Controller, a Joy-Con pair, or either Joy-Con on
/// its own. Each half owns its side of the pad: the (L) has the d-pad, −,
/// Capture, L/ZL, left stick; the (R) has A/B/X/Y (by label, as macOS maps
/// the Pro Controller), +, Home, R/ZR, right stick. SL/SR are the only extra
/// controls, and each Joy-Con's pair gets its own identity.
enum JoyConMapping {
	static func controllerButton(for button: JoyConPhysicalButton, side: JoyConSide) -> ControllerButton? {
		switch (side, button) {
		case (.left, .up): return .dpadUp
		case (.left, .down): return .dpadDown
		case (.left, .left): return .dpadLeft
		case (.left, .right): return .dpadRight
		case (.left, .minus): return .view
		case (.left, .capture): return .share
		case (.left, .l): return .leftBumper
		case (.left, .zl): return .leftTrigger
		case (.left, .sl): return .joyConLeftSL
		case (.left, .sr): return .joyConLeftSR
		case (.left, .stick): return .leftThumbstick
		case (.right, .a): return .a
		case (.right, .b): return .b
		case (.right, .x): return .x
		case (.right, .y): return .y
		case (.right, .plus): return .menu
		case (.right, .home): return .xbox
		case (.right, .r): return .rightBumper
		case (.right, .zr): return .rightTrigger
		case (.right, .sl): return .joyConRightSL
		case (.right, .sr): return .joyConRightSR
		case (.right, .stick): return .rightThumbstick
		default: return nil
		}
	}

	/// Logical buttons one Joy-Con produces.
	static func controllerButtons(for side: JoyConSide) -> [ControllerButton] {
		JoyConPhysicalButton.buttons(for: side).compactMap { controllerButton(for: $0, side: side) }
	}

	/// Mappable controls for a layout, including the virtual stick directions.
	static func supportedButtons(for layout: JoyConLayout) -> Set<ControllerButton> {
		var buttons = Set<ControllerButton>()
		for side in layout.sides {
			buttons.formUnion(controllerButtons(for: side))
			let stickSide: JoystickSide = side == .left ? .left : .right
			buttons.formUnion(ControllerButton.allCases.filter { $0.joystickSide == stickSide })
		}
		return buttons
	}

	/// The simple report's hat is in the sideways frame (rail up). Undo that
	/// rotation: the (L) turns counter-clockwise to go sideways, the (R)
	/// clockwise.
	static func verticalStick(fromSideways s: (x: Float, y: Float), side: JoyConSide) -> (x: Float, y: Float) {
		switch side {
		case .left: return (s.y, -s.x)
		case .right: return (-s.y, s.x)
		}
	}
}

/// Per-device diffing for raw Joy-Con reports: turns each decoded report into
/// logical button edges, a stick sample and battery changes. Keyed per
/// physical Joy-Con so the two halves never share state.
final class JoyConHIDInputTracker: @unchecked Sendable {
	struct Update: Equatable {
		var side: JoyConSide
		var buttonChanges: [ButtonChange] = []
		/// Stick on this Joy-Con, only when it moved since the last report.
		var stick: StickSample?
		/// Only when the reading changed.
		var battery: JoyConBattery?
		/// True when this report carries a press or a deflected stick — the
		/// signal that may hand the active-controller slot to this Joy-Con.
		var meaningful = false

		var isEmpty: Bool { buttonChanges.isEmpty && stick == nil && battery == nil }
	}

	struct ButtonChange: Equatable {
		let button: ControllerButton
		let pressed: Bool
	}

	struct StickSample: Equatable {
		let x: Float
		let y: Float
	}

	private struct DeviceState {
		var pressed: Set<ControllerButton> = []
		var calibration = JoyConStickCalibration()
		var stick = StickSample(x: 0, y: 0)
		var battery: JoyConBattery?
	}

	/// Smallest stick change worth forwarding (12-bit noise is ~1/1000).
	static let stickEpsilon: Float = 0.004
	static let meaningfulStickMagnitude: Float = 0.18

	private let lock = NSLock()
	private var devices: [String: DeviceState] = [:]
	private var seenReportIDs: Set<String> = []

	/// True the first time a device sends a given report ID (diagnostics:
	/// tells whether the OS left the Joy-Con in full 0x30 or simple 0x3F mode).
	func isFirstReport(key: String, reportID: UInt32) -> Bool {
		lock.lock()
		defer { lock.unlock() }
		return seenReportIDs.insert("\(key)#\(reportID)").inserted
	}

	func process(key: String, side: JoyConSide, state: JoyConHIDState) -> Update {
		lock.lock()
		defer { lock.unlock() }
		var device = devices[key] ?? DeviceState()
		var update = Update(side: side)

		let pressed = Set(state.pressed.compactMap { JoyConMapping.controllerButton(for: $0, side: side) })
		for button in pressed.subtracting(device.pressed).sorted(by: { $0.rawValue < $1.rawValue }) {
			update.buttonChanges.append(ButtonChange(button: button, pressed: true))
		}
		for button in device.pressed.subtracting(pressed).sorted(by: { $0.rawValue < $1.rawValue }) {
			update.buttonChanges.append(ButtonChange(button: button, pressed: false))
		}
		device.pressed = pressed

		var sample: StickSample?
		if let raw = state.rawStick {
			let normalized = device.calibration.normalize(x: raw.x, y: raw.y)
			sample = StickSample(x: normalized.x, y: normalized.y)
		} else if let hat = state.hatStick {
			sample = StickSample(x: hat.x, y: hat.y)
		}
		if let sample {
			let moved = abs(sample.x - device.stick.x) >= Self.stickEpsilon
				|| abs(sample.y - device.stick.y) >= Self.stickEpsilon
				|| (sample.x == 0 && sample.y == 0 && (device.stick.x != 0 || device.stick.y != 0))
			if moved {
				update.stick = sample
				device.stick = sample
			}
		}

		if let battery = state.battery, battery != device.battery {
			update.battery = battery
			device.battery = battery
		}

		update.meaningful = update.buttonChanges.contains { $0.pressed }
			|| hypotf(device.stick.x, device.stick.y) >= Self.meaningfulStickMagnitude
		devices[key] = device
		return update
	}

	/// Forget a device; returns the buttons it still held so the caller can
	/// release them (a disconnect mid-press must not leave one stuck down).
	func remove(key: String) -> [ControllerButton] {
		lock.lock()
		defer { lock.unlock() }
		let held = devices.removeValue(forKey: key)?.pressed ?? []
		seenReportIDs = seenReportIDs.filter { !$0.hasPrefix(key + "#") }
		return held.sorted { $0.rawValue < $1.rawValue }
	}

	func removeAll() -> [ControllerButton] {
		lock.lock()
		defer { lock.unlock() }
		let held = devices.values.reduce(into: Set<ControllerButton>()) { $0.formUnion($1.pressed) }
		devices.removeAll()
		seenReportIDs.removeAll()
		return held.sorted { $0.rawValue < $1.rawValue }
	}
}
