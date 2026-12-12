import SwiftUI

extension ControllerVisualView {
	var miniKeypadLayout: some View {
		HStack(alignment: .center, spacing: 38) {
			VStack(alignment: .trailing, spacing: 16) {
				referenceGroup(title: "Left", buttons: [.miniKeypadLeft])
			}
			.frame(width: 250)

			VStack(spacing: 12) {
				layerScopeChip(nameMaxWidth: 120)

				MiniKeypadMinimapView(
					pressedButtons: Set(ControllerButton.miniKeypadButtons.filter(isPressed)),
					selectedButton: selectedButton,
					swapSourceButton: swapFirstButton,
					onButtonTap: onButtonTap,
					onButtonHover: handleButtonHover,
					onSwapRequest: performSwap
				)
				.accessibilityHidden(true)

				referenceGroup(title: "Middle", buttons: [.miniKeypadMiddle])
					.frame(width: 250)

				Text("PCSENSOR 3-KEY")
					.font(.system(size: 9, weight: .heavy, design: .rounded))
					.tracking(1.2)
					.foregroundStyle(.secondary)
			}
			.frame(width: MiniKeypadMinimapView.previewSize.width)

			VStack(alignment: .leading, spacing: 16) {
				referenceGroup(title: "Right", buttons: [.miniKeypadRight])
			}
			.frame(width: 250)
		}
		.padding(28)
	}
}

/// Front elevation of the PCsensor MK321U, following the product photos
/// cited in `docs/internal/controller-references/README.md`: a
/// matte black slab with rounded ends, three black sculpted keycaps rising
/// from square wells where the RGB glow and white switch housings show, and
/// a recessed front panel holding the OFF/ON switch, USB-C port and CONNECT
/// button.
///
/// Geometry is projected from the published 75 × 37 × 28 mm dimensions
/// (keys on a 19.5 mm pitch, 13 mm body, caps 15 mm above it) for a camera
/// 22° above the front edge, so the proportions are measured rather than
/// guessed; see `MiniKeypadGeometry`.
struct MiniKeypadMinimapView: View {
	static let previewSize = CGSize(width: 300, height: 140)

	let pressedButtons: Set<ControllerButton>
	var selectedButton: ControllerButton? = nil
	var swapSourceButton: ControllerButton? = nil
	var onButtonTap: (ControllerButton) -> Void = { _ in }
	var onButtonHover: (ControllerButton, Bool) -> Void = { _, _ in }
	var onSwapRequest: ((ControllerButton, ControllerButton) -> Void)?

	private typealias G = MiniKeypadGeometry

	var body: some View {
		ZStack(alignment: .topLeading) {
			bodyShell
			ForEach(ControllerButton.miniKeypadButtons, id: \.self) { button in
				well(button)
			}
			ForEach(ControllerButton.miniKeypadButtons, id: \.self) { button in
				key(button)
			}
		}
		.frame(width: Self.previewSize.width, height: Self.previewSize.height, alignment: .topLeading)
	}

	// MARK: Body

	private var bodyShell: some View {
		let corner = CGSize(width: G.cornerX, height: G.cornerY)
		return ZStack(alignment: .topLeading) {
			// Whole silhouette in the front-face shade; the top face covers
			// all but the front band and the rounded ends' lower curves.
			RoundedRectangle(cornerSize: corner, style: .continuous)
				.fill(LinearGradient(colors: [Color(white: 0.09), Color(white: 0.03)], startPoint: .top, endPoint: .bottom))
				.frame(width: G.bodyWidth, height: G.topDepth + G.frontHeight)
				.shadow(color: .black.opacity(0.4), radius: 8, x: 0, y: 6)
			RoundedRectangle(cornerSize: corner, style: .continuous)
				.fill(LinearGradient(colors: [Color(white: 0.13), Color(white: 0.17)], startPoint: .top, endPoint: .bottom))
				.overlay(
					RoundedRectangle(cornerSize: corner, style: .continuous)
						.stroke(Color.white.opacity(0.12), lineWidth: 0.8)
				)
				.frame(width: G.bodyWidth, height: G.topDepth)
			frontPanel
				.offset(x: G.panelMinX - G.bodyMinX, y: G.topDepth + 2)
		}
		.offset(x: G.bodyMinX, y: G.bodyMinY)
		.allowsHitTesting(false)
	}

	/// The recessed panel: OFF/ON slide switch, USB-C port, CONNECT button.
	private var frontPanel: some View {
		let height = G.frontHeight - 6
		return ZStack {
			RoundedRectangle(cornerRadius: 3, style: .continuous)
				.fill(Color(white: 0.02))
				.overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.6))
			HStack(spacing: 0) {
				// Slide switch with its nub in the ON (right) position.
				RoundedRectangle(cornerRadius: 1.2)
					.fill(Color.black)
					.overlay(alignment: .trailing) {
						RoundedRectangle(cornerRadius: 0.8).fill(Color(white: 0.32)).frame(width: 3.5).padding(1)
					}
					.overlay(RoundedRectangle(cornerRadius: 1.2).stroke(Color.white.opacity(0.18), lineWidth: 0.5))
					.frame(width: 8, height: 5)
					.frame(maxWidth: .infinity)
				Capsule()
					.fill(Color.black)
					.overlay(Capsule().inset(by: 1.6).fill(Color(white: 0.2)).padding(.horizontal, 1.5))
					.overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 0.7))
					.frame(width: 23, height: 7.5)
					.frame(maxWidth: .infinity)
				Circle()
					.fill(Color(white: 0.06))
					.overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 0.6))
					.frame(width: 5.5, height: 5.5)
					.frame(maxWidth: .infinity)
			}
		}
		.frame(width: G.panelWidth, height: height)
	}

	// MARK: Keys

	/// The glowing well around a switch: RGB light with the white housing
	/// showing below the keycap's front edge.
	private func well(_ button: ControllerButton) -> some View {
		let rect = G.wellRect(for: button)
		let pressed = pressedButtons.contains(button)
		let glow = pressed ? Color.accentColor : G.glowColor
		return ZStack(alignment: .bottom) {
			RoundedRectangle(cornerRadius: 3, style: .continuous)
				.fill(glow.opacity(pressed ? 0.95 : 0.75))
			// Switch housing, lit from inside.
			Rectangle()
				.fill(LinearGradient(colors: [Color.white.opacity(0.85), glow.opacity(0.6)], startPoint: .bottom, endPoint: .top))
				.frame(width: rect.width - 16, height: G.housingHeight + 3)
				.padding(.bottom, 2)
		}
		.frame(width: rect.width, height: rect.height)
		.shadow(color: glow.opacity(pressed ? 0.9 : 0.55), radius: pressed ? 7 : 4)
		.position(x: rect.midX, y: rect.midY)
		.allowsHitTesting(false)
		.animation(.easeOut(duration: 0.12), value: pressed)
	}

	private func key(_ button: ControllerButton) -> some View {
		let pressed = pressedButtons.contains(button)
		let active = pressed || selectedButton == button
		let box = G.keyBox(for: button)
		let silhouette = MiniKeypadKeycapShape(part: .silhouette)
		let tint = Color.accentColor

		return ZStack {
			// Opaque base so the tinted (pressed/selected) faces never show the
			// glowing well through the cap.
			silhouette.fill(Color(white: 0.06))
			MiniKeypadKeycapShape(part: .leftSide)
				.fill(active ? tint.opacity(0.55) : Color(white: 0.1))
			MiniKeypadKeycapShape(part: .rightSide)
				.fill(active ? tint.opacity(0.5) : Color(white: 0.05))
			MiniKeypadKeycapShape(part: .front)
				.fill(LinearGradient(
					colors: active ? [tint.opacity(0.8), tint.opacity(0.65)] : [Color(white: 0.16), Color(white: 0.09)],
					startPoint: .top, endPoint: .bottom
				))
			// The top's shallow cylindrical dish: darker at the back, catching
			// light toward the front edge.
			MiniKeypadKeycapShape(part: .top)
				.fill(LinearGradient(
					colors: active ? [tint.opacity(0.9), tint] : [Color(white: 0.17), Color(white: 0.24)],
					startPoint: .top, endPoint: .bottom
				))
			silhouette.stroke(Color.white.opacity(active ? 0.35 : 0.1), lineWidth: 0.7)
		}
		.frame(width: box.width, height: box.height)
		.overlay(silhouette.stroke(Color.orange, lineWidth: 3).opacity(swapSourceButton == button ? 1 : 0))
		.contentShape(silhouette)
		.controllerAnchor(button, role: .controller)
		.onTapGesture { onButtonTap(button) }
		.onHover { hovering in onButtonHover(button, hovering) }
		.swappable(button, onSwap: onSwapRequest)
		.position(x: box.midX, y: box.midY + (pressed ? G.pressTravel : 0))
		.animation(.spring(response: 0.18, dampingFraction: 0.7), value: pressed)
	}
}

/// Projected keypad dimensions. Millimetres from the listing (75 × 37 mm
/// footprint, 28 mm tall with caps) and standard MX keycaps; x scale is the
/// body width over 75 mm, depths shrink by sin 22° and heights by cos 22°.
enum MiniKeypadGeometry {
	static let scale: CGFloat = 256 / 75 // points per millimetre
	static let depthFactor: CGFloat = 0.375 // sin 22°
	static let heightFactor: CGFloat = 0.927 // cos 22°

	static func depth(_ mm: CGFloat) -> CGFloat { mm * scale * depthFactor }
	static func height(_ mm: CGFloat) -> CGFloat { mm * scale * heightFactor }

	static let bodyMinX: CGFloat = 22
	static let bodyMinY: CGFloat = 30
	static let bodyWidth: CGFloat = 75 * scale
	static let topDepth = depth(37)
	static let frontHeight = height(13)
	static let cornerX: CGFloat = 6 * scale
	static let cornerY = depth(6)

	/// Recessed front panel, measured from the photos at 23–57 % of the width.
	static let panelMinX = bodyMinX + bodyWidth * 0.23
	static let panelWidth = bodyWidth * 0.34

	static let keyPitch: CGFloat = 19.5 * scale
	static let wellSize: CGFloat = 18.5 * scale
	static let wellDepth = depth(18.5)
	/// Switch housing visible between the well floor and the keycap.
	static let housingHeight = height(3)
	static let pressTravel: CGFloat = 5

	/// Keycap: 18 mm base, 13.5 × 13 mm top set 15 mm above the plate.
	static let capBase: CGFloat = 18 * scale
	static let capTop: CGFloat = 13.5 * scale
	static let capSkirt = height(9)
	static let capTopDepth = depth(13)
	static let capBaseDepth = depth(18)
	static let capTopSetback = depth(2.5)

	static let glowColor = Color(red: 0.25, green: 0.55, blue: 1.0)

	static func centerX(for button: ControllerButton) -> CGFloat {
		let index = CGFloat(ControllerButton.miniKeypadButtons.firstIndex(of: button) ?? 1)
		return bodyMinX + bodyWidth / 2 + (index - 1) * keyPitch
	}

	static func wellRect(for button: ControllerButton) -> CGRect {
		CGRect(
			x: centerX(for: button) - wellSize / 2,
			y: bodyMinY + (topDepth - wellDepth) / 2,
			width: wellSize,
			height: wellDepth
		)
	}

	/// The keycap's bounding box: base front edge sits a housing-height above
	/// the well's front edge; the top rises a skirt (plus setback) above that.
	static func keyBox(for button: ControllerButton) -> CGRect {
		let baseFront = wellRect(for: button).maxY - housingHeight
		let topBack = baseFront - capSkirt - capTopSetback - capTopDepth
		return CGRect(x: centerX(for: button) - capBase / 2, y: topBack, width: capBase, height: baseFront - topBack)
	}
}

/// Faces of one sculpted keycap in its key box: the top, the front skirt and
/// the two tapered sides (visible because they lean inward).
struct MiniKeypadKeycapShape: Shape {
	enum Part { case silhouette, top, front, leftSide, rightSide }
	let part: Part

	func path(in rect: CGRect) -> Path {
		typealias G = MiniKeypadGeometry
		let w = rect.width, h = rect.height
		let inset = (G.capBase - G.capTop) / 2
		let topFront = G.capTopDepth
		let baseBack = h - G.capBaseDepth
		let bl = CGPoint(x: 0, y: h), br = CGPoint(x: w, y: h)
		let tfl = CGPoint(x: inset, y: topFront), tfr = CGPoint(x: w - inset, y: topFront)
		let tbl = CGPoint(x: inset, y: 0), tbr = CGPoint(x: w - inset, y: 0)
		let bbl = CGPoint(x: 0, y: baseBack), bbr = CGPoint(x: w, y: baseBack)

		var path = Path()
		switch part {
		case .silhouette:
			path.addLines([bl, br, bbr, tbr, tbl, bbl])
			path.closeSubpath()
		case .top:
			path.addRoundedRect(in: CGRect(x: inset, y: 0, width: w - inset * 2, height: topFront), cornerSize: CGSize(width: 3, height: 2))
		case .front:
			path.addLines([bl, br, tfr, tfl])
			path.closeSubpath()
		case .leftSide:
			path.addLines([bl, tfl, tbl, bbl])
			path.closeSubpath()
		case .rightSide:
			path.addLines([br, tfr, tbr, bbr])
			path.closeSubpath()
		}
		return path
	}
}
