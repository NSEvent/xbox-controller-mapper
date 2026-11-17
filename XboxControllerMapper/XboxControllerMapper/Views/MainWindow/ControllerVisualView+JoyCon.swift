import SwiftUI
import Combine
import GameController

// MARK: - Joy-Con (vertical, single or pair)

/// Product-accurate Joy-Con visual, traced from Nintendo's overhead product
/// photos: each half is held vertically with its rail on the inner edge.
/// (L): − top right, stick, ◀▲▶▼ diamond, square Capture lower right; SL above
/// SR on the rail. (R): + top left, X/A/B/Y diamond, stick, round Home lower
/// left; SR above SL on the rail. L/ZL and R/ZR sit on the outer top corner.
/// A pair draws both halves with their rails facing, like they'd sit on the
/// console.
struct JoyConMinimapView: View {
	static let bodySize = CGSize(width: 124, height: 360)
	/// Wide enough that each half's SL/SR tabs stay beside its own rail.
	static let pairGap: CGFloat = 64
	/// Room for ZL/ZR above the body and SL/SR tabs beside the rail.
	static let margin = EdgeInsets(top: 34, leading: 24, bottom: 6, trailing: 24)

	static func previewSize(for layout: JoyConLayout) -> CGSize {
		let halves = CGFloat(layout.sides.count)
		let width = bodySize.width * halves + (halves > 1 ? pairGap : 0) + margin.leading + margin.trailing
		return CGSize(width: width, height: bodySize.height + margin.top + margin.bottom)
	}

	let layout: JoyConLayout
	let controllerService: ControllerService
	var onButtonTap: (ControllerButton) -> Void = { _ in }
	var onButtonHover: (ControllerButton, Bool) -> Void = { _, _ in }
	var onSwapRequest: ((ControllerButton, ControllerButton) -> Void)? = nil

	@State private var activeButtons: Set<ControllerButton> = []
	@State private var leftStick: CGPoint = .zero
	@State private var rightStick: CGPoint = .zero

	var body: some View {
		let size = Self.previewSize(for: layout)
		ZStack(alignment: .topLeading) {
			ForEach(Array(layout.sides.enumerated()), id: \.offset) { index, side in
				JoyConHalfView(
					side: side,
					isPressed: isPressed,
					stick: side == .left ? leftStick : rightStick,
					onButtonTap: onButtonTap,
					onButtonHover: onButtonHover,
					onSwapRequest: onSwapRequest
				)
				.frame(width: Self.bodySize.width, height: Self.bodySize.height)
				.offset(
					x: Self.margin.leading + CGFloat(index) * (Self.bodySize.width + Self.pairGap),
					y: Self.margin.top
				)
			}
		}
		.frame(width: size.width, height: size.height, alignment: .topLeading)
		.onReceive(controllerService.$activeButtons) { activeButtons = $0 }
		.onReceive(controllerService.displayLeftStickSubject) { leftStick = $0 }
		.onReceive(controllerService.displayRightStickSubject) { rightStick = $0 }
	}

	private func isPressed(_ button: ControllerButton) -> Bool {
		activeButtons.contains(button) ||
			button.physicalEquivalentButtons.contains { activeButtons.contains($0) }
	}
}

/// One vertical Joy-Con. Coordinates are fractions of the body measured off
/// the product photo (body ≈ 0.34 : 1).
private struct JoyConHalfView: View {
	let side: JoyConSide
	let isPressed: (ControllerButton) -> Bool
	let stick: CGPoint
	let onButtonTap: (ControllerButton) -> Void
	let onButtonHover: (ControllerButton, Bool) -> Void
	let onSwapRequest: ((ControllerButton, ControllerButton) -> Void)?

	private var w: CGFloat { JoyConMinimapView.bodySize.width }
	private var h: CGFloat { JoyConMinimapView.bodySize.height }
	private var isLeft: Bool { side == .left }

	/// Neon blue (L) / neon red (R), the launch colors.
	private var shell: Color {
		isLeft ? Color(red: 0.0, green: 0.69, blue: 0.89) : Color(red: 1.0, green: 0.31, blue: 0.33)
	}

	/// x measured from the outer edge for (L) photos, mirrored for nothing —
	/// each side has its own measured positions.
	private func point(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
		CGPoint(x: w * fx, y: h * fy)
	}

	var body: some View {
		ZStack(alignment: .topLeading) {
			shoulderButtons
			bodyShape
			rail
			if isLeft { leftFace } else { rightFace }
		}
		.frame(width: w, height: h, alignment: .topLeading)
	}

	// MARK: Body

	private var outerRadius: CGFloat { w * 0.74 }

	private var bodyShape: some View {
		let shape = UnevenRoundedRectangle(
			topLeadingRadius: isLeft ? outerRadius : 5,
			bottomLeadingRadius: isLeft ? outerRadius : 5,
			bottomTrailingRadius: isLeft ? 5 : outerRadius,
			topTrailingRadius: isLeft ? 5 : outerRadius,
			style: .continuous
		)
		return shape
			.fill(
				LinearGradient(
					colors: [shell.opacity(1.0), shell.opacity(0.80)],
					startPoint: .top,
					endPoint: .bottom
				)
			)
			.overlay(shape.stroke(Color.white.opacity(0.28), lineWidth: 1))
			.shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 6)
			.frame(width: w, height: h)
			.allowsHitTesting(false)
	}

	/// The black slider rail on the inner edge, with the player LEDs and the
	/// SL/SR buttons poking out of it.
	private var rail: some View {
		let railWidth: CGFloat = 7
		let x = isLeft ? w - railWidth : 0
		// (L): SL above SR. (R): SR above SL.
		let top: ControllerButton = isLeft ? .joyConLeftSL : .joyConRightSR
		let bottom: ControllerButton = isLeft ? .joyConLeftSR : .joyConRightSL
		let tabX = isLeft ? w + 1 : -(Self.tabSize.width + 1)
		return ZStack(alignment: .topLeading) {
			Rectangle()
				.fill(Color(white: 0.12))
				.frame(width: railWidth, height: h * 0.86)
				.offset(x: x, y: h * 0.07)
				.allowsHitTesting(false)
			VStack(spacing: 7) {
				ForEach(0..<4, id: \.self) { _ in
					RoundedRectangle(cornerRadius: 1)
						.fill(Color(white: 0.45))
						.frame(width: 3, height: 3)
				}
			}
			.offset(x: x + 2, y: h * 0.45)
			.allowsHitTesting(false)
			railTab(top).offset(x: tabX, y: h * 0.18)
			railTab(bottom).offset(x: tabX, y: h * 0.68)
		}
	}

	static let tabSize = CGSize(width: 18, height: 42)

	/// An SL/SR button: a slim tab poking out of the rail, square where it
	/// meets the rail and rounded on its free edge. Upright label so both
	/// halves read the same way.
	private func railTab(_ button: ControllerButton) -> some View {
		let pressed = isPressed(button)
		let shape = UnevenRoundedRectangle(
			topLeadingRadius: isLeft ? 1 : 7,
			bottomLeadingRadius: isLeft ? 1 : 7,
			bottomTrailingRadius: isLeft ? 7 : 1,
			topTrailingRadius: isLeft ? 7 : 1,
			style: .continuous
		)
		return Text(button.shortLabel)
			.font(.system(size: 8, weight: .heavy, design: .rounded))
			.foregroundStyle(pressed ? .white : Color(white: 0.85))
			.frame(width: Self.tabSize.width, height: Self.tabSize.height)
			.background(shape.fill(pressed ? Color.accentColor : Color(white: 0.16)))
			.overlay(shape.stroke(shell.opacity(pressed ? 0 : 0.6), lineWidth: 1))
			.contentShape(Rectangle())
			.interactive(button, onTap: onButtonTap, onHover: onButtonHover, onSwap: onSwapRequest)
			.help(button.displayName)
	}

	/// L + ZL (or R + ZR) on the outer top corner; the trigger sits behind
	/// (above, in this overhead view) the bumper.
	private var shoulderButtons: some View {
		let bumper: ControllerButton = isLeft ? .leftBumper : .rightBumper
		let trigger: ControllerButton = isLeft ? .leftTrigger : .rightTrigger
		let bumperWidth = w * 0.70
		let x = isLeft ? w * 0.06 : w * 0.24
		return ZStack(alignment: .topLeading) {
			shoulder(trigger, label: isLeft ? "ZL" : "ZR", width: bumperWidth * 0.80, height: 22)
				.offset(x: x + bumperWidth * (isLeft ? 0.06 : 0.14), y: -32)
			shoulder(bumper, label: isLeft ? "L" : "R", width: bumperWidth, height: 26)
				.offset(x: x, y: -14)
		}
	}

	private func shoulder(_ button: ControllerButton, label: String, width: CGFloat, height: CGFloat) -> some View {
		let pressed = isPressed(button)
		let shape = UnevenRoundedRectangle(
			topLeadingRadius: isLeft ? height * 0.9 : 6,
			bottomLeadingRadius: 3,
			bottomTrailingRadius: 3,
			topTrailingRadius: isLeft ? 6 : height * 0.9,
			style: .continuous
		)
		return Text(label)
			.font(.system(size: 10, weight: .bold, design: .rounded))
			.foregroundStyle(pressed ? .white : Color(white: 0.85))
			.padding(.bottom, height > 24 ? 6 : 0)
			.frame(width: width, height: height)
			.background(shape.fill(pressed ? Color.accentColor : Color(white: 0.18)))
			.overlay(shape.stroke(Color.black.opacity(0.35), lineWidth: 1))
			.contentShape(shape)
			.interactive(button, onTap: onButtonTap, onHover: onButtonHover, onSwap: onSwapRequest)
			.help(button.displayName(forNintendo: true))
	}

	// MARK: Faces

	private var leftFace: some View {
		ZStack(alignment: .topLeading) {
			glyphButton(.view, systemImage: "minus", diameter: 22).position(point(0.80, 0.085))
			thumbstick(.leftThumbstick).position(point(0.50, 0.24))
			faceDiamond(
				center: point(0.50, 0.50),
				up: (.dpadUp, "arrowtriangle.up.fill"),
				right: (.dpadRight, "arrowtriangle.right.fill"),
				down: (.dpadDown, "arrowtriangle.down.fill"),
				left: (.dpadLeft, "arrowtriangle.left.fill")
			)
			captureButton.position(point(0.66, 0.715))
		}
	}

	private var rightFace: some View {
		ZStack(alignment: .topLeading) {
			glyphButton(.menu, systemImage: "plus", diameter: 22).position(point(0.22, 0.09))
			letterDiamond(center: point(0.50, 0.245))
			thumbstick(.rightThumbstick).position(point(0.50, 0.53))
			homeButton.position(point(0.36, 0.715))
		}
	}

	private func thumbstick(_ button: ControllerButton) -> some View {
		let travel: CGFloat = 8
		return ZStack {
			Circle()
				.fill(Color(white: 0.10))
				.frame(width: 60, height: 60)
			Circle()
				.fill(
					RadialGradient(
						colors: [Color(white: 0.30), Color(white: 0.14)],
						center: .center,
						startRadius: 2,
						endRadius: 24
					)
				)
				.overlay(Circle().stroke(isPressed(button) ? Color.accentColor : Color.black.opacity(0.45), lineWidth: 2.5))
				.frame(width: 46, height: 46)
				.offset(x: stick.x * travel, y: -stick.y * travel)
		}
		.contentShape(Circle())
		.interactive(button, onTap: onButtonTap, onHover: onButtonHover, onSwap: onSwapRequest)
		.help(button.displayName(forNintendo: true))
	}

	private var diamondSpread: CGFloat { w * 0.23 }

	private func faceDiamond(
		center: CGPoint,
		up: (ControllerButton, String),
		right: (ControllerButton, String),
		down: (ControllerButton, String),
		left: (ControllerButton, String)
	) -> some View {
		ZStack(alignment: .topLeading) {
			glyphButton(up.0, systemImage: up.1, diameter: 25, glyphScale: 0.36)
				.position(x: center.x, y: center.y - diamondSpread)
			glyphButton(right.0, systemImage: right.1, diameter: 25, glyphScale: 0.36)
				.position(x: center.x + diamondSpread, y: center.y)
			glyphButton(down.0, systemImage: down.1, diameter: 25, glyphScale: 0.36)
				.position(x: center.x, y: center.y + diamondSpread)
			glyphButton(left.0, systemImage: left.1, diameter: 25, glyphScale: 0.36)
				.position(x: center.x - diamondSpread, y: center.y)
		}
	}

	/// Nintendo arrangement: X north, A east, B south, Y west.
	private func letterDiamond(center: CGPoint) -> some View {
		ZStack(alignment: .topLeading) {
			letterButton(.x).position(x: center.x, y: center.y - diamondSpread)
			letterButton(.a).position(x: center.x + diamondSpread, y: center.y)
			letterButton(.b).position(x: center.x, y: center.y + diamondSpread)
			letterButton(.y).position(x: center.x - diamondSpread, y: center.y)
		}
	}

	private func letterButton(_ button: ControllerButton) -> some View {
		Text(button.displayName(forNintendo: true))
			.font(.system(size: 11, weight: .semibold, design: .rounded))
			.foregroundStyle(.white.opacity(0.92))
			.frame(width: 25, height: 25)
			.background(Circle().fill(isPressed(button) ? Color.accentColor : Color(white: 0.13)))
			.overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
			.shadow(color: .black.opacity(0.28), radius: 1.5, x: 0, y: 1)
			.contentShape(Circle())
			.interactive(button, onTap: onButtonTap, onHover: onButtonHover, onSwap: onSwapRequest)
			.help(button.displayName(forNintendo: true))
	}

	private func glyphButton(_ button: ControllerButton, systemImage: String, diameter: CGFloat, glyphScale: CGFloat = 0.5) -> some View {
		Image(systemName: systemImage)
			.font(.system(size: diameter * glyphScale, weight: .bold))
			.foregroundStyle(.white.opacity(0.88))
			.frame(width: diameter, height: diameter)
			.background(Circle().fill(isPressed(button) ? Color.accentColor : Color(white: 0.13)))
			.overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
			.shadow(color: .black.opacity(0.28), radius: 1.5, x: 0, y: 1)
			.contentShape(Circle())
			.interactive(button, onTap: onButtonTap, onHover: onButtonHover, onSwap: onSwapRequest)
			.help(button.displayName(forNintendo: true))
	}

	/// Square Capture button with its recessed circle.
	private var captureButton: some View {
		let pressed = isPressed(.share)
		return RoundedRectangle(cornerRadius: 4, style: .continuous)
			.fill(pressed ? Color.accentColor : Color(white: 0.13))
			.frame(width: 21, height: 21)
			.overlay(Circle().stroke(Color(white: pressed ? 1 : 0.42), lineWidth: 1.5).frame(width: 11, height: 11))
			.overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.35), lineWidth: 1))
			.contentShape(Rectangle())
			.interactive(.share, onTap: onButtonTap, onHover: onButtonHover, onSwap: onSwapRequest)
			.help(ControllerButton.share.displayName(forNintendo: true))
	}

	/// Round Home button: house glyph inside a lit ring.
	private var homeButton: some View {
		let pressed = isPressed(.xbox)
		return Image(systemName: "house.fill")
			.font(.system(size: 9, weight: .bold))
			.foregroundStyle(.white.opacity(0.9))
			.frame(width: 22, height: 22)
			.background(Circle().fill(pressed ? Color.accentColor : Color(white: 0.13)))
			.overlay(Circle().stroke(Color(red: 0.72, green: 0.74, blue: 0.95).opacity(0.85), lineWidth: 2))
			.contentShape(Circle())
			.interactive(.xbox, onTap: onButtonTap, onHover: onButtonHover, onSwap: onSwapRequest)
			.help(ControllerButton.xbox.displayName(forNintendo: true))
	}
}

private extension View {
	func interactive(
		_ button: ControllerButton,
		onTap: @escaping (ControllerButton) -> Void,
		onHover: @escaping (ControllerButton, Bool) -> Void,
		onSwap: ((ControllerButton, ControllerButton) -> Void)?
	) -> some View {
		controllerAnchor(button, role: .controller)
			.onTapGesture { onTap(button) }
			.onHover { hovering in onHover(button, hovering) }
			.swappable(button, onSwap: onSwap)
	}
}

extension ControllerVisualView {
	@ViewBuilder
	func joyConLayout(layout: JoyConLayout) -> some View {
		HStack(alignment: .top, spacing: 24) {
			VStack(alignment: .trailing, spacing: 16) {
				if layout.includes(.left) {
					referenceGroup(title: "Shoulder", buttons: [.leftTrigger, .leftBumper])
					stickModeSection(title: "Left Stick", side: .left, center: .leftThumbstick)
					directionCluster(title: "D-Pad", up: .dpadUp, left: .dpadLeft, center: .dpadPreset, right: .dpadRight, down: .dpadDown)
					if layout == .pair {
						referenceGroup(title: "Left Rail", buttons: [.joyConLeftSL, .joyConLeftSR])
					}
				} else {
					referenceGroup(title: "Shoulder", buttons: [.rightTrigger, .rightBumper])
					referenceGroup(title: "Rail", buttons: [.joyConRightSR, .joyConRightSL])
				}
			}
			.frame(width: 240)

			VStack(spacing: 14) {
				JoyConMinimapView(
					layout: layout,
					controllerService: controllerService,
					onButtonTap: onButtonTap,
					onButtonHover: handleButtonHover,
					onSwapRequest: performSwap
				)
				.accessibilityHidden(true)

				layerScopeChip()

				if controllerService.isConnected {
					joyConBatteries(layout: layout)
				}

				// Each rail sits in its own half's side column.
				HStack(alignment: .top, spacing: 16) {
					if layout.includes(.left) {
						referenceGroup(title: "System", buttons: [.view, .share])
					}
					if layout.includes(.right) {
						referenceGroup(title: "System", buttons: [.menu, .xbox])
					}
				}
				.frame(width: layout == .pair ? 456 : 220)
			}

			VStack(alignment: .leading, spacing: 16) {
				if layout.includes(.right) {
					if layout == .pair {
						referenceGroup(title: "Shoulder", buttons: [.rightTrigger, .rightBumper])
					}
					referenceGroup(title: "Face", buttons: [.x, .a, .b, .y])
					stickModeSection(title: "Right Stick", side: .right, center: .rightThumbstick)
					if layout == .pair {
						referenceGroup(title: "Right Rail", buttons: [.joyConRightSR, .joyConRightSL])
					}
				} else {
					referenceGroup(title: "Rail", buttons: [.joyConLeftSL, .joyConLeftSR])
				}
			}
			.frame(width: 240)
		}
		.padding(28)
	}

	/// One battery per Joy-Con: each half has its own cell.
	@ViewBuilder
	private func joyConBatteries(layout: JoyConLayout) -> some View {
		HStack(spacing: 18) {
			ForEach(layout.sides, id: \.self) { side in
				let battery = controllerService.joyConBatteries[side]
				HStack(spacing: 6) {
					if layout == .pair {
						Text(side == .left ? "L" : "R")
							.font(.system(size: 10, weight: .bold, design: .rounded))
							.foregroundStyle(.secondary)
					}
					BatteryView(
						level: battery?.level ?? -1,
						state: battery.map { $0.isCharging ? ($0.level >= 1 ? .full : .charging) : .discharging } ?? .unknown
					)
				}
			}
		}
	}
}
