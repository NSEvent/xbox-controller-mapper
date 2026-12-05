import SwiftUI

/// Top-down Cyborg after Azeron's product photos: four fanned finger towers
/// with their key caps, the palm rest in front of them, and the thumb arm with
/// the stick housing and thumb paddle. Each key shows the numbered button the
/// calibration placed on it; uncalibrated keys are drawn dashed and inert.
struct AzeronCyborgMinimapView: View {
	static let previewSize = AzeronCyborgLayout.canvasSize

	@ObservedObject var calibration: AzeronCyborgCalibration
	let pressedButtons: Set<ControllerButton>
	var stick: CGPoint = .zero
	var selectedButton: ControllerButton? = nil
	var swapSourceButton: ControllerButton? = nil
	/// Calibration target, drawn with a pulsing orange outline.
	var highlightedKeyID: String? = nil
	var onButtonTap: (ControllerButton) -> Void = { _ in }
	var onButtonHover: (ControllerButton, Bool) -> Void = { _, _ in }
	var onSwapRequest: ((ControllerButton, ControllerButton) -> Void)?

	private var leftHanded: Bool { calibration.isLeftHanded }

	var body: some View {
		ZStack(alignment: .topLeading) {
			// The body is drawn once for the right hand and flipped; keys are
			// placed per hand so their numbers never read mirrored.
			AzeronCyborgBodyView()
				.scaleEffect(x: leftHanded ? -1 : 1, y: 1)
				.allowsHitTesting(false)
			hatChevrons
			ForEach(AzeronCyborgLayout.keys) { key in
				keyView(key)
			}
		}
		.frame(width: Self.previewSize.width, height: Self.previewSize.height, alignment: .topLeading)
	}

	/// The stick's 4-way (hat) mode, as chevrons on the housing rim.
	private var hatChevrons: some View {
		let center = AzeronCyborgLayout.mirrored(AzeronCyborgLayout.stickCenter, leftHanded: leftHanded)
		let reach = AzeronCyborgLayout.stickHousingRadius - 8
		let directions: [(ControllerButton, String, CGFloat, CGFloat)] = [
			(.dpadUp, "chevron.up", 0, -reach),
			(.dpadDown, "chevron.down", 0, reach),
			(.dpadLeft, "chevron.left", -reach, 0),
			(.dpadRight, "chevron.right", reach, 0),
		]
		return ZStack(alignment: .topLeading) {
			ForEach(directions, id: \.0) { button, symbol, dx, dy in
				let active = pressedButtons.contains(button) || selectedButton == button
				Image(systemName: symbol)
					.font(.system(size: 8, weight: .heavy))
					.foregroundStyle(active ? Color.accentColor : Color.white.opacity(0.45))
					.frame(width: 14, height: 14)
					.contentShape(Rectangle())
					.controllerAnchor(button, role: .controller)
					.onTapGesture { onButtonTap(button) }
					.onHover { onButtonHover(button, $0) }
					.swappable(button, onSwap: onSwapRequest)
					.position(x: center.x + dx, y: center.y + dy)
			}
		}
	}

	@ViewBuilder
	private func keyView(_ key: AzeronCyborgKey) -> some View {
		let button = calibration.button(for: key)
		let isStickPress = key.id == "thumb.stickPress"
		let travel: CGFloat = isStickPress ? 7 : 0
		let center = AzeronCyborgLayout.center(of: key, leftHanded: leftHanded)
		let position = CGPoint(x: center.x + stick.x * travel, y: center.y - stick.y * travel)
		let face = AzeronKeyFace(
			key: key,
			button: button,
			isPressed: button.map(pressedButtons.contains) ?? false,
			isSelected: button != nil && button == selectedButton,
			isSwapSource: button != nil && button == swapSourceButton,
			isHighlighted: highlightedKeyID == key.id
		)
		.rotationEffect(.degrees(AzeronCyborgLayout.angle(of: key, leftHanded: leftHanded)))
		if let button {
			face
				.controllerAnchor(button, role: .controller)
				.onTapGesture { onButtonTap(button) }
				.onHover { onButtonHover(button, $0) }
				.swappable(button, onSwap: onSwapRequest)
				.position(position)
		} else {
			face
				.help("\(key.displayName): not calibrated")
				.position(position)
		}
	}
}

// MARK: - Body

private enum CyborgPalette {
	static let frame = LinearGradient(colors: [Color(white: 0.24), Color(white: 0.13)], startPoint: .top, endPoint: .bottom)
	static let palm = LinearGradient(colors: [Color(white: 0.2), Color(white: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing)
	static let edge = Color.white.opacity(0.08)
}

/// The keypad without its keys, for a right hand.
private struct AzeronCyborgBodyView: View {
	var body: some View {
		ZStack(alignment: .topLeading) {
			thumbArm
			ForEach(AzeronCyborgLayout.towers, id: \.finger) { tower in
				towerBody(tower)
			}
			palmRest
			stickHousing
		}
		.frame(width: AzeronCyborgLayout.canvasSize.width, height: AzeronCyborgLayout.canvasSize.height, alignment: .topLeading)
	}

	private var thumbArm: some View {
		Path { path in
			path.move(to: AzeronCyborgLayout.thumbArmStart)
			path.addLine(to: AzeronCyborgLayout.thumbArmEnd)
		}
		.stroke(Color(white: 0.15), style: StrokeStyle(lineWidth: 20, lineCap: .round))
		.overlay(
			Path { path in
				path.move(to: AzeronCyborgLayout.thumbArmStart)
				path.addLine(to: AzeronCyborgLayout.thumbArmEnd)
			}
			.stroke(Color.white.opacity(0.06), style: StrokeStyle(lineWidth: 2, lineCap: .round))
		)
	}

	/// A finger post from the palm out to its tip, with a knuckle joint.
	private func towerBody(_ tower: AzeronCyborgLayout.Tower) -> some View {
		let length = tower.length + 6
		let center = AzeronCyborgLayout.point(on: tower, along: length / 2 - 6, across: 0)
		return ZStack {
			RoundedRectangle(cornerRadius: 17, style: .continuous)
				.fill(CyborgPalette.frame)
				.overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(CyborgPalette.edge))
			// Joint between the fingertip segment and the post.
			Capsule()
				.fill(Color.black.opacity(0.35))
				.frame(width: AzeronCyborgLayout.Tower.width - 10, height: 3)
				.offset(y: -length / 2 + 66)
		}
		.frame(width: AzeronCyborgLayout.Tower.width, height: length)
		.shadow(color: .black.opacity(0.45), radius: 4, y: 3)
		.rotationEffect(.degrees(tower.angle))
		.position(center)
	}

	private var palmRest: some View {
		AzeronPalmRestShape()
			.fill(CyborgPalette.palm)
			.overlay(AzeronPalmRestShape().stroke(CyborgPalette.edge, lineWidth: 1))
			.overlay(
				// Soft sheen where the palm sits.
				Ellipse()
					.fill(RadialGradient(colors: [Color.white.opacity(0.09), .clear], center: .center, startRadius: 0, endRadius: 70))
					.frame(width: 150, height: 80)
					.position(x: 232, y: 244)
			)
			.shadow(color: .black.opacity(0.5), radius: 10, y: 6)
	}

	private var stickHousing: some View {
		let radius = AzeronCyborgLayout.stickHousingRadius
		return ZStack {
			Circle()
				.fill(RadialGradient(colors: [Color(white: 0.2), Color(white: 0.1)], center: .topLeading, startRadius: 4, endRadius: radius * 2))
				.overlay(Circle().stroke(CyborgPalette.edge))
			// Knurled ring around the stick well.
			Circle()
				.stroke(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 2, dash: [1.5, 2.5]))
				.padding(9)
			Circle()
				.fill(Color.black.opacity(0.55))
				.padding(13)
		}
		.frame(width: radius * 2, height: radius * 2)
		.shadow(color: .black.opacity(0.5), radius: 6, y: 4)
		.position(AzeronCyborgLayout.stickCenter)
	}
}

/// Rounded shield of the palm rest: broad under the knuckles, narrowing to
/// the wrist, like the Cyborg's sculpted rest seen from above.
private struct AzeronPalmRestShape: Shape {
	func path(in rect: CGRect) -> Path {
		var path = Path()
		path.move(to: CGPoint(x: 122, y: 200))
		path.addCurve(to: CGPoint(x: 330, y: 196), control1: CGPoint(x: 170, y: 166), control2: CGPoint(x: 286, y: 164))
		path.addCurve(to: CGPoint(x: 300, y: 300), control1: CGPoint(x: 352, y: 222), control2: CGPoint(x: 340, y: 276))
		path.addCurve(to: CGPoint(x: 166, y: 304), control1: CGPoint(x: 262, y: 322), control2: CGPoint(x: 204, y: 322))
		path.addCurve(to: CGPoint(x: 122, y: 200), control1: CGPoint(x: 126, y: 286), control2: CGPoint(x: 104, y: 236))
		path.closeSubpath()
		return path
	}
}

// MARK: - Keys

private struct AzeronKeyFace: View {
	let key: AzeronCyborgKey
	let button: ControllerButton?
	let isPressed: Bool
	let isSelected: Bool
	let isSwapSource: Bool
	let isHighlighted: Bool

	@State private var pulse = false

	var body: some View {
		let active = isPressed || isSelected
		let shape = Self.shape(for: key.shape)
		ZStack {
			shape.fill(fill(active: active))
			// Top-lit bevel so caps read as raised.
			shape.stroke(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.02)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
				.opacity(button == nil ? 0 : 1)
			if button == nil {
				shape.stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
			}
			if let number = button?.hidButtonNumber {
				Text("\(number)")
					.font(.system(size: key.size.width < 16 ? 8 : 9.5, weight: .bold, design: .rounded))
					.foregroundStyle(Color.white.opacity(active ? 1 : 0.85))
					.minimumScaleFactor(0.7)
			}
			shape.stroke(Color.orange, lineWidth: 2.5).opacity(isSwapSource ? 1 : 0)
			if isHighlighted {
				shape.stroke(Color.orange, lineWidth: 2.5)
					.scaleEffect(pulse ? 1.35 : 1.05)
					.opacity(pulse ? 0.25 : 1)
					.onAppear {
						withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
					}
			}
		}
		.frame(width: key.size.width, height: key.size.height)
		.shadow(color: .black.opacity(0.4), radius: 1.5, y: 1)
		.scaleEffect(isPressed ? 0.88 : 1)
		.contentShape(shape)
		.animation(.spring(response: 0.2, dampingFraction: 0.65), value: isPressed)
	}

	private static func shape(for shape: AzeronCyborgKey.Shape) -> AnyShape {
		switch shape {
		case .cap: return AnyShape(UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 12, style: .continuous))
		case .pad, .paddle: return AnyShape(Capsule(style: .continuous))
		case .hook: return AnyShape(UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 8, bottomTrailingRadius: 8, topTrailingRadius: 4, style: .continuous))
		case .block: return AnyShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
		case .round: return AnyShape(Circle())
		}
	}

	private func fill(active: Bool) -> AnyShapeStyle {
		if active { return AnyShapeStyle(Color.accentColor) }
		if isHighlighted { return AnyShapeStyle(Color.orange.opacity(0.35)) }
		if button == nil { return AnyShapeStyle(Color(white: 0.17)) }
		let top: Double = key.shape == .cap ? 0.42 : 0.36
		return AnyShapeStyle(LinearGradient(colors: [Color(white: top), Color(white: top - 0.12)], startPoint: .top, endPoint: .bottom))
	}
}
