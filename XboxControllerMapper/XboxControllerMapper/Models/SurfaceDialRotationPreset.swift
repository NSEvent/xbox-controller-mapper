import CoreGraphics
import Foundation

/// Quick preset for the Surface Dial's two rotation directions, like
/// `DPadPreset` for the D-pad. Derived from the mappings rather than stored:
/// a profile shows a preset exactly while both directions still match it.
enum SurfaceDialRotationPreset: String, CaseIterable, Identifiable {
	case scroll
	case scrollReversed
	case zoom
	case zoomReversed
	case volume
	case brightness
	case custom

	var id: String { rawValue }

	/// The presets offered in the picker (everything but `.custom`).
	static let selectable: [SurfaceDialRotationPreset] = allCases.filter { $0 != .custom }

	var displayName: String {
		switch self {
		case .scroll: return "Scroll"
		case .scrollReversed: return "Scroll (Reversed)"
		case .zoom: return "Zoom"
		case .zoomReversed: return "Zoom (Reversed)"
		case .volume: return "Volume"
		case .brightness: return "Brightness"
		case .custom: return "Custom"
		}
	}

	var shortLabel: String {
		switch self {
		case .scroll: return "Scroll"
		case .scrollReversed: return "Scroll ⇅"
		case .zoom: return "Zoom"
		case .zoomReversed: return "Zoom ⇅"
		case .volume: return "Volume"
		case .brightness: return "Brightness"
		case .custom: return "Custom"
		}
	}

	/// What clockwise does; counterclockwise does the opposite.
	var detail: String {
		switch self {
		case .scroll: return "Clockwise scrolls down"
		case .scrollReversed: return "Clockwise scrolls up"
		case .zoom: return "Clockwise zooms in (⌘=)"
		case .zoomReversed: return "Clockwise zooms out (⌘−)"
		case .volume: return "Clockwise turns volume up"
		case .brightness: return "Clockwise brightens the display"
		case .custom: return "Your own rotation mappings"
		}
	}

	static let buttons: [ControllerButton] = [.surfaceDialRotateClockwise, .surfaceDialRotateCounterclockwise]

	/// The key code and modifiers for one direction, or nil for `.custom`.
	func action(for button: ControllerButton) -> (keyCode: CGKeyCode, modifiers: ModifierFlags)? {
		let clockwise: Bool
		switch button {
		case .surfaceDialRotateClockwise: clockwise = true
		case .surfaceDialRotateCounterclockwise: clockwise = false
		default: return nil
		}
		let command = ModifierFlags(command: true, option: false, shift: false, control: false)
		switch self {
		case .scroll:
			return (clockwise ? KeyCodeMapping.scrollDown : KeyCodeMapping.scrollUp, ModifierFlags())
		case .scrollReversed:
			return (clockwise ? KeyCodeMapping.scrollUp : KeyCodeMapping.scrollDown, ModifierFlags())
		case .zoom:
			return (clockwise ? KeyCodeMapping.equal : KeyCodeMapping.minus, command)
		case .zoomReversed:
			return (clockwise ? KeyCodeMapping.minus : KeyCodeMapping.equal, command)
		case .volume:
			return (clockwise ? KeyCodeMapping.volumeUp : KeyCodeMapping.volumeDown, ModifierFlags())
		case .brightness:
			return (clockwise ? KeyCodeMapping.brightnessUp : KeyCodeMapping.brightnessDown, ModifierFlags())
		case .custom:
			return nil
		}
	}

	/// Replaces both rotation mappings with this preset's plain actions.
	func apply(to mappings: inout [ControllerButton: KeyMapping]) {
		for button in Self.buttons {
			guard let action = action(for: button) else { continue }
			mappings[button] = KeyMapping(keyCode: action.keyCode, modifiers: action.modifiers)
		}
	}

	static func resolved(from mappings: [ControllerButton: KeyMapping]) -> SurfaceDialRotationPreset {
		selectable.first { matches($0, mappings: mappings) } ?? .custom
	}

	private static func matches(_ preset: SurfaceDialRotationPreset, mappings: [ControllerButton: KeyMapping]) -> Bool {
		buttons.allSatisfy { button in
			guard let expected = preset.action(for: button), let mapping = mappings[button] else { return false }
			return mapping.keyCode == expected.keyCode
				&& mapping.modifiers == expected.modifiers
				&& mapping.macroId == nil
				&& mapping.scriptId == nil
				&& mapping.systemCommand == nil
				&& mapping.midiControlChange == nil
				&& !mapping.isHoldModifier
		}
	}
}

/// Global Surface Dial device settings (UserDefaults), read live by the HID
/// session on every detent.
nonisolated enum SurfaceDialSettings {
	/// Haptic click on every rotation step. Defaults to on.
	static var hapticDetentsEnabled: Bool {
		get { UserDefaults.standard.object(forKey: Config.surfaceDialHapticDetentsKey) as? Bool ?? true }
		set { UserDefaults.standard.set(newValue, forKey: Config.surfaceDialHapticDetentsKey) }
	}
}
