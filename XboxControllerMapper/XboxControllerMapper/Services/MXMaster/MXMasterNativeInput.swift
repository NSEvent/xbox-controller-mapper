import CoreGraphics
import Foundation

/// The mouse's own behavior for diverted buttons with nothing mapped, posted
/// as the click macOS would have seen: wheel click is the center button,
/// back / forward are buttons 4 and 5. Gesture has no native action without
/// Logi Options+; mode shift is a device-side ratchet toggle the session
/// performs over HID++.
nonisolated enum MXMasterNativeInput {
	static func mouseButton(for button: ControllerButton) -> CGMouseButton? {
		switch button {
		case .mxMasterMiddle: return .center
		case .mxMasterBack: return CGMouseButton(rawValue: 3)
		case .mxMasterForward: return CGMouseButton(rawValue: 4)
		default: return nil
		}
	}

	static func postMouseButton(for button: ControllerButton, down: Bool) {
		guard let mouseButton = mouseButton(for: button) else { return }
		let location = CGEvent(source: nil)?.location ?? .zero
		guard let event = CGEvent(
			mouseEventSource: nil,
			mouseType: down ? .otherMouseDown : .otherMouseUp,
			mouseCursorPosition: location,
			mouseButton: mouseButton
		) else { return }
		event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(mouseButton.rawValue))
		event.post(tap: .cghidEventTap)
	}
}
