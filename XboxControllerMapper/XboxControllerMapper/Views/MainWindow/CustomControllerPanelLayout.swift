import SwiftUI

/// Subview zero is the controller picture. The rest are mapping panels with
/// fixed widths and heights measured from their actual rows.
nonisolated struct CustomControllerPanelLayout: Layout {
	let centers: [CGPoint]

	func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
		arrangement(sizes: subviews.map { $0.sizeThatFits(.unspecified) }).size
	}

	func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
		let plan = arrangement(sizes: subviews.map { $0.sizeThatFits(.unspecified) })
		for (view, frame) in zip(subviews, plan.frames) {
			view.place(
				at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
				anchor: .topLeading, proposal: ProposedViewSize(frame.size)
			)
		}
	}

	func arrangement(sizes: [CGSize]) -> (size: CGSize, frames: [CGRect]) {
		guard let image = sizes.first else { return (.zero, []) }
		let gap: CGFloat = 12
		var frames = [CGRect(origin: .zero, size: image)]
		for (center, size) in zip(centers, sizes.dropFirst()) {
			let left = -size.width - gap
			let right = image.width + gap
			let x = min(right, max(left, center.x * image.width - size.width / 2))
			let margin = max(120, size.height + gap)
			let y = min(image.height + margin - size.height, max(-margin, center.y * image.height - size.height / 2))
			let wanted = CGPoint(x: x, y: y)

			// Keep the requested horizontal position where possible. Also
			// consider both side columns so clutter never hides the artwork.
			let candidates = [x, left, right].map { originX in
				let originY = closestFreeY(to: y, x: originX, size: size, occupied: frames, gap: gap)
				return CGRect(origin: CGPoint(x: originX, y: originY), size: size)
			}
			func distance(_ rect: CGRect) -> CGFloat {
				hypot(rect.minX - wanted.x, rect.minY - wanted.y)
			}
			if let nearest = candidates.min(by: { distance($0) < distance($1) }) {
				frames.append(nearest)
			}
		}

		// The Buttons canvas scales this entire bounding box to its viewport.
		let bounds = frames.reduce(CGRect.null) { $0.union($1) }
		return (bounds.size, frames.map { $0.offsetBy(dx: -bounds.minX, dy: -bounds.minY) })
	}

	private func closestFreeY(to y: CGFloat, x: CGFloat, size: CGSize, occupied: [CGRect], gap: CGFloat) -> CGFloat {
		let blockers = occupied.filter { x < $0.maxX + gap && x + size.width + gap > $0.minX }
			.sorted { $0.minY < $1.minY }
		var above = y
		var below = y
		for rect in blockers where below > rect.minY - gap - size.height && below < rect.maxY + gap {
			below = rect.maxY + gap
		}
		for rect in blockers.reversed() where above > rect.minY - gap - size.height && above < rect.maxY + gap {
			above = rect.minY - gap - size.height
		}
		return y - above < below - y ? above : below
	}
}

extension ControllerVisualDescriptor {
	/// Only artwork and mapping labels use the layout's style. Input routing
	/// and hardware capabilities still follow the original descriptor.
	func styled(for style: CustomControllerLayout.ButtonStyle?) -> Self {
		switch style {
		case .xbox: return Self(family: .xbox)
		case .playstation: return Self(family: .dualSense)
		case .nintendo: return Self(family: .nintendo)
		case nil: return self
		}
	}
}

/// Rows, compact tiles and the artwork's accessibility labels share the same layout.
struct ControllerPanelDescriptor {
	let style: ControllerVisualDescriptor
	private let layout: CustomControllerLayout?

	init(_ controller: ControllerVisualDescriptor, layout: CustomControllerLayout?) {
		self.style = controller.styled(for: layout?.buttonStyle)
		self.layout = layout
	}

	func buttonLabel(_ button: ControllerButton) -> String {
		layout?.labelOverride(for: button) ?? style.buttonLabel(button)
	}

	@MainActor
	func mappingIcon(for button: ControllerButton, isPressed: Bool) -> ButtonIconView {
		ButtonIconView(
			button: button, labelOverride: layout?.labelOverride(for: button), isPressed: isPressed,
			isDualSense: style.isPlayStation, isNintendo: style.isNintendo,
			isSteamController: style.isSteamController, isAppleTVRemote: style.isAppleTVRemote,
			isEightBitDo: style.eightBitDoModel != nil, isXiaomiRemote: style.isXiaomiRemote, isWiimote: style.isWiimote
		)
	}
}

extension ControllerVisualView {
	var panelDescriptor: ControllerPanelDescriptor {
		ControllerPanelDescriptor(visualDescriptor, layout: customLayout)
	}

	func customControllerLayout(_ layout: CustomControllerLayout) -> some View {
		let plan = layout.panelPlan
		let artwork = NSImage(data: layout.image).flatMap { $0.size.width > 0 && $0.size.height > 0 ? $0 : nil }
		let list = artwork == nil ? layout.controls : plan.list
		return HStack(alignment: .top, spacing: 20) {
			if let artwork {
				CustomControllerPanelLayout(centers: plan.panels.map(\.center)) {
					customArtwork(artwork, controls: layout.controls, placed: Set(plan.panels.flatMap(\.inputs)))
					ForEach(plan.panels) { panel in
						VStack(spacing: 8) {
							switch panel.arrangement {
							case .cross:
								dpadDirectionCluster
							case .stack:
								ForEach(panel.inputs) { input in
									referenceRow(for: input)
								}
							}
						}
						.frame(width: 220)
					}
				}
			}
			if !list.isEmpty {
				LazyVGrid(columns: [GridItem(.fixed(220)), GridItem(.fixed(220))], alignment: .leading, spacing: 8) {
					ForEach(list) { control in
						referenceRow(for: control.input)
					}
				}
			}
		}
		.padding(20)
	}

	private func customArtwork(
		_ artwork: NSImage, controls: [CustomControllerLayout.Control], placed: Set<ControllerButton>
	) -> some View {
		let scale = min(460 / artwork.size.width, 360 / artwork.size.height)
		let width = artwork.size.width * scale
		let height = artwork.size.height * scale
		return ZStack(alignment: .topLeading) {
			Image(nsImage: artwork)
				.resizable()
				.accessibilityHidden(true)
			ForEach(controls) { control in
				let active = controllerService.activeButtons.contains(control.input)
				Button {
					onButtonTap(control.input)
				} label: {
					RoundedRectangle(cornerRadius: 6)
						.fill(active ? Color.accentColor.opacity(0.65) : Color.black.opacity(0.12))
						.overlay {
							RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Color.accentColor : Color.white.opacity(0.55), lineWidth: 1)
						}
				}
				.buttonStyle(.plain)
				.accessibilityLabel(panelDescriptor.buttonLabel(control.input))
				.frame(width: width * control.width, height: height * control.height)
				.controllerAnchor(placed.contains(control.input) ? [control.input] : [], role: .controller)
				.position(x: width * control.region.midX, y: height * control.region.midY)
			}
		}
		.frame(width: width, height: height)
	}
}
