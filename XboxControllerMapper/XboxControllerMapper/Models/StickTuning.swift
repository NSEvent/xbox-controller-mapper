import Foundation

/// Shared analog-stick response curves. Factored out so per-stick `StickTuning`
/// and the global focus-mode multiplier compute identical curves from a 0-1 knob.
enum JoystickCurves {
    /// Converts 0-1 sensitivity to a mouse pixel-scale multiplier (cubic curve, 2-120).
    static func mouseMultiplier(sensitivity: Double) -> Double {
        2.0 + pow(sensitivity, 3.0) * 118.0
    }

    /// Converts 0-1 sensitivity to a scroll multiplier (1-30).
    static func scrollMultiplier(sensitivity: Double) -> Double {
        1.0 + pow(sensitivity, 1.5) * 29.0
    }

    /// Converts 0-1 acceleration to a mouse exponent (1.0 linear … 3.0 max).
    static func mouseAccelerationExponent(_ acceleration: Double) -> Double {
        1.0 + acceleration * 2.0
    }

    /// Converts 0-1 acceleration to a scroll exponent (1.0 linear … 2.5 max).
    static func scrollAccelerationExponent(_ acceleration: Double) -> Double {
        1.0 + acceleration * 1.5
    }
}

/// Mouse direction is independent of scrolling, gyro, and custom directions.
enum MouseStickOrientation: String, Codable, CaseIterable, Sendable {
	case standard, swapXY, topFacingLeft, topFacingRight

	var displayName: String {
		switch self {
		case .standard: return String(localized: "Standard")
		case .swapXY: return String(localized: "Swap X and Y")
		case .topFacingLeft: return String(localized: "Top edge facing left")
		case .topFacingRight: return String(localized: "Top edge facing right")
		}
	}

	/// Stick coordinates have positive Y up. A quarter turn needs a sign
	/// change as well as an axis swap, before conversion to screen coordinates.
	nonisolated func orient(_ point: CGPoint) -> CGPoint {
		switch self {
		case .standard: return point
		case .swapXY: return CGPoint(x: point.y, y: point.x)
		case .topFacingLeft: return CGPoint(x: -point.y, y: point.x)
		case .topFacingRight: return CGPoint(x: point.y, y: -point.x)
		}
	}
}

/// Tuning for a single analog stick. Each physical stick (left/right) owns an
/// independent copy, so the two sticks can have different sensitivity,
/// acceleration, and deadzone even when both drive the mouse.
///
/// Replaces the old function-keyed fields on `JoystickSettings`
/// (`mouseSensitivity`/`scrollSensitivity`/…), which were shared across both
/// sticks — two mouse-mode sticks could not have different speeds. The legacy
/// fields are migrated into `JoystickSettings.leftStick` / `.rightStick` on
/// decode (see `JoystickSettings.init(from:)`), fanning the same old values into
/// both sticks so existing behavior is preserved exactly while becoming
/// independently editable.
struct StickTuning: Codable, Equatable {
	/// Physical travel at which this stick reaches full output. Independent of speed.
	var outerRange: Double = 1
    /// What this stick does (mouse / scroll / custom / dpad / wasd / arrows / none).
    var mode: StickMode

    // MARK: Mouse-mode knobs
    var mouseSensitivity: Double
    var mouseAcceleration: Double
    var mouseDeadzone: Double
    var invertMouseY: Bool
	var mouseOrientation: MouseStickOrientation

    // MARK: Scroll-mode knobs
    var scrollSensitivity: Double
    var scrollAcceleration: Double
    var scrollDeadzone: Double
    var invertScrollX: Bool
    var invertScrollY: Bool

    // MARK: Custom-direction knobs
	var customDirectionLayout: StickDirectionLayout
    var customHorizontalSliceSize: Double
    var customVerticalSliceSize: Double
    var customDeadzone: Double
	var cardinalDeadzones: [String: Double]?

	func customDeadzone(for direction: JoystickDirection) -> Double {
		guard customDirectionLayout == .fourWay else { return customDeadzone }
		return cardinalDeadzones?[direction.rawValue] ?? customDeadzone
	}

    init(
        mode: StickMode,
        mouseSensitivity: Double = 0.5,
        mouseAcceleration: Double = 0.5,
        mouseDeadzone: Double = 0.15,
        invertMouseY: Bool = false,
		mouseOrientation: MouseStickOrientation = .standard,
        scrollSensitivity: Double = 0.5,
        scrollAcceleration: Double = 0.5,
        scrollDeadzone: Double = 0.15,
		invertScrollX: Bool = false,
        invertScrollY: Bool = false,
		customDirectionLayout: StickDirectionLayout = .fourWay,
        customHorizontalSliceSize: Double = JoystickSettings.defaultCustomSliceSize,
        customVerticalSliceSize: Double = JoystickSettings.defaultCustomSliceSize,
        customDeadzone: Double = JoystickSettings.defaultCustomDeadzone
    ) {
        self.mode = mode
        self.mouseSensitivity = mouseSensitivity
        self.mouseAcceleration = mouseAcceleration
        self.mouseDeadzone = mouseDeadzone
        self.invertMouseY = invertMouseY
		self.mouseOrientation = mouseOrientation
        self.scrollSensitivity = scrollSensitivity
        self.scrollAcceleration = scrollAcceleration
        self.scrollDeadzone = scrollDeadzone
		self.invertScrollX = invertScrollX
        self.invertScrollY = invertScrollY
		self.customDirectionLayout = customDirectionLayout
        self.customHorizontalSliceSize = customHorizontalSliceSize
        self.customVerticalSliceSize = customVerticalSliceSize
        self.customDeadzone = customDeadzone
    }

    /// Conventional defaults: left stick drives the mouse, right stick scrolls.
    static let leftDefault = StickTuning(mode: .mouse)
    static let rightDefault = StickTuning(mode: .scroll)

    // MARK: - Derived response values

    var mouseMultiplier: Double { JoystickCurves.mouseMultiplier(sensitivity: mouseSensitivity) }
    var mouseAccelerationExponent: Double { JoystickCurves.mouseAccelerationExponent(mouseAcceleration) }
    var scrollMultiplier: Double { JoystickCurves.scrollMultiplier(sensitivity: scrollSensitivity) }
    var scrollAccelerationExponent: Double { JoystickCurves.scrollAccelerationExponent(scrollAcceleration) }

    func isValid() -> Bool {
        let unit = 0.0...1.0
		return (0.5...1).contains(outerRange) && unit.contains(mouseSensitivity) &&
            unit.contains(mouseAcceleration) &&
            (0.0...0.99).contains(mouseDeadzone) &&
            unit.contains(scrollSensitivity) &&
            unit.contains(scrollAcceleration) &&
            (0.0...0.99).contains(scrollDeadzone) &&
            unit.contains(customHorizontalSliceSize) &&
            unit.contains(customVerticalSliceSize) &&
			unit.contains(customDeadzone) &&
			(cardinalDeadzones?.allSatisfy { key, value in
				StickDirectionLayout.fourWay.directions.contains { $0.rawValue == key } && unit.contains(value)
			} ?? true)
    }

    // MARK: - Codable (lenient: unknown mode → keep, clamp ranges, default missing)

    enum CodingKeys: String, CodingKey {
		case outerRange
        case mode
		case mouseSensitivity, mouseAcceleration, mouseDeadzone, invertMouseY, mouseOrientation
		case scrollSensitivity, scrollAcceleration, scrollDeadzone, invertScrollX, invertScrollY
		case customDirectionLayout, customHorizontalSliceSize, customVerticalSliceSize, customDeadzone, cardinalDeadzones
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let unit = 0.0...1.0
		outerRange = try container.decode(.outerRange, default: 1, clampedTo: 0.5...1)
        mode = try container.decodeLenient(.mode, default: .mouse)
        mouseSensitivity = try container.decode(.mouseSensitivity, default: 0.5, clampedTo: unit)
        mouseAcceleration = try container.decode(.mouseAcceleration, default: 0.5, clampedTo: unit)
        mouseDeadzone = try container.decode(.mouseDeadzone, default: 0.15, clampedTo: 0.0...0.99)
        invertMouseY = try container.decode(.invertMouseY, default: false)
		mouseOrientation = try container.decodeLenient(.mouseOrientation, default: .standard)
        scrollSensitivity = try container.decode(.scrollSensitivity, default: 0.5, clampedTo: unit)
        scrollAcceleration = try container.decode(.scrollAcceleration, default: 0.5, clampedTo: unit)
        scrollDeadzone = try container.decode(.scrollDeadzone, default: 0.15, clampedTo: 0.0...0.99)
		invertScrollX = try container.decode(.invertScrollX, default: false)
        invertScrollY = try container.decode(.invertScrollY, default: false)
		customDirectionLayout = try container.decodeLenient(.customDirectionLayout, default: .fourWay)
        customHorizontalSliceSize = try container.decode(
            .customHorizontalSliceSize, default: JoystickSettings.defaultCustomSliceSize, clampedTo: unit)
        customVerticalSliceSize = try container.decode(
            .customVerticalSliceSize, default: JoystickSettings.defaultCustomSliceSize, clampedTo: unit)
        customDeadzone = try container.decode(
            .customDeadzone, default: JoystickSettings.defaultCustomDeadzone, clampedTo: unit)
		let decoded = (try? container.decode([String: Double].self, forKey: .cardinalDeadzones)) ?? [:]
		let valid = decoded.filter { key, value in
			StickDirectionLayout.fourWay.directions.contains { $0.rawValue == key } && unit.contains(value)
		}
		cardinalDeadzones = valid.isEmpty ? nil : valid
    }
}

/// An optional, per-field override of a `StickTuning`, applied when a layer is
/// active. `nil` field = inherit the profile-level stick tuning; a set field
/// replaces it. Mirrors the layer transparency model used for button mappings:
/// a layer only changes what it explicitly sets, otherwise it falls through to
/// the base profile.
struct StickTuningOverride: Codable, Equatable {
    var mode: StickMode?
    var mouseSensitivity: Double?
    var mouseAcceleration: Double?
    var mouseDeadzone: Double?
    var invertMouseY: Bool?
	var mouseOrientation: MouseStickOrientation?
    var scrollSensitivity: Double?
    var scrollAcceleration: Double?
    var scrollDeadzone: Double?
    var invertScrollX: Bool?
    var invertScrollY: Bool?
	var customDirectionLayout: StickDirectionLayout?
    var customHorizontalSliceSize: Double?
    var customVerticalSliceSize: Double?
    var customDeadzone: Double?

    /// True when nothing is overridden — the layer fully inherits the base stick.
    var isEmpty: Bool {
		mode == nil && mouseOrientation == nil &&
            mouseSensitivity == nil && mouseAcceleration == nil && mouseDeadzone == nil && invertMouseY == nil &&
			scrollSensitivity == nil && scrollAcceleration == nil && scrollDeadzone == nil &&
			invertScrollX == nil && invertScrollY == nil &&
			customDirectionLayout == nil && customHorizontalSliceSize == nil &&
			customVerticalSliceSize == nil && customDeadzone == nil
    }

    /// Overlays the set fields onto `base`, leaving unset fields inherited.
    func applied(to base: StickTuning) -> StickTuning {
        var t = base
        if let mode { t.mode = mode }
        if let mouseSensitivity { t.mouseSensitivity = mouseSensitivity }
        if let mouseAcceleration { t.mouseAcceleration = mouseAcceleration }
        if let mouseDeadzone { t.mouseDeadzone = mouseDeadzone }
        if let invertMouseY { t.invertMouseY = invertMouseY }
		if let mouseOrientation { t.mouseOrientation = mouseOrientation }
        if let scrollSensitivity { t.scrollSensitivity = scrollSensitivity }
        if let scrollAcceleration { t.scrollAcceleration = scrollAcceleration }
        if let scrollDeadzone { t.scrollDeadzone = scrollDeadzone }
		if let invertScrollX { t.invertScrollX = invertScrollX }
        if let invertScrollY { t.invertScrollY = invertScrollY }
		if let customDirectionLayout { t.customDirectionLayout = customDirectionLayout }
        if let customHorizontalSliceSize { t.customHorizontalSliceSize = customHorizontalSliceSize }
        if let customVerticalSliceSize { t.customVerticalSliceSize = customVerticalSliceSize }
        if let customDeadzone { t.customDeadzone = customDeadzone }
        return t
    }

    // MARK: - Codable (lenient mode so a newer build's StickMode never throws out the layer)

    enum CodingKeys: String, CodingKey {
        case mode
		case mouseSensitivity, mouseAcceleration, mouseDeadzone, invertMouseY, mouseOrientation
		case scrollSensitivity, scrollAcceleration, scrollDeadzone, invertScrollX, invertScrollY
		case customDirectionLayout, customHorizontalSliceSize, customVerticalSliceSize, customDeadzone
    }

    init(
        mode: StickMode? = nil,
        mouseSensitivity: Double? = nil,
        mouseAcceleration: Double? = nil,
        mouseDeadzone: Double? = nil,
        invertMouseY: Bool? = nil,
		mouseOrientation: MouseStickOrientation? = nil,
        scrollSensitivity: Double? = nil,
        scrollAcceleration: Double? = nil,
        scrollDeadzone: Double? = nil,
		invertScrollX: Bool? = nil,
        invertScrollY: Bool? = nil,
		customDirectionLayout: StickDirectionLayout? = nil,
        customHorizontalSliceSize: Double? = nil,
        customVerticalSliceSize: Double? = nil,
        customDeadzone: Double? = nil
    ) {
        self.mode = mode
        self.mouseSensitivity = mouseSensitivity
        self.mouseAcceleration = mouseAcceleration
        self.mouseDeadzone = mouseDeadzone
        self.invertMouseY = invertMouseY
		self.mouseOrientation = mouseOrientation
        self.scrollSensitivity = scrollSensitivity
        self.scrollAcceleration = scrollAcceleration
        self.scrollDeadzone = scrollDeadzone
		self.invertScrollX = invertScrollX
        self.invertScrollY = invertScrollY
		self.customDirectionLayout = customDirectionLayout
        self.customHorizontalSliceSize = customHorizontalSliceSize
        self.customVerticalSliceSize = customVerticalSliceSize
        self.customDeadzone = customDeadzone
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Lenient: an unknown StickMode raw value (newer build) → nil ("inherit")
        // instead of throwing and losing the whole override / layer.
        mode = try container.decodeLenient(.mode)
        mouseSensitivity = try container.decodeIfPresent(Double.self, forKey: .mouseSensitivity)
        mouseAcceleration = try container.decodeIfPresent(Double.self, forKey: .mouseAcceleration)
        mouseDeadzone = try container.decodeIfPresent(Double.self, forKey: .mouseDeadzone)
        invertMouseY = try container.decodeIfPresent(Bool.self, forKey: .invertMouseY)
		mouseOrientation = try container.decodeLenient(.mouseOrientation)
        scrollSensitivity = try container.decodeIfPresent(Double.self, forKey: .scrollSensitivity)
        scrollAcceleration = try container.decodeIfPresent(Double.self, forKey: .scrollAcceleration)
        scrollDeadzone = try container.decodeIfPresent(Double.self, forKey: .scrollDeadzone)
		invertScrollX = try container.decodeIfPresent(Bool.self, forKey: .invertScrollX)
        invertScrollY = try container.decodeIfPresent(Bool.self, forKey: .invertScrollY)
		customDirectionLayout = try container.decodeLenient(.customDirectionLayout)
        customHorizontalSliceSize = try container.decodeIfPresent(Double.self, forKey: .customHorizontalSliceSize)
        customVerticalSliceSize = try container.decodeIfPresent(Double.self, forKey: .customVerticalSliceSize)
        customDeadzone = try container.decodeIfPresent(Double.self, forKey: .customDeadzone)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(mode, forKey: .mode)
        try container.encodeIfPresent(mouseSensitivity, forKey: .mouseSensitivity)
        try container.encodeIfPresent(mouseAcceleration, forKey: .mouseAcceleration)
        try container.encodeIfPresent(mouseDeadzone, forKey: .mouseDeadzone)
        try container.encodeIfPresent(invertMouseY, forKey: .invertMouseY)
		try container.encodeIfPresent(mouseOrientation, forKey: .mouseOrientation)
        try container.encodeIfPresent(scrollSensitivity, forKey: .scrollSensitivity)
        try container.encodeIfPresent(scrollAcceleration, forKey: .scrollAcceleration)
        try container.encodeIfPresent(scrollDeadzone, forKey: .scrollDeadzone)
		try container.encodeIfPresent(invertScrollX, forKey: .invertScrollX)
        try container.encodeIfPresent(invertScrollY, forKey: .invertScrollY)
		try container.encodeIfPresent(customDirectionLayout, forKey: .customDirectionLayout)
        try container.encodeIfPresent(customHorizontalSliceSize, forKey: .customHorizontalSliceSize)
        try container.encodeIfPresent(customVerticalSliceSize, forKey: .customVerticalSliceSize)
        try container.encodeIfPresent(customDeadzone, forKey: .customDeadzone)
    }
}
