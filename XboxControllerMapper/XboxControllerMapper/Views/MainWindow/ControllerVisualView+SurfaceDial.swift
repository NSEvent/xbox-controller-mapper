import SwiftUI

extension ControllerVisualView {
	var surfaceDialLayout: some View {
		HStack(alignment: .center, spacing: 38) {
			VStack(alignment: .trailing, spacing: 16) {
				referenceGroup(title: "Rotate", buttons: [.surfaceDialRotateCounterclockwise])
			}
			.frame(width: 250)

			VStack(spacing: 12) {
				layerScopeChip(nameMaxWidth: 120)

				// Press sits above the drawing so its connector meets the top face
				// without crossing the side.
				referenceGroup(title: "Press", buttons: [.surfaceDialPress])
					.frame(width: 250)

				SurfaceDialMinimapView(
					pressedButtons: Set(ControllerButton.surfaceDialButtons.filter(isPressed)),
					selectedButton: selectedButton,
					swapSourceButton: swapFirstButton,
					onButtonTap: onButtonTap,
					onButtonHover: handleButtonHover,
					onSwapRequest: performSwap
				)
				.accessibilityHidden(true)

				Text("SURFACE DIAL")
					.font(.system(size: 9, weight: .heavy, design: .rounded))
					.tracking(1.2)
					.foregroundStyle(.secondary)

				SurfaceDialRotationControls()
			}
			.frame(width: SurfaceDialMinimapView.previewSize.width + 40)

			VStack(alignment: .leading, spacing: 16) {
				referenceGroup(title: "Rotate", buttons: [.surfaceDialRotateClockwise])
			}
			.frame(width: 250)
		}
		.padding(28)
	}
}

/// The Dial's rotation settings under the drawing: a preset picker (like the
/// D-pad's Arrows / WASD menu) and the global haptic-clicks switch.
struct SurfaceDialRotationControls: View {
	@EnvironmentObject var profileManager: ProfileManager
	@AppStorage(Config.surfaceDialHapticDetentsKey) private var hapticDetents = true

	private var preset: SurfaceDialRotationPreset {
		SurfaceDialRotationPreset.resolved(from: profileManager.editingProfile?.buttonMappings ?? [:])
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 10) {
			HStack(spacing: 8) {
				Text("Rotation")
					.font(.system(size: 11, weight: .semibold))
				Spacer(minLength: 8)
				presetMenu
			}

			HStack(alignment: .top, spacing: 8) {
				VStack(alignment: .leading, spacing: 2) {
					Text("Haptic clicks")
						.font(.system(size: 11, weight: .semibold))
					Text("The Dial taps your fingers on every rotation step")
						.font(.system(size: 10))
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
				Spacer(minLength: 8)
				Toggle("Haptic clicks", isOn: $hapticDetents)
					.labelsHidden()
					.toggleStyle(.switch)
					.controlSize(.mini)
			}
		}
		.padding(10)
		.frame(width: 260)
		.background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
		.overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
	}

	private var presetMenu: some View {
		Menu {
			ForEach(SurfaceDialRotationPreset.selectable) { option in
				Button {
					profileManager.setSurfaceDialRotationPreset(option, in: profileManager.editingProfile)
				} label: {
					if option == preset {
						Label(option.displayName, systemImage: "checkmark")
					} else {
						Text(option.displayName)
					}
				}
			}
		} label: {
			HStack(spacing: 5) {
				Text(preset.displayName)
					.font(.system(size: 11, weight: .semibold, design: .rounded))
					.lineLimit(1)
				Image(systemName: "chevron.up.chevron.down")
					.font(.system(size: 8, weight: .bold))
					.opacity(0.75)
			}
			.foregroundStyle(.secondary)
			.padding(.horizontal, 10)
			.frame(height: 24)
			.background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
			.overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.primary.opacity(0.10), lineWidth: 1))
		}
		.menuStyle(.borderlessButton)
		.fixedSize()
		.help(preset == .custom
			? "Set both rotation directions at once. Currently: your own mappings."
			: "Set both rotation directions at once. \(preset.detail).")
	}
}

/// The Surface Dial seen from above and slightly in front, like the product
/// photos: a flat brushed-aluminum top face on a short anodized-aluminum
/// cylinder, sitting on a darker, slightly inset base. The top face is Press;
/// the visible side's right half turns clockwise and its left half
/// counterclockwise, matching where the connectors leave the drawing.
struct SurfaceDialMinimapView: View {
	static let previewSize = CGSize(width: 240, height: 200)

	/// Ellipse geometry, in preview coordinates.
	static let centerX: CGFloat = 120
	static let radiusX: CGFloat = 100
	static let radiusY: CGFloat = 34
	static let topCenterY: CGFloat = 62
	/// Visible height of the cylinder's side.
	static let sideHeight: CGFloat = 62
	static var bottomCenterY: CGFloat { topCenterY + sideHeight }
	private static let halfGap: CGFloat = 1.2

	let pressedButtons: Set<ControllerButton>
	var selectedButton: ControllerButton? = nil
	var swapSourceButton: ControllerButton? = nil
	var onButtonTap: (ControllerButton) -> Void = { _ in }
	var onButtonHover: (ControllerButton, Bool) -> Void = { _, _ in }
	var onSwapRequest: ((ControllerButton, ControllerButton) -> Void)?

	// MARK: Geometry

	static func ellipse(centerY: CGFloat, inset: CGFloat = 0) -> Path {
		Path(ellipseIn: CGRect(
			x: centerX - radiusX + inset, y: centerY - radiusY + inset * radiusY / radiusX,
			width: (radiusX - inset) * 2, height: (radiusY - inset * radiusY / radiusX) * 2
		))
	}

	static var topFace: Path { ellipse(centerY: topCenterY) }

	/// The visible front of the cylinder: from the top face's front rim down
	/// to the bottom rim.
	static var side: Path {
		let body = Path(CGRect(x: centerX - radiusX, y: topCenterY, width: radiusX * 2, height: sideHeight))
			.union(ellipse(centerY: bottomCenterY))
		return body.subtracting(topFace)
	}

	/// Built from its own pieces: intersecting the combined `side` path with
	/// a clip rect returns the whole rect (CGPath boolean quirk).
	static func sideHalf(clockwise: Bool) -> Path {
		let minX = clockwise ? centerX + halfGap : centerX - radiusX
		let width = radiusX - halfGap
		let clip = Path(CGRect(x: minX, y: topCenterY - radiusY, width: width, height: sideHeight + radiusY * 2 + 1))
		let body = Path(CGRect(x: minX, y: topCenterY, width: width, height: sideHeight))
			.union(clip.intersection(ellipse(centerY: bottomCenterY)))
		return body.subtracting(topFace)
	}

	/// Where each rotation arrow sits on the side, in preview coordinates.
	static func arrowCenter(clockwise: Bool) -> CGPoint {
		let dx = radiusX * 0.56
		let rim = radiusY * sqrt(1 - 0.56 * 0.56)
		return CGPoint(x: centerX + (clockwise ? dx : -dx), y: topCenterY + rim + sideHeight / 2)
	}

	// MARK: Drawing

	var body: some View {
		ZStack(alignment: .topLeading) {
			base
			sideDrawing
			ForEach([true, false], id: \.self) { clockwise in
				sideControl(clockwise: clockwise)
			}
			topControl
		}
		.frame(width: Self.previewSize.width, height: Self.previewSize.height, alignment: .topLeading)
	}

	private func isActive(_ button: ControllerButton) -> Bool {
		pressedButtons.contains(button) || selectedButton == button
	}

	/// Floor shadow and the darker base the cylinder sits on.
	private var base: some View {
		ZStack(alignment: .topLeading) {
			Self.ellipse(centerY: Self.bottomCenterY + 12, inset: -4)
				.fill(Color.black.opacity(0.28))
				.blur(radius: 7)
			Path(CGRect(x: Self.centerX - Self.radiusX + 5, y: Self.bottomCenterY, width: (Self.radiusX - 5) * 2, height: 6))
				.union(Self.ellipse(centerY: Self.bottomCenterY + 6, inset: 5))
				.fill(Color(white: 0.16))
		}
		.allowsHitTesting(false)
	}

	/// Smooth anodized side (no grain or knurling, like the real Dial) with
	/// cylinder shading and a polished chamfer under the top face.
	private var sideDrawing: some View {
		let left = Self.centerX - Self.radiusX
		return ZStack(alignment: .topLeading) {
			Self.side.fill(LinearGradient(
				stops: [
					.init(color: Color(white: 0.36), location: 0),
					.init(color: Color(white: 0.62), location: 0.2),
					.init(color: Color(white: 0.78), location: 0.4),
					.init(color: Color(white: 0.66), location: 0.62),
					.init(color: Color(white: 0.40), location: 1),
				],
				startPoint: UnitPoint(x: left / Self.previewSize.width, y: 0),
				endPoint: UnitPoint(x: (left + Self.radiusX * 2) / Self.previewSize.width, y: 0)
			))
			// Chamfer: a bright rim just under the top face's front edge.
			Self.ellipse(centerY: Self.topCenterY + 2.5)
				.subtracting(Self.topFace)
				.fill(Color.white.opacity(0.55))
			// Seam between the two mappable halves.
			Path { path in
				path.move(to: CGPoint(x: Self.centerX, y: Self.topCenterY + Self.radiusY + 3))
				path.addLine(to: CGPoint(x: Self.centerX, y: Self.bottomCenterY + Self.radiusY - 1))
			}
			.stroke(Color.black.opacity(0.22), lineWidth: 1)
		}
		.frame(width: Self.previewSize.width, height: Self.previewSize.height, alignment: .topLeading)
		.allowsHitTesting(false)
	}

	/// One mappable half of the side, in its own tight frame so connectors
	/// and hit testing follow its outline.
	private func sideControl(clockwise: Bool) -> some View {
		let button: ControllerButton = clockwise ? .surfaceDialRotateClockwise : .surfaceDialRotateCounterclockwise
		let active = isActive(button)
		let global = Self.sideHalf(clockwise: clockwise)
		let bounds = global.boundingRect
		let shape = SurfaceDialPartShape(path: global.offsetBy(dx: -bounds.minX, dy: -bounds.minY))
		let arrow = Self.arrowCenter(clockwise: clockwise)

		return ZStack(alignment: .topLeading) {
			shape.fill(Color.accentColor.opacity(active ? 0.85 : 0))
			Image(systemName: clockwise ? "arrow.clockwise" : "arrow.counterclockwise")
				.font(.system(size: 15, weight: .heavy))
				.foregroundStyle(active ? Color.white : Color.black.opacity(0.5))
				.position(x: arrow.x - bounds.minX, y: arrow.y - bounds.minY)
		}
		.frame(width: bounds.width, height: bounds.height)
		.brightness(pressedButtons.contains(button) ? -0.06 : 0)
		.overlay(shape.stroke(Color.orange, lineWidth: 3).opacity(swapSourceButton == button ? 1 : 0))
		.contentShape(shape)
		.controllerAnchor(button, role: .controller)
		.onTapGesture { onButtonTap(button) }
		.onHover { hovering in onButtonHover(button, hovering) }
		.swappable(button, onSwap: onSwapRequest)
		.padding(.leading, bounds.minX)
		.padding(.top, bounds.minY)
		.animation(.easeOut(duration: 0.12), value: active)
	}

	/// The top face: smooth aluminum with a soft sheen.
	private var topControl: some View {
		let button = ControllerButton.surfaceDialPress
		let pressed = pressedButtons.contains(button)
		let active = isActive(button)
		let bounds = Self.topFace.boundingRect
		let shape = SurfaceDialPartShape(path: Self.topFace.offsetBy(dx: -bounds.minX, dy: -bounds.minY))

		return ZStack {
			shape.fill(
				active
					? AnyShapeStyle(Color.accentColor)
					: AnyShapeStyle(LinearGradient(
						colors: [Color(white: 0.90), Color(white: 0.80), Color(white: 0.70)],
						startPoint: .topLeading, endPoint: .bottomTrailing
					))
			)
			// Soft sheen across the far half, as in the photos.
			Ellipse()
				.fill(Color.white.opacity(active ? 0.05 : 0.18))
				.frame(width: bounds.width * 0.7, height: bounds.height * 0.45)
				.offset(x: -bounds.width * 0.08, y: -bounds.height * 0.18)
				.blur(radius: 6)
			shape.stroke(Color.black.opacity(0.2), lineWidth: 0.8)
		}
		.frame(width: bounds.width, height: bounds.height)
		.clipShape(shape)
		.offset(y: pressed ? 2 : 0)
		.overlay(shape.stroke(Color.orange, lineWidth: 3).opacity(swapSourceButton == button ? 1 : 0))
		.contentShape(shape)
		.controllerAnchor(button, role: .controller)
		.onTapGesture { onButtonTap(button) }
		.onHover { hovering in onButtonHover(button, hovering) }
		.swappable(button, onSwap: onSwapRequest)
		.padding(.leading, bounds.minX)
		.padding(.top, bounds.minY)
		.animation(.spring(response: 0.22, dampingFraction: 0.62), value: pressed)
	}
}

/// A precomputed path in its own local frame.
private struct SurfaceDialPartShape: Shape {
	let path: Path

	func path(in rect: CGRect) -> Path { path }
}
