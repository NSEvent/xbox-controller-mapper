import Foundation
import CoreGraphics
import TriggerKitCore

// MARK: - Profile Icons

/// Available icons for profile customization
enum ProfileIcon: String, CaseIterable, Identifiable {
    // Gaming
    case gamecontroller = "gamecontroller.fill"
    case arcade = "arcade.stick"
    case dpad = "dpad.fill"

    // General
    case star = "star.fill"
    case heart = "heart.fill"
    case bolt = "bolt.fill"
    case flame = "flame.fill"
    case sparkles = "sparkles"

    // Objects
    case keyboard = "keyboard.fill"
    case desktopcomputer = "desktopcomputer"
    case laptopcomputer = "laptopcomputer"
    case display = "display"
    case tv = "tv.fill"

    // Activities
    case music = "music.note"
    case film = "film.fill"
    case photo = "photo.fill"
    case paintbrush = "paintbrush.fill"
    case pencil = "pencil"

    // Shapes & Symbols
    case circle = "circle.fill"
    case square = "square.fill"
    case triangle = "triangle.fill"
    case diamond = "diamond.fill"
    case hexagon = "hexagon.fill"

    // Nature
    case leaf = "leaf.fill"
    case moon = "moon.fill"
    case sun = "sun.max.fill"
    case cloud = "cloud.fill"
    case snowflake = "snowflake"

    // People & Creatures
    case person = "person.fill"
    case figure = "figure.run"
    case hare = "hare.fill"
    case tortoise = "tortoise.fill"
    case bird = "bird.fill"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gamecontroller: return "Controller"
        case .arcade: return "Arcade"
        case .dpad: return "D-Pad"
        case .star: return "Star"
        case .heart: return "Heart"
        case .bolt: return "Bolt"
        case .flame: return "Flame"
        case .sparkles: return "Sparkles"
        case .keyboard: return "Keyboard"
        case .desktopcomputer: return "Desktop"
        case .laptopcomputer: return "Laptop"
        case .display: return "Display"
        case .tv: return "TV"
        case .music: return "Music"
        case .film: return "Film"
        case .photo: return "Photo"
        case .paintbrush: return "Paintbrush"
        case .pencil: return "Pencil"
        case .circle: return "Circle"
        case .square: return "Square"
        case .triangle: return "Triangle"
        case .diamond: return "Diamond"
        case .hexagon: return "Hexagon"
        case .leaf: return "Leaf"
        case .moon: return "Moon"
        case .sun: return "Sun"
        case .cloud: return "Cloud"
        case .snowflake: return "Snowflake"
        case .person: return "Person"
        case .figure: return "Running"
        case .hare: return "Hare"
        case .tortoise: return "Tortoise"
        case .bird: return "Bird"
        }
    }

    /// Grouped icons for the picker UI
    static var grouped: [(name: String, icons: [ProfileIcon])] {
        [
            ("Gaming", [.gamecontroller, .arcade, .dpad]),
            ("General", [.star, .heart, .bolt, .flame, .sparkles]),
            ("Devices", [.keyboard, .desktopcomputer, .laptopcomputer, .display, .tv]),
            ("Activities", [.music, .film, .photo, .paintbrush, .pencil]),
            ("Shapes", [.circle, .square, .triangle, .diamond, .hexagon]),
            ("Nature", [.leaf, .moon, .sun, .cloud, .snowflake]),
            ("Characters", [.person, .figure, .hare, .tortoise, .bird])
        ]
    }
}

/// Quick preset for the four D-pad primary actions. `.custom` means at least
/// one D-pad direction has been individually edited away from the built-in sets.
enum DPadPreset: String, Codable, CaseIterable, Identifiable {
    case arrows
    case wasd
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .arrows: return "Arrows"
        case .wasd: return "WASD"
        case .custom: return "Custom"
        }
    }

    var shortLabel: String {
        switch self {
        case .arrows: return "Arrows"
        case .wasd: return "WASD"
        case .custom: return "Custom"
        }
    }

    static let buttons: [ControllerButton] = [.dpadUp, .dpadLeft, .dpadRight, .dpadDown]

    func primaryKeyCode(for button: ControllerButton) -> CGKeyCode? {
        switch (self, button) {
        case (.arrows, .dpadUp): return KeyCodeMapping.upArrow
        case (.arrows, .dpadDown): return KeyCodeMapping.downArrow
        case (.arrows, .dpadLeft): return KeyCodeMapping.leftArrow
        case (.arrows, .dpadRight): return KeyCodeMapping.rightArrow
        case (.wasd, .dpadUp): return KeyCodeMapping.keyW
        case (.wasd, .dpadDown): return KeyCodeMapping.keyS
        case (.wasd, .dpadLeft): return KeyCodeMapping.keyA
        case (.wasd, .dpadRight): return KeyCodeMapping.keyD
        case (.custom, _): return nil
        default: return nil
        }
    }

    func apply(to mappings: inout [ControllerButton: KeyMapping]) {
        guard self != .custom else { return }

        for button in Self.buttons {
            guard let keyCode = primaryKeyCode(for: button) else { continue }
            var mapping = mappings[button] ?? KeyMapping()
            mapping.keyCode = keyCode
            mapping.modifiers = ModifierFlags()
            mapping.macroId = nil
            mapping.scriptId = nil
            mapping.systemCommand = nil
			mapping.midiControlChange = nil
            mapping.hint = nil
            mapping.isHoldModifier = false
            // Preset directions use the held-key path (diagonal movement);
            // repeat-while-held is opt-in and opts the direction out of it.
            mapping.repeatMapping = RepeatMapping(enabled: false, interval: 0.05)
            mappings[button] = mapping
        }
    }

    static func resolved(from mappings: [ControllerButton: KeyMapping]) -> DPadPreset {
        if matches(.arrows, mappings: mappings) { return .arrows }
        if matches(.wasd, mappings: mappings) { return .wasd }
        return .custom
    }

    private static func matches(_ preset: DPadPreset, mappings: [ControllerButton: KeyMapping]) -> Bool {
        buttons.allSatisfy { button in
            guard let expected = preset.primaryKeyCode(for: button),
                  let mapping = mappings[button] else {
                return false
            }
            return mapping.keyCode == expected &&
                   mapping.modifiers == ModifierFlags() &&
                   mapping.macroId == nil &&
                   mapping.scriptId == nil &&
                   mapping.systemCommand == nil &&
				   mapping.midiControlChange == nil &&
                   !mapping.isHoldModifier
        }
    }
}

/// Quick preset for the four custom virtual stick direction primary actions.
/// These are not stick modes; they only seed the mappings used by `.custom`.
enum StickDirectionPreset: String, Codable, CaseIterable, Identifiable {
    case wasd
    case arrows

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wasd: return "WASD"
        case .arrows: return "Arrow Keys"
        }
    }

    var shortLabel: String {
        switch self {
        case .wasd: return "WASD"
        case .arrows: return "Arrows"
        }
    }

    static let directions: [JoystickDirection] = [.up, .left, .right, .down]

    func primaryKeyCode(for direction: JoystickDirection) -> CGKeyCode? {
        switch (self, direction) {
        case (.wasd, .up): return KeyCodeMapping.keyW
        case (.wasd, .down): return KeyCodeMapping.keyS
        case (.wasd, .left): return KeyCodeMapping.keyA
        case (.wasd, .right): return KeyCodeMapping.keyD
        case (.arrows, .up): return KeyCodeMapping.upArrow
        case (.arrows, .down): return KeyCodeMapping.downArrow
        case (.arrows, .left): return KeyCodeMapping.leftArrow
        case (.arrows, .right): return KeyCodeMapping.rightArrow
        default: return nil
        }
    }

    func apply(to mappings: inout [ControllerButton: KeyMapping], side: JoystickSide) {
        for direction in Self.directions {
            guard let keyCode = primaryKeyCode(for: direction) else { continue }
            let button = ControllerButton.joystickDirectionButton(side: side, direction: direction)
            var mapping = mappings[button] ?? KeyMapping()
            mapping.keyCode = keyCode
            mapping.modifiers = ModifierFlags()
            mapping.macroId = nil
            mapping.scriptId = nil
            mapping.systemCommand = nil
			mapping.midiControlChange = nil
            mapping.hint = nil
            mapping.isHoldModifier = true
            mapping.holdRepeatEnabled = true
            mapping.holdRepeatInterval = 0.05
            mapping.repeatMapping = nil
            mappings[button] = mapping
        }
    }

    static func resolved(from mappings: [ControllerButton: KeyMapping], side: JoystickSide) -> StickDirectionPreset? {
        if matches(.wasd, mappings: mappings, side: side) { return .wasd }
        if matches(.arrows, mappings: mappings, side: side) { return .arrows }
        return nil
    }

    private static func matches(
        _ preset: StickDirectionPreset,
        mappings: [ControllerButton: KeyMapping],
        side: JoystickSide
    ) -> Bool {
        directions.allSatisfy { direction in
            let button = ControllerButton.joystickDirectionButton(side: side, direction: direction)
            guard let expected = preset.primaryKeyCode(for: direction),
                  let mapping = mappings[button] else {
                return false
            }
            return mapping.keyCode == expected &&
                   mapping.modifiers == ModifierFlags() &&
                   mapping.macroId == nil &&
                   mapping.scriptId == nil &&
                   mapping.systemCommand == nil &&
				   mapping.midiControlChange == nil &&
                   mapping.isHoldModifier &&
                   mapping.holdRepeatEnabled
        }
    }
}

/// A complete mapping profile
struct Profile: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var isDefault: Bool
    var createdAt: Date
    var modifiedAt: Date

    /// Custom icon for the profile (SF Symbol name)
    var icon: String?

	/// Preferred controller preview for this profile's map editor.
	var controllerPreviewLayout: ControllerPreviewLayout
	var pinnedControllerPreviewLayout: ControllerPreviewLayout?
	var customControllerLayoutID: UUID?

    /// Button mappings (system-wide defaults)
    var buttonMappings: [ControllerButton: KeyMapping]

    /// Last recognized D-pad quick preset. Individual D-pad edits flip this to `.custom`.
    var dpadPreset: DPadPreset

	/// Explicit provenance for preset behavior. Repeat timing is not provenance:
	/// users can manually select the same 20 Hz rate as the preset picker.
	var dpadPresetWasExplicitlySelected: Bool

    /// Chord mappings
    var chordMappings: [ChordMapping]

    /// Sequence mappings (ordered button sequences)
    var sequenceMappings: [SequenceMapping]

    /// Joystick settings
    var joystickSettings: JoystickSettings

    /// DualSense LED settings
    var dualSenseLEDSettings: DualSenseLEDSettings

    /// App Bundle IDs that trigger this profile automatically
    var linkedApps: [String]

    /// App Bundle ID to layer ID mappings within this profile.
    /// Evaluated after profile auto-switching; manual held layers still take priority.
    var appLayerBindings: [String: UUID]

    /// Controllers that trigger this profile automatically when connected
    var linkedControllers: [ControllerProfileBinding]

    /// Profile whose on-screen keyboard settings this profile inherits.
    /// Nil means this profile owns its keyboard/app/website settings directly.
    var inheritedOnScreenKeyboardProfileId: UUID?

    /// Dispatch strategy for simple key mappings
    var inputLatencyMode: InputLatencyMode

	/// Optional click-through guide for the running profile.
	var mappingOverlayMode: MappingOverlayMode = .off
	var mappingOverlayPosition: MappingOverlayPosition = .bottomLeft

    /// Defined macros for this profile
    var macros: [Macro]

    /// Defined JavaScript scripts for this profile
    var scripts: [Script]

    /// On-screen keyboard settings (quick texts, app bar, websites, toggle shortcut, etc.)
    var onScreenKeyboardSettings: OnScreenKeyboardSettings

    /// Gesture mappings (DualSense gyroscope tilt gestures)
    var gestureMappings: [GestureMapping]

    /// Mapping layers (max 12) - activated by holding a button
    var layers: [Layer]

    /// Touchpad region mappings (quadrant-based actions).
    /// **Legacy v1.** Original schema used this list as the source of truth for
    /// quadrant bindings. Schema v3+ promotes quadrants to eight first-class
    /// `ControllerButton` cases (4 regions × {touch, click}), each stored in
    /// `buttonMappings`. This array is preserved on the type so legacy configs
    /// decode cleanly; `ProfileConfigurationMigrationService` drains it on load.
    var touchpadRegionMappings: [TouchpadRegionMapping]

    /// **Legacy v2.** Briefly used in schema v2 to store per-quadrant trigger
    /// sense alongside 4 single-case quadrant buttons. Schema v3 splits the
    /// quadrant into separate touch/click button cases, so this map is no
    /// longer authoritative — but we keep it on the type for a release so v2
    /// configs migrate cleanly. Drained on load.
    var touchpadRegionTriggerModes: [ControllerButton: TouchpadTriggerMode]

    /// Selects which set of touchpad buttons is active for this profile.
    /// `.wholePad` (default) → classic 4 touchpad buttons fire. `.quadrants`
    /// → 4 region click + 4 region touch buttons fire instead. Two-finger
    /// buttons stay active in both modes.
    var touchpadInputMode: TouchpadInputMode

    /// Command wheel actions (standalone wheel, independent of on-screen keyboard)
    var commandWheelActions: [CommandWheelAction]

    /// Snapshots of shared TriggerKit library macros referenced by this
    /// profile's mappings, keyed by library macro ID. A mapping's `macroId`
    /// that isn't found in `macros` resolves against the shared library; the
    /// snapshot keeps the binding runnable (and the profile portable) when
    /// the library macro is deleted or the profile is opened on another
    /// machine. Maintained by `SharedMacroSnapshotPolicy` on save.
    var sharedMacroSnapshots: [UUID: AutomationProgram]

    init(
        id: UUID = UUID(),
        name: String,
        isDefault: Bool = false,
        icon: String? = nil,
		controllerPreviewLayout: ControllerPreviewLayout = .active,
        buttonMappings: [ControllerButton: KeyMapping] = [:],
        dpadPreset: DPadPreset = .custom,
        chordMappings: [ChordMapping] = [],
        sequenceMappings: [SequenceMapping] = [],
        joystickSettings: JoystickSettings = .default,
        dualSenseLEDSettings: DualSenseLEDSettings = .default,
        linkedApps: [String] = [],
		appLayerBindings: [String: UUID] = [:],
        linkedControllers: [ControllerProfileBinding] = [],
	inheritedOnScreenKeyboardProfileId: UUID? = nil,
        inputLatencyMode: InputLatencyMode = .standard,
        macros: [Macro] = [],
        scripts: [Script] = [],
        onScreenKeyboardSettings: OnScreenKeyboardSettings = OnScreenKeyboardSettings(),
        gestureMappings: [GestureMapping] = [],
        layers: [Layer] = [],
        touchpadRegionMappings: [TouchpadRegionMapping] = [],
        touchpadRegionTriggerModes: [ControllerButton: TouchpadTriggerMode] = [:],
        touchpadInputMode: TouchpadInputMode = .wholePad,
        commandWheelActions: [CommandWheelAction] = [],
        sharedMacroSnapshots: [UUID: AutomationProgram] = [:]
    ) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
        self.icon = icon
		self.controllerPreviewLayout = controllerPreviewLayout
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.buttonMappings = buttonMappings
		self.dpadPreset = dpadPreset
		self.dpadPresetWasExplicitlySelected = dpadPreset != .custom
        self.chordMappings = chordMappings
        self.sequenceMappings = sequenceMappings
        self.joystickSettings = joystickSettings
        self.dualSenseLEDSettings = dualSenseLEDSettings
        self.linkedApps = linkedApps
		self.appLayerBindings = appLayerBindings
        self.linkedControllers = linkedControllers
	self.inheritedOnScreenKeyboardProfileId = inheritedOnScreenKeyboardProfileId
        self.inputLatencyMode = inputLatencyMode
        self.macros = macros
        self.scripts = scripts
        self.onScreenKeyboardSettings = onScreenKeyboardSettings
        self.gestureMappings = gestureMappings
        self.layers = layers
        self.touchpadRegionMappings = touchpadRegionMappings
        self.touchpadRegionTriggerModes = touchpadRegionTriggerModes
        self.touchpadInputMode = touchpadInputMode
        self.commandWheelActions = commandWheelActions
        self.sharedMacroSnapshots = sharedMacroSnapshots
		reconcileDPadPreset()
    }

    /// Validates the profile for sanity
    func isValid() -> Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        
        return joystickSettings.isValid() && dualSenseLEDSettings.isValid()
    }

    /// Creates a default profile with sensible mappings
    static func createDefault() -> Profile {
        var mappings: [ControllerButton: KeyMapping] = [:]

        // Face buttons
        // A = Mouse left click (hold modifier style)
        mappings[.a] = KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick, isHoldModifier: true)

        // B = Return, long hold = Cmd+Return
        mappings[.b] = KeyMapping(
            keyCode: KeyCodeMapping.return,
            longHoldMapping: LongHoldMapping(keyCode: KeyCodeMapping.return, modifiers: .command, threshold: 0.5)
        )

        // X = Delete with repeat
        mappings[.x] = KeyMapping(
            keyCode: KeyCodeMapping.delete,
            repeatMapping: RepeatMapping(enabled: true, interval: 0.05)
        )

        // Y = Escape
        mappings[.y] = .key(KeyCodeMapping.escape)

        // Bumpers as held modifiers
        // LB = Option (hold), double-tap = Cmd+Opt+Ctrl+Period
        mappings[.leftBumper] = KeyMapping(
            modifiers: .option,
            doubleTapMapping: DoubleTapMapping(
                keyCode: KeyCodeMapping.period,
                modifiers: ModifierFlags(command: true, option: true, shift: false, control: true),
                threshold: 0.4
            ),
            isHoldModifier: true
        )

        // RB = Control (hold)
        mappings[.rightBumper] = .holdModifier(.control)

        // Triggers
        // LT = F13 (brightness key)
        mappings[.leftTrigger] = .key(105)

        // RT = Command (hold)
        mappings[.rightTrigger] = .holdModifier(.command)

        // D-pad as arrow keys with repeat
        mappings[.dpadUp] = KeyMapping(
            keyCode: KeyCodeMapping.upArrow,
            repeatMapping: RepeatMapping(enabled: false, interval: 0.05)
        )
        mappings[.dpadDown] = KeyMapping(
            keyCode: KeyCodeMapping.downArrow,
            repeatMapping: RepeatMapping(enabled: false, interval: 0.05)
        )
        mappings[.dpadLeft] = KeyMapping(
            keyCode: KeyCodeMapping.leftArrow,
            repeatMapping: RepeatMapping(enabled: false, interval: 0.05)
        )
        mappings[.dpadRight] = KeyMapping(
            keyCode: KeyCodeMapping.rightArrow,
            repeatMapping: RepeatMapping(enabled: false, interval: 0.05)
        )

        // Special buttons
        // Menu = Cmd+V, double-tap = Shift+Cmd+V, long hold = Cmd+L
        mappings[.menu] = KeyMapping(
            keyCode: KeyCodeMapping.keyV,
            modifiers: .command,
            longHoldMapping: LongHoldMapping(keyCode: KeyCodeMapping.keyL, modifiers: .command, threshold: 0.2),
            doubleTapMapping: DoubleTapMapping(
                keyCode: KeyCodeMapping.keyV,
                modifiers: ModifierFlags(command: true, option: false, shift: true, control: false),
                threshold: 0.4
            )
        )

        // View = Cmd+C, double-tap = Cmd+A
        mappings[.view] = KeyMapping(
            keyCode: KeyCodeMapping.keyC,
            modifiers: .command,
            doubleTapMapping: DoubleTapMapping(keyCode: KeyCodeMapping.keyA, modifiers: .command, threshold: 0.4)
        )

        // Xbox = Space
        mappings[.xbox] = .key(KeyCodeMapping.space)

        // Share = Cmd+Opt (hold)
        mappings[.share] = KeyMapping(
            modifiers: ModifierFlags(command: true, option: true, shift: false, control: false),
            isHoldModifier: true
        )

        // Thumbstick clicks
        // Left stick = Option+A, long hold = Cmd+Tab
        mappings[.leftThumbstick] = KeyMapping(
            keyCode: KeyCodeMapping.keyA,
            modifiers: .option,
            longHoldMapping: LongHoldMapping(keyCode: KeyCodeMapping.tab, modifiers: .command, threshold: 0.5)
        )

        // Right stick = Ctrl+C, double-tap = Cmd+W
        mappings[.rightThumbstick] = KeyMapping(
            keyCode: KeyCodeMapping.keyC,
            modifiers: .control,
            doubleTapMapping: DoubleTapMapping(keyCode: KeyCodeMapping.keyW, modifiers: .command, threshold: 0.4)
        )

        // DualSense touchpad click = Mouse left click (hold modifier style)
        mappings[.touchpadButton] = KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick, isHoldModifier: true)

        // DualSense touchpad two-finger click = Mouse right click (hold modifier style)
        mappings[.touchpadTwoFingerButton] = KeyMapping(keyCode: KeyCodeMapping.mouseRightClick, isHoldModifier: true)

        // DualSense touchpad tap = Mouse left click
        mappings[.touchpadTap] = KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick, isHoldModifier: true)

        // DualSense touchpad two-finger tap = Mouse right click
        mappings[.touchpadTwoFingerTap] = KeyMapping(keyCode: KeyCodeMapping.mouseRightClick, isHoldModifier: true)

        // Steam Controller right touchpad = Mouse left click by default
        mappings[.rightTouchpadButton] = KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick, isHoldModifier: true)
        mappings[.rightTouchpadTap] = KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick, isHoldModifier: true)

		// Oura Ring tap gestures. Single tap behaves like the default click;
		// multi-tap gestures keep calibration controls editable.
		mappings[.ouraTap] = KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick, isHoldModifier: true)
		applyOuraGestureDefaults(to: &mappings)

        // Chord mappings
        let chords: [ChordMapping] = [
            // RB + X = Cmd+Delete
            ChordMapping(buttons: [.rightBumper, .x], keyCode: KeyCodeMapping.delete, modifiers: .command),
            // LB + View = Cmd+Minus
            ChordMapping(buttons: [.leftBumper, .view], keyCode: KeyCodeMapping.minus, modifiers: .command),
            // RB + View = Cmd+Equal
            ChordMapping(buttons: [.rightBumper, .view], keyCode: KeyCodeMapping.equal, modifiers: .command),
            // Menu + RB = Cmd+Equal
            ChordMapping(buttons: [.menu, .rightBumper], keyCode: KeyCodeMapping.equal, modifiers: .command),
            // RB + D-Right = Ctrl+E
            ChordMapping(buttons: [.rightBumper, .dpadRight], keyCode: KeyCodeMapping.keyE, modifiers: .control),
            // RB + D-Left = Ctrl+A
            ChordMapping(buttons: [.rightBumper, .dpadLeft], keyCode: KeyCodeMapping.keyA, modifiers: .control),
            // Xbox/Menu (DualSense: PS + Options) = Center mouse on main display
            ChordMapping(
                buttons: [.xbox, .menu],
                systemCommand: .shellCommand(
                    command: "osascript -l JavaScript -e 'ObjC.import(\"CoreGraphics\"); var b=$.CGDisplayBounds($.CGMainDisplayID()); $.CGWarpMouseCursorPosition($.CGPointMake(b.origin.x + b.size.width / 2, b.origin.y + b.size.height / 2));'",
                    inTerminal: false
                ),
                hint: "Center Mouse"
            )
        ]

        // Joystick settings tuned for comfortable use
        let joystick = JoystickSettings(
            leftStick: .leftDefault,
            rightStick: .rightDefault,
            scrollBoostMultiplier: 4.0,
            focusModeSensitivity: 0.1,
            focusModeModifier: .command
        )

        return Profile(
            name: "Default",
            isDefault: true,
            buttonMappings: mappings,
            dpadPreset: .arrows,
            chordMappings: chords,
            joystickSettings: joystick
        )
    }

	private static func applyOuraGestureDefaults(to mappings: inout [ControllerButton: KeyMapping]) {
		if mappings[.ouraDoubleTap] == nil {
			mappings[.ouraDoubleTap] = KeyMapping(systemCommand: .centerOuraRing, hint: "Center Ring")
		}
		if mappings[.ouraTripleTap] == nil {
			mappings[.ouraTripleTap] = KeyMapping(systemCommand: .toggleOuraMotion, hint: "Toggle Ring Mouse")
		}
	}
}

// MARK: - Custom Codable for Dictionary with enum keys

extension Profile {
	// Keep the original key readable by older builds. They skip layer-only
	// actions instead of treating them as global or rejecting the profile.
	private struct LayerSequence: Codable {
		let index: Int
		let mapping: SequenceMapping
	}

	enum CodingKeys: String, CodingKey {
			case id, name, isDefault, icon, createdAt, modifiedAt
			case controllerPreviewLayout, pinnedControllerPreviewLayout, customControllerLayoutID, mappingOverlayMode, mappingOverlayPosition
			case buttonMappings, dpadPreset, dpadPresetWasExplicitlySelected
			case chordMappings, sequenceMappings, layerSequences, joystickSettings
		case dualSenseLEDSettings, linkedApps, appLayerBindings, linkedControllers, inputLatencyMode, macros, scripts
	case inheritedOnScreenKeyboardProfileId
        case onScreenKeyboardSettings, gestureMappings, layers, touchpadRegionMappings, commandWheelActions
        case touchpadRegionTriggerModes
        case touchpadInputMode
        case sharedMacroSnapshots
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // id stays strict — a Profile without an ID is genuinely invalid.
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(.name, default: "Unnamed")
        isDefault = try container.decode(.isDefault, default: false)
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
        createdAt = try container.decode(.createdAt, default: Date())
			modifiedAt = try container.decode(.modifiedAt, default: Date())
			controllerPreviewLayout = try container.decodeLenient(.controllerPreviewLayout, default: .active)
			let pin: ControllerPreviewLayout = try container.decodeLenient(.pinnedControllerPreviewLayout, default: .active)
			pinnedControllerPreviewLayout = pin == .active ? nil : pin
			customControllerLayoutID = try? container.decode(UUID.self, forKey: .customControllerLayoutID)
			if let pinnedControllerPreviewLayout { controllerPreviewLayout = pinnedControllerPreviewLayout }

			// Decode button mappings from string-keyed dictionary. Schema v2 used
        // four single-case quadrant button keys (e.g. "touchpadRegionTopLeft");
        // schema v3 splits these into per-trigger variants. We rewrite v2 keys
        // to v3 keys here using the trigger-mode hint in the legacy
        // `touchpadRegionTriggerModes` field. By the time the rewrite finishes
        // only v3-shaped keys remain, and the legacy trigger-mode map can be
        // discarded.
        var stringKeyedMappings = try container.decode(.buttonMappings, default: [String: KeyMapping]())
        let legacyTriggerModes = try container.decode(.touchpadRegionTriggerModes, default: [String: TouchpadTriggerMode]())
        Profile.rewriteV2QuadrantKeys(stringKeyedMappings: &stringKeyedMappings,
                                      legacyTriggerModes: legacyTriggerModes)
        buttonMappings = Dictionary(uniqueKeysWithValues: stringKeyedMappings.compactMap { key, value in
            guard let button = ControllerButton(rawValue: key) else {
                NSLog("[Profile] Ignoring unknown button mapping key: %@", key)
                return nil
            }
            return (button, value)
		})
		// Preserve an explicitly empty profile across save and reload.
		if !container.contains(.buttonMappings) || !stringKeyedMappings.isEmpty {
			Self.applyOuraGestureDefaults(to: &buttonMappings)
		}
		let storedDPadPreset = try container.decode(
			.dpadPreset,
			default: DPadPreset.resolved(from: buttonMappings)
		)
		let storedPresetWasExplicitlySelected = try container.decode(
			.dpadPresetWasExplicitlySelected,
			default: false
		)
		// 2.6.2 inferred presets from matching key values. Its saved data cannot
		// distinguish a picker selection from a manual 20 Hz mapping, so legacy
		// profiles conservatively become Custom until the user selects a preset.
		let hasValidExplicitPreset = storedPresetWasExplicitlySelected
			&& storedDPadPreset != .custom
			&& DPadPreset.resolved(from: buttonMappings) == storedDPadPreset
		dpadPreset = hasValidExplicitPreset ? storedDPadPreset : .custom
		dpadPresetWasExplicitlySelected = hasValidExplicitPreset

        chordMappings = try container.decode(.chordMappings, default: [])
		sequenceMappings = try container.decode(.sequenceMappings, default: [])
		let scoped = try container.decodeIfPresent([LayerSequence].self, forKey: .layerSequences) ?? []
		for item in scoped {
			guard item.mapping.layerID != nil, (0...sequenceMappings.count).contains(item.index) else {
				throw DecodingError.dataCorruptedError(forKey: .layerSequences, in: container,
					debugDescription: "Invalid layer sequence or position")
			}
			sequenceMappings.insert(item.mapping, at: item.index)
		}
        joystickSettings = try container.decode(.joystickSettings, default: .default)
        dualSenseLEDSettings = try container.decode(.dualSenseLEDSettings, default: .default)
        linkedApps = try container.decode(.linkedApps, default: [])
		appLayerBindings = try container.decode(.appLayerBindings, default: [:])
        linkedControllers = try container.decode(.linkedControllers, default: [])
	inheritedOnScreenKeyboardProfileId = try container.decodeIfPresent(UUID.self, forKey: .inheritedOnScreenKeyboardProfileId)
        inputLatencyMode = try container.decode(.inputLatencyMode, default: .standard)
		mappingOverlayMode = try container.decode(.mappingOverlayMode, default: .off)
		mappingOverlayPosition = try container.decode(.mappingOverlayPosition, default: .bottomLeft)
        macros = try container.decode(.macros, default: [])
        scripts = try container.decode(.scripts, default: [])
        onScreenKeyboardSettings = try container.decode(.onScreenKeyboardSettings, default: OnScreenKeyboardSettings())
        gestureMappings = try container.decode(.gestureMappings, default: [])
        layers = try container.decode(.layers, default: [])
        touchpadRegionMappings = try container.decode(.touchpadRegionMappings, default: [])
        // The trigger-mode map is consumed by the v2→v3 rewrite above; we
        // intentionally drop it on decode so re-encoding doesn't propagate
        // stale legacy state.
        touchpadRegionTriggerModes = [:]
        // v3 configs always write `touchpadInputMode`. Pre-v3 configs (v1/v2)
        // omit it — for those we infer the mode from the data shape, since v2
        // quadrant keys have already been rewritten into `buttonMappings` by
        // this point and v1 data sits in `touchpadRegionMappings` waiting for
        // the load-coordinator migration. Critically, we MUST NOT infer for
        // v3 configs: the user may have deliberately switched back to wholePad
        // while leftover quadrant button mappings persist, and the inference
        // would clobber that choice on every load.
        if container.contains(.touchpadInputMode) {
            touchpadInputMode = try container.decode(.touchpadInputMode, default: .wholePad)
        } else {
            let hasQuadrantData = buttonMappings.keys.contains(where: { $0.isTouchpadQuadrant })
            let hasLegacyV1Data = !touchpadRegionMappings.isEmpty
            touchpadInputMode = (hasQuadrantData || hasLegacyV1Data) ? .quadrants : .wholePad
        }
        commandWheelActions = try container.decode(.commandWheelActions, default: [])

        // Stored string-keyed so the JSON stays an object (UUID-keyed Swift
        // dictionaries encode as flat arrays).
        // Decode each snapshot leniently: a forward-versioned program written by
        // a newer build throws from AutomationProgram.init(from:), and without
        // this wrapper that throw would unwind the entire profile array decode
        // (every profile would vanish). Drop just the undecodable entry instead.
        let stringKeyedSnapshots = try container.decode(.sharedMacroSnapshots, default: [String: LossyDecoded<AutomationProgram>]())
        sharedMacroSnapshots = Dictionary(uniqueKeysWithValues: stringKeyedSnapshots.compactMap { key, wrapper -> (UUID, AutomationProgram)? in
            guard let id = UUID(uuidString: key) else { return nil }
            guard let value = wrapper.value else {
                // Snapshot present but undecodable — almost always a newer schema
                // version on a downgrade. Drop it (it regenerates from the live
                // library on the next save) but log so genuine corruption isn't
                // silent.
                NSLog("[ControllerKeys] Dropping undecodable shared-macro snapshot %@", key)
                return nil
            }
            return (id, value)
        })

        migrateLegacyStickKeyModes()
        migrateLegacyDPadPresetRepeatSeeds()
    }

    /// 2.7.x and earlier seeded the four preset d-pad directions with
    /// repeatMapping enabled (20 Hz) even though the preset hold path ignored
    /// it. Now that an enabled repeat opts a direction out of the hold path,
    /// flip untouched seeds off on load so upgraders keep held-diagonal
    /// movement instead of silently switching to discrete repeat. A repeat
    /// config that differs from the exact legacy seed is user-authored and
    /// is left alone.
    private mutating func migrateLegacyDPadPresetRepeatSeeds() {
        guard dpadPreset != .custom else { return }
        let legacySeed = RepeatMapping(enabled: true, interval: 0.05)
        for button in DPadPreset.buttons {
            guard var mapping = buttonMappings[button],
                  mapping.keyCode == dpadPreset.primaryKeyCode(for: button),
                  mapping.repeatMapping == legacySeed else { continue }
            mapping.repeatMapping?.enabled = false
            buttonMappings[button] = mapping
        }
    }

    /// Mutates `stringKeyedMappings` in place, rewriting the four schema-v2
    /// single-case quadrant keys to their v3 click/touch variants. The trigger
    /// hint comes from the legacy `touchpadRegionTriggerModes` map (key = old
    /// raw-value string, value = trigger mode). `.both` fans out the mapping
    /// to BOTH the click and touch variants so no data is lost.
    private static func rewriteV2QuadrantKeys(
        stringKeyedMappings: inout [String: KeyMapping],
        legacyTriggerModes: [String: TouchpadTriggerMode]
    ) {
        // Old v2 raw values → region. These cases were renamed in v3 so
        // `ControllerButton(rawValue:)` no longer recognizes them; the
        // rewrite has to be a hardcoded mapping table.
        let v2KeyToRegion: [String: TouchpadRegion] = [
            "touchpadRegionTopLeft": .topLeft,
            "touchpadRegionTopRight": .topRight,
            "touchpadRegionBottomLeft": .bottomLeft,
            "touchpadRegionBottomRight": .bottomRight
        ]
        for (oldKey, region) in v2KeyToRegion {
            guard let mapping = stringKeyedMappings.removeValue(forKey: oldKey) else { continue }
            let trigger = legacyTriggerModes[oldKey] ?? .both
            if trigger == .click || trigger == .both,
               let clickButton = ControllerButton.from(region: region, trigger: .click) {
                stringKeyedMappings[clickButton.rawValue] = mapping
            }
            if trigger == .touch || trigger == .both,
               let touchButton = ControllerButton.from(region: region, trigger: .touch) {
                stringKeyedMappings[touchButton.rawValue] = mapping
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(isDefault, forKey: .isDefault)
			try container.encodeIfPresent(icon, forKey: .icon)
			try container.encode(controllerPreviewLayout, forKey: .controllerPreviewLayout)
			try container.encodeIfPresent(pinnedControllerPreviewLayout, forKey: .pinnedControllerPreviewLayout)
			try container.encodeIfPresent(customControllerLayoutID, forKey: .customControllerLayoutID)
			try container.encode(createdAt, forKey: .createdAt)
        try container.encode(modifiedAt, forKey: .modifiedAt)

        // Encode button mappings as string-keyed dictionary
        let stringKeyedMappings = Dictionary(uniqueKeysWithValues: buttonMappings.map { ($0.key.rawValue, $0.value) })
        try container.encode(stringKeyedMappings, forKey: .buttonMappings)
        try container.encode(dpadPreset, forKey: .dpadPreset)
		try container.encode(dpadPresetWasExplicitlySelected, forKey: .dpadPresetWasExplicitlySelected)

        try container.encode(chordMappings, forKey: .chordMappings)
		try container.encode(sequenceMappings.filter { $0.layerID == nil }, forKey: .sequenceMappings)
		let scoped = sequenceMappings.enumerated().compactMap { index, mapping in
			mapping.layerID == nil ? nil : LayerSequence(index: index, mapping: mapping)
		}
		if !scoped.isEmpty { try container.encode(scoped, forKey: .layerSequences) }
        try container.encode(joystickSettings, forKey: .joystickSettings)
        try container.encode(dualSenseLEDSettings, forKey: .dualSenseLEDSettings)
        try container.encode(linkedApps, forKey: .linkedApps)
		try container.encode(appLayerBindings, forKey: .appLayerBindings)
        try container.encode(linkedControllers, forKey: .linkedControllers)
	try container.encodeIfPresent(inheritedOnScreenKeyboardProfileId, forKey: .inheritedOnScreenKeyboardProfileId)
        try container.encode(inputLatencyMode, forKey: .inputLatencyMode)
		if mappingOverlayMode != .off { try container.encode(mappingOverlayMode, forKey: .mappingOverlayMode) }
		if mappingOverlayPosition != .bottomLeft { try container.encode(mappingOverlayPosition, forKey: .mappingOverlayPosition) }
        try container.encode(macros, forKey: .macros)
        try container.encode(scripts, forKey: .scripts)
        try container.encode(onScreenKeyboardSettings, forKey: .onScreenKeyboardSettings)
        try container.encode(gestureMappings, forKey: .gestureMappings)
        try container.encode(layers, forKey: .layers)
        try container.encode(touchpadRegionMappings, forKey: .touchpadRegionMappings)
        // touchpadRegionTriggerModes is legacy (v2 only). The decoder consumes
        // it during the v2→v3 rewrite and leaves it empty, so encoding it as
        // an empty object would just emit dead JSON. Skip the field entirely.
        try container.encode(touchpadInputMode, forKey: .touchpadInputMode)
        try container.encode(commandWheelActions, forKey: .commandWheelActions)
        if !sharedMacroSnapshots.isEmpty {
            let stringKeyedSnapshots = Dictionary(uniqueKeysWithValues: sharedMacroSnapshots.map { ($0.key.uuidString, $0.value) })
            try container.encode(stringKeyedSnapshots, forKey: .sharedMacroSnapshots)
        }
    }
}

// MARK: - Oura Ring Motion Output

extension Profile {
	var ouraMotionOutputMode: OuraMotionOutputMode {
		guard joystickSettings.ouraMotion.motionOutputEnabled else { return .off }
		if let outputMode = joystickSettings.ouraMotion.outputMode,
		   ouraMotionOutputModeMatchesCurrentRouting(outputMode) {
			return outputMode
		}

		let mode = joystickSettings.inferredOuraMotionOutputMode
		guard mode == .custom else { return mode }
		return inferredCustomDirectionPresetOutputMode ?? .custom
	}

	mutating func reconcileOuraMotionOutputModeWithCurrentRouting() {
		guard joystickSettings.ouraMotion.motionOutputEnabled,
			  let outputMode = joystickSettings.ouraMotion.outputMode,
			  !ouraMotionOutputModeMatchesCurrentRouting(outputMode) else {
			return
		}

		let inferred = joystickSettings.inferredOuraMotionOutputMode
		joystickSettings.ouraMotion.outputMode = inferred == .custom
			? inferredCustomDirectionPresetOutputMode ?? .custom
			: inferred == .off ? nil : inferred
	}

	private var inferredCustomDirectionPresetOutputMode: OuraMotionOutputMode? {
		switch StickDirectionPreset.resolved(
			from: buttonMappings,
			side: joystickSettings.ouraMotion.targetStick
		) {
		case .some(.arrows):
			return .arrowKeys
		case .some(.wasd):
			return .wasdKeys
		case nil:
			return nil
		}
	}

	private func ouraMotionOutputModeMatchesCurrentRouting(_ mode: OuraMotionOutputMode) -> Bool {
		switch mode {
		case .arrowKeys:
			return ouraMotionUsesLeftCustomPreset(.arrows) ||
				   joystickSettings.ouraMotionOutputModeMatchesCurrentRouting(mode)
		case .wasdKeys:
			return ouraMotionUsesLeftCustomPreset(.wasd) ||
				   joystickSettings.ouraMotionOutputModeMatchesCurrentRouting(mode)
		case .mouse, .scroll, .custom, .dpad, .off:
			return joystickSettings.ouraMotionOutputModeMatchesCurrentRouting(mode)
		}
	}

	private func ouraMotionUsesLeftCustomPreset(_ preset: StickDirectionPreset) -> Bool {
		joystickSettings.ouraMotion.motionOutputEnabled &&
		joystickSettings.ouraMotion.targetStick == .left &&
		joystickSettings.leftStick.mode == .custom &&
		StickDirectionPreset.resolved(from: buttonMappings, side: .left) == preset
	}

	mutating func setOuraMotionOutputMode(_ mode: OuraMotionOutputMode) {
		joystickSettings.setOuraMotionOutputMode(mode)

		switch mode {
		case .arrowKeys:
			joystickSettings.leftStick.mode = .custom
			joystickSettings.leftStick.customDeadzone = joystickSettings.leftStick.mouseDeadzone
			StickDirectionPreset.arrows.apply(to: &buttonMappings, side: .left)
		case .wasdKeys:
			joystickSettings.leftStick.mode = .custom
			joystickSettings.leftStick.customDeadzone = joystickSettings.leftStick.mouseDeadzone
			StickDirectionPreset.wasd.apply(to: &buttonMappings, side: .left)
		case .custom:
			joystickSettings.leftStick.mode = .custom
		case .mouse, .scroll, .dpad, .off:
			break
		}
	}

	mutating func updateOuraMotionOutputModeIfNeeded(afterChanging button: ControllerButton) {
		guard joystickSettings.ouraMotion.targetStick == .left,
			  ControllerButton.joystickDirectionButtons(side: .left).contains(button),
			  joystickSettings.ouraMotion.outputMode == .arrowKeys ||
			  joystickSettings.ouraMotion.outputMode == .wasdKeys else {
			return
		}

		joystickSettings.leftStick.mode = .custom
		switch StickDirectionPreset.resolved(from: buttonMappings, side: .left) {
		case .some(.arrows):
			joystickSettings.ouraMotion.outputMode = .arrowKeys
		case .some(.wasd):
			joystickSettings.ouraMotion.outputMode = .wasdKeys
		case nil:
			joystickSettings.ouraMotion.outputMode = .custom
		}
	}
}

// MARK: - Custom Equatable (excludes timestamps)

extension Profile {
    private mutating func migrateLegacyStickKeyModes() {
        migrateLegacyStickKeyMode(side: .left)
        migrateLegacyStickKeyMode(side: .right)
    }

    private mutating func migrateLegacyStickKeyMode(side: JoystickSide) {
        let mode = joystickSettings.stick(side).mode

        guard mode == .wasdKeys || mode == .arrowKeys else { return }

        switch side {
        case .left:
            joystickSettings.leftStick.mode = .custom
            joystickSettings.leftStick.customDeadzone = joystickSettings.leftStick.mouseDeadzone
        case .right:
            joystickSettings.rightStick.mode = .custom
            joystickSettings.rightStick.customDeadzone = joystickSettings.rightStick.scrollDeadzone
        }

        let preset: StickDirectionPreset = mode == .wasdKeys ? .wasd : .arrows

        for direction in StickDirectionPreset.directions {
            let button = ControllerButton.joystickDirectionButton(side: side, direction: direction)
            guard let keyCode = preset.primaryKeyCode(for: direction) else { continue }
            guard shouldSeedLegacyStickMapping(for: button) else { continue }
            buttonMappings[button] = legacyStickKeyMapping(keyCode: keyCode)
        }
    }

    private func shouldSeedLegacyStickMapping(for button: ControllerButton) -> Bool {
        guard let existing = buttonMappings[button] else { return true }
        return existing.isEmpty &&
               (existing.longHoldMapping?.isEmpty ?? true) &&
               (existing.doubleTapMapping?.isEmpty ?? true) &&
               (existing.releaseMapping?.isEmpty ?? true) &&
               !(existing.repeatMapping?.enabled ?? false) &&
               !existing.holdRepeatEnabled &&
               existing.hapticStyle == nil
    }

    private func legacyStickKeyMapping(keyCode: CGKeyCode) -> KeyMapping {
        KeyMapping(
            keyCode: keyCode,
            isHoldModifier: true,
            holdRepeatEnabled: true,
            holdRepeatInterval: 0.05
        )
    }

	mutating func selectDPadPreset(_ preset: DPadPreset) {
		if preset != .custom {
			preset.apply(to: &buttonMappings)
		}
		dpadPreset = preset
		dpadPresetWasExplicitlySelected = preset != .custom
	}

	/// Keeps preset provenance only while its four primary actions still match.
	/// Repeat timing, haptics, and alternate actions do not change which preset
	/// the user explicitly selected.
	mutating func reconcileDPadPreset() {
		guard dpadPresetWasExplicitlySelected,
			  dpadPreset != .custom,
			  DPadPreset.resolved(from: buttonMappings) == dpadPreset else {
			dpadPreset = .custom
			dpadPresetWasExplicitlySelected = false
			return
		}
	}

    /// Display name for a macro reference: profile macros first, then the
    /// embedded shared-library snapshot. Snapshots re-sync on every profile
    /// save, so the name tracks the live library macro closely.
    func macroDisplayName(for macroId: UUID) -> String? {
        if let profileMacro = macros.first(where: { $0.id == macroId }) {
            return profileMacro.name
        }
        return sharedMacroSnapshots[macroId]?.name
    }

    static func == (lhs: Profile, rhs: Profile) -> Bool {
        lhs.id == rhs.id &&
        lhs.name == rhs.name &&
			lhs.isDefault == rhs.isDefault &&
			lhs.icon == rhs.icon &&
			lhs.controllerPreviewLayout == rhs.controllerPreviewLayout &&
			lhs.pinnedControllerPreviewLayout == rhs.pinnedControllerPreviewLayout &&
			lhs.customControllerLayoutID == rhs.customControllerLayoutID &&
			lhs.buttonMappings == rhs.buttonMappings &&
		lhs.dpadPreset == rhs.dpadPreset &&
		lhs.dpadPresetWasExplicitlySelected == rhs.dpadPresetWasExplicitlySelected &&
        lhs.chordMappings == rhs.chordMappings &&
        lhs.sequenceMappings == rhs.sequenceMappings &&
        lhs.joystickSettings == rhs.joystickSettings &&
        lhs.dualSenseLEDSettings == rhs.dualSenseLEDSettings &&
        lhs.linkedApps == rhs.linkedApps &&
		lhs.appLayerBindings == rhs.appLayerBindings &&
        lhs.linkedControllers == rhs.linkedControllers &&
	lhs.inheritedOnScreenKeyboardProfileId == rhs.inheritedOnScreenKeyboardProfileId &&
        lhs.inputLatencyMode == rhs.inputLatencyMode &&
		lhs.mappingOverlayMode == rhs.mappingOverlayMode &&
		lhs.mappingOverlayPosition == rhs.mappingOverlayPosition &&
        lhs.macros == rhs.macros &&
        lhs.scripts == rhs.scripts &&
        lhs.onScreenKeyboardSettings == rhs.onScreenKeyboardSettings &&
        lhs.gestureMappings == rhs.gestureMappings &&
        lhs.layers == rhs.layers &&
        lhs.touchpadInputMode == rhs.touchpadInputMode &&
        lhs.commandWheelActions == rhs.commandWheelActions &&
        lhs.sharedMacroSnapshots == rhs.sharedMacroSnapshots
    }
}

enum MappingOverlayMode: String, Codable {
	case off, activeLayer, cheatSheet
}
