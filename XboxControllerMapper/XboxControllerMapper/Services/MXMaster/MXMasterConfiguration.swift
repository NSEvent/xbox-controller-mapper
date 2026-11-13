import Foundation

/// Device-level mouse settings from the MX Master settings tab. Stored
/// globally (like the Wii Remote's pointer tuning): they describe the mouse,
/// not a profile. `nil` leaves the device's own value untouched.
nonisolated struct MXMasterSettings: Equatable, Sendable {
	/// Pointer sensitivity written to the sensor (ADJUSTABLE_DPI).
	var dpi: Int?
	/// Reverses the main wheel on the device, independent of macOS natural
	/// scrolling (which applies to every mouse and trackpad at once).
	var invertVerticalWheel: Bool?
	/// Reverses the thumb wheel on the device.
	var invertThumbWheel: Bool?
	/// SmartShift: wheel speed that disengages the ratchet into free spin
	/// (1…50); 0 keeps the ratchet engaged at any speed.
	var smartShiftThreshold: Int?

	static let `default` = MXMasterSettings(dpi: nil, invertVerticalWheel: nil, invertThumbWheel: nil, smartShiftThreshold: nil)

	static let dpiRange = 200...8000
	static let dpiStep = 50
	static let smartShiftRange = 1...50
	/// HID++ value meaning "never leave ratchet mode".
	static let smartShiftAlwaysRatchet: UInt8 = 0xFF

	static func load(from defaults: UserDefaults = .standard) -> MXMasterSettings {
		let dpi = defaults.object(forKey: Config.mxMasterDPIKey) as? Int
		let smartShift = defaults.object(forKey: Config.mxMasterSmartShiftKey) as? Int
		return MXMasterSettings(
			dpi: dpi.flatMap { $0 > 0 ? $0 : nil },
			invertVerticalWheel: defaults.object(forKey: Config.mxMasterInvertVerticalWheelKey) as? Bool,
			invertThumbWheel: defaults.object(forKey: Config.mxMasterInvertThumbWheelKey) as? Bool,
			smartShiftThreshold: smartShift.flatMap { $0 >= 0 ? $0 : nil }
		)
	}

	/// Snaps a requested DPI into the device's range and step.
	static func clampedDPI(_ dpi: Int, range: ClosedRange<Int> = dpiRange, step: Int = dpiStep) -> Int {
		let clamped = min(max(dpi, range.lowerBound), range.upperBound)
		guard step > 0 else { return clamped }
		let snapped = range.lowerBound + ((clamped - range.lowerBound + step / 2) / step) * step
		return min(snapped, range.upperBound)
	}

	var smartShiftParam: UInt8? {
		guard let smartShiftThreshold else { return nil }
		guard smartShiftThreshold > 0 else { return Self.smartShiftAlwaysRatchet }
		return UInt8(min(max(smartShiftThreshold, Self.smartShiftRange.lowerBound), Self.smartShiftRange.upperBound))
	}
}

/// What ControllerKeys asks the mouse to do for the active profile.
///
/// Every divertable button is always diverted, so ControllerKeys sees each
/// press (live preview, press-to-pick, auto-follow); a press with nothing to
/// do gets the mouse's own behavior back (`usesNativeBehavior`). Wheels are
/// diverted only when the profile references them, keeping smooth native
/// scrolling otherwise. Left/right click are intercepted by an event tap only
/// when the profile references them.
nonisolated struct MXMasterDevicePlan: Equatable, Sendable {
	var divertedControls: Set<HIDPP.ControlID>
	var divertVerticalWheel: Bool
	var divertThumbWheel: Bool
	/// Left / right click is referenced, so the click tap runs.
	var interceptsClicks: Bool
	/// MX buttons that act without a direct mapping: layer activators and
	/// chord / sequence steps. They never fall back to native behavior.
	var structuralButtons: Set<ControllerButton>
	var settings: MXMasterSettings

	static let passthrough = MXMasterDevicePlan(divertedControls: [], divertVerticalWheel: false, divertThumbWheel: false, settings: .default)

	init(
		divertedControls: Set<HIDPP.ControlID>,
		divertVerticalWheel: Bool,
		divertThumbWheel: Bool,
		interceptsClicks: Bool = false,
		structuralButtons: Set<ControllerButton> = [],
		settings: MXMasterSettings
	) {
		self.divertedControls = divertedControls
		self.divertVerticalWheel = divertVerticalWheel
		self.divertThumbWheel = divertThumbWheel
		self.interceptsClicks = interceptsClicks
		self.structuralButtons = structuralButtons
		self.settings = settings
	}

	init(profile: Profile?, settings: MXMasterSettings) {
		let referenced = profile.map(Self.referencedButtons(in:)) ?? []
		self.init(
			divertedControls: Set(HIDPP.ControlID.allCases),
			divertVerticalWheel: referenced.contains(.mxMasterWheelUp) || referenced.contains(.mxMasterWheelDown),
			divertThumbWheel: referenced.contains(.mxMasterThumbWheelLeft) || referenced.contains(.mxMasterThumbWheelRight),
			interceptsClicks: referenced.contains(.mxMasterLeftClick) || referenced.contains(.mxMasterRightClick),
			structuralButtons: profile.map(Self.structuralButtons(in:)) ?? [],
			settings: settings
		)
	}

	/// Whether a press of `button` should do what the mouse does on its own
	/// (middle click, back / forward, ratchet toggle, a normal click) because
	/// ControllerKeys has nothing for it right now. `hasBinding` reports a
	/// direct mapping in the active layers.
	func usesNativeBehavior(_ button: ControllerButton, hasBinding: (ControllerButton) -> Bool) -> Bool {
		!structuralButtons.contains(button) && !hasBinding(button)
	}

	/// MX buttons used as layer activators or chord / sequence steps.
	static func structuralButtons(in profile: Profile) -> Set<ControllerButton> {
		var buttons = Set(profile.layers.compactMap(\.activatorButton))
		for chord in profile.chordMappings { buttons.formUnion(chord.buttons) }
		for sequence in profile.sequenceMappings { buttons.formUnion(sequence.allButtons) }
		return buttons.filter(\.isMXMasterOnly)
	}

	/// Every MX Master input the profile can act on: direct mappings (base and
	/// layers), layer activators, chords and sequences.
	static func referencedButtons(in profile: Profile) -> Set<ControllerButton> {
		var buttons = Set<ControllerButton>()
		for (button, mapping) in profile.buttonMappings where mapping.hasConfiguredBehavior {
			buttons.insert(button)
		}
		for layer in profile.layers {
			if let activator = layer.activatorButton { buttons.insert(activator) }
			for (button, mapping) in layer.buttonMappings where mapping.hasConfiguredBehavior {
				buttons.insert(button)
			}
		}
		for chord in profile.chordMappings { buttons.formUnion(chord.buttons) }
		for sequence in profile.sequenceMappings { buttons.formUnion(sequence.allButtons) }
		return buttons.filter(\.isMXMasterOnly)
	}
}

/// Turns diverted wheel motion into discrete wheel "button" taps, and decides
/// per notch whether the notch drives a mapping or falls back to a normal
/// scroll. Fallback keeps the wheel scrolling when only one direction is
/// mapped, or when the wheel is used only while a layer is held.
nonisolated struct MXMasterWheelRouter {
	enum Output: Equatable {
		case tap(ControllerButton)
		/// Native-feeling scroll in lines; positive is up / right before the
		/// user's direction preferences are applied.
		case scroll(lines: Int)
	}

	/// Thumb-wheel units per emitted step. The thumb wheel has no detents and
	/// reports 120 units per diverted revolution; 15 ≈ one mapped step per
	/// eighth of a turn.
	static let thumbWheelUnitsPerStep = 15

	private var thumbRemainder = 0

	/// `hasBinding` reports whether a wheel direction resolves to an action
	/// right now (active layers included).
	mutating func route(verticalNotches notches: Int, hasBinding: (ControllerButton) -> Bool) -> [Output] {
		guard notches != 0 else { return [] }
		let button: ControllerButton = notches > 0 ? .mxMasterWheelUp : .mxMasterWheelDown
		guard hasBinding(button) else { return [.scroll(lines: notches)] }
		return Array(repeating: .tap(button), count: abs(notches))
	}

	mutating func route(thumbUnits units: Int, hasBinding: (ControllerButton) -> Bool) -> [Output] {
		guard units != 0 else { return [] }
		// A direction change discards travel toward the old direction.
		if thumbRemainder != 0, (thumbRemainder > 0) != (units > 0) { thumbRemainder = 0 }
		thumbRemainder += units
		let steps = thumbRemainder / Self.thumbWheelUnitsPerStep
		guard steps != 0 else { return [] }
		thumbRemainder -= steps * Self.thumbWheelUnitsPerStep
		let button: ControllerButton = steps > 0 ? .mxMasterThumbWheelRight : .mxMasterThumbWheelLeft
		guard hasBinding(button) else { return [.scroll(lines: steps)] }
		return Array(repeating: .tap(button), count: abs(steps))
	}

	mutating func reset() {
		thumbRemainder = 0
	}
}

/// Tracks diverted controls held on the mouse, so a notification listing the
/// currently-held set becomes press / release edges.
nonisolated struct MXMasterControlTracker {
	struct Event: Equatable {
		let button: ControllerButton
		let pressed: Bool
	}

	private(set) var held = Set<UInt16>()

	mutating func process(heldControls: Set<UInt16>) -> [Event] {
		let released = held.subtracting(heldControls)
		let pressed = heldControls.subtracting(held)
		held = heldControls
		return Self.events(for: released, pressed: false) + Self.events(for: pressed, pressed: true)
	}

	/// Releases everything (disconnect / stop / un-divert).
	mutating func reset() -> [Event] {
		process(heldControls: [])
	}

	private static func events(for controls: Set<UInt16>, pressed: Bool) -> [Event] {
		HIDPP.ControlID.allCases
			.filter { controls.contains($0.rawValue) }
			.map { Event(button: ControllerButton.mxMasterButton(for: $0), pressed: pressed) }
	}
}
