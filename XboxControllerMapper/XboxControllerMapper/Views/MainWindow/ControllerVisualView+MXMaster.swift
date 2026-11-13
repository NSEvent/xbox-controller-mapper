import SwiftUI

extension ControllerVisualView {
	var mxMasterLayout: some View {
		HStack(alignment: .center, spacing: 38) {
			VStack(alignment: .trailing, spacing: 16) {
				// Each column lists its side of the mouse front to back, so
				// connectors fan out without crossing.
				referenceGroup(title: "Click", buttons: [.mxMasterLeftClick])
				referenceGroup(title: "Thumb Wheel", buttons: [.mxMasterThumbWheelLeft, .mxMasterThumbWheelRight])
				referenceGroup(title: "Side", buttons: [.mxMasterForward, .mxMasterBack, .mxMasterGesture])
			}
			.frame(width: 250)

			VStack(spacing: 12) {
				layerScopeChip(nameMaxWidth: 120)

				MXMasterMinimapView(
					pressedButtons: Set(ControllerButton.mxMasterButtons.filter(isPressed)),
					selectedButton: selectedButton,
					swapSourceButton: swapFirstButton,
					onButtonTap: onButtonTap,
					onButtonHover: handleButtonHover,
					onSwapRequest: performSwap
				)
				.accessibilityHidden(true)

				Text("MX MASTER 3")
					.font(.system(size: 9, weight: .heavy, design: .rounded))
					.tracking(1.2)
					.foregroundStyle(.secondary)
			}
			.frame(width: MXMasterMinimapView.previewSize.width)

			VStack(alignment: .leading, spacing: 16) {
				referenceGroup(title: "Click", buttons: [.mxMasterRightClick])
				referenceGroup(title: "Wheel", buttons: [.mxMasterWheelUp, .mxMasterWheelDown, .mxMasterMiddle])
				referenceGroup(title: "Top", buttons: [.mxMasterModeShift])
			}
			.frame(width: 250)
		}
		.padding(28)
	}
}

/// Top-down MX Master 3 drawn like a product shot (`MXMasterArtwork`), with
/// each mappable control laid over its part of the drawing. A control tints
/// with the accent color while pressed or selected.
struct MXMasterMinimapView: View {
	static let previewSize = CGSize(width: 240, height: 300)

	let pressedButtons: Set<ControllerButton>
	var selectedButton: ControllerButton? = nil
	var swapSourceButton: ControllerButton? = nil
	var onButtonTap: (ControllerButton) -> Void = { _ in }
	var onButtonHover: (ControllerButton, Bool) -> Void = { _, _ in }
	var onSwapRequest: ((ControllerButton, ControllerButton) -> Void)?

	/// Each mappable control's frame in preview coordinates.
	static func frame(for button: ControllerButton) -> CGRect {
		MXMasterGeometry.outline(for: button).boundingRect
	}

	var body: some View {
		ZStack {
			MXMasterArtwork()
			ForEach(ControllerButton.mxMasterButtons, id: \.self) { button in
				control(button)
			}
		}
		.frame(width: Self.previewSize.width, height: Self.previewSize.height)
	}

	private func control(_ button: ControllerButton) -> some View {
		let frame = Self.frame(for: button)
		let pressed = pressedButtons.contains(button)
		let active = pressed || selectedButton == button
		let shape = MXMasterPathShape(
			path: MXMasterGeometry.outline(for: button).offsetBy(dx: -frame.minX, dy: -frame.minY)
		)

		return ZStack {
			shape.fill(Color.accentColor.opacity(active ? (pressed ? 0.85 : 0.65) : 0))
			if let glyph = glyph(for: button) {
				Image(systemName: glyph)
					.font(.system(size: 6.5, weight: .heavy))
					.foregroundStyle(active ? Color.white : glyphColor(for: button))
			}
		}
		.frame(width: frame.width, height: frame.height)
		.overlay(shape.stroke(Color.orange, lineWidth: 2.5).opacity(swapSourceButton == button ? 1 : 0))
		.contentShape(shape)
		.controllerAnchor(button, role: .controller, attachment: Self.connectorAttachment(for: button))
		.onTapGesture { onButtonTap(button) }
		.onHover { hovering in onButtonHover(button, hovering) }
		.swappable(button, onSwap: onSwapRequest)
		.position(x: frame.midX, y: frame.midY)
		.animation(.easeOut(duration: 0.12), value: active)
	}

	/// Connectors meet each control on the side facing its label. The thumb
	/// wheel halves sit side by side, so their lines land on each half's
	/// glyph at staggered heights instead of sharing the outer edge.
	static func connectorAttachment(for button: ControllerButton) -> ConnectorAttachment {
		switch button {
		case .mxMasterThumbWheelLeft: return .point(UnitPoint(x: 0.5, y: 0.38))
		case .mxMasterThumbWheelRight: return .point(UnitPoint(x: 0.5, y: 0.62))
		default: return .horizontalEdge
		}
	}

	/// Etched dark on steel, faint light on plastic.
	private func glyphColor(for button: ControllerButton) -> Color {
		switch button {
		case .mxMasterWheelUp, .mxMasterWheelDown, .mxMasterThumbWheelLeft, .mxMasterThumbWheelRight:
			return Color.black.opacity(0.55)
		default:
			return Color.white.opacity(0.35)
		}
	}

	private func glyph(for button: ControllerButton) -> String? {
		switch button {
		case .mxMasterWheelUp: return "chevron.up"
		case .mxMasterWheelDown: return "chevron.down"
		case .mxMasterThumbWheelLeft: return "chevron.left"
		case .mxMasterThumbWheelRight: return "chevron.right"
		case .mxMasterBack: return "arrowshape.backward"
		case .mxMasterForward: return "arrowshape.forward"
		case .mxMasterGesture: return "arrow.up.and.down.and.arrow.left.and.right"
		default: return nil
		}
	}
}
