import SwiftUI

// MARK: - Generic joystick (numbered buttons)

extension ControllerVisualView {
	var hidJoystickLayout: some View {
		let buttons = visualDescriptor.numberedButtons
		let (left, right) = Self.numberedColumnSides(buttons)
		return HStack(alignment: .top, spacing: 32) {
			numberedColumns(left, alignment: .trailing)

			VStack(spacing: 16) {
				layerScopeChip(nameMaxWidth: 120)
				NumberedButtonPanelView(
					buttons: buttons,
					pressedButtons: Set(buttons.filter(isPressed)),
					selectedButton: selectedButton,
					swapSourceButton: swapFirstButton,
					onButtonTap: onButtonTap,
					onButtonHover: handleButtonHover,
					onSwapRequest: performSwap
				)
				.accessibilityHidden(true)
				Text(controllerService.controllerName.uppercased())
					.font(.system(size: 9, weight: .heavy, design: .rounded))
					.tracking(1.2)
					.foregroundStyle(.secondary)
				numberedStickAndDpad(stickTitle: "Stick")
			}
			.frame(width: max(240, NumberedButtonPanelView.previewSize(buttonCount: buttons.count).width))

			numberedColumns(right, alignment: .leading)
		}
		.padding(28)
	}

	/// Up to 32 buttons would make two single columns ~16 rows tall, and the
	/// canvas auto-fits by its tallest side, so buttons go in columns of
	/// `numberedRowsPerColumn`, split across both sides (left gets the extra).
	static let numberedRowsPerColumn = 8

	static func numberedColumnSides(_ buttons: [ControllerButton]) -> (left: [[ControllerButton]], right: [[ControllerButton]]) {
		let columns = stride(from: 0, to: buttons.count, by: numberedRowsPerColumn).map {
			Array(buttons[$0..<min($0 + numberedRowsPerColumn, buttons.count)])
		}
		let leftCount = (columns.count + 1) / 2
		return (Array(columns.prefix(leftCount)), Array(columns.dropFirst(leftCount)))
	}

	/// One side's button columns, in reading order.
	func numberedColumns(_ columns: [[ControllerButton]], alignment: HorizontalAlignment) -> some View {
		HStack(alignment: .top, spacing: 24) {
			ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
				VStack(alignment: alignment, spacing: 16) {
					numberedButtonGroup(column)
				}
				.frame(width: 240)
			}
		}
	}

	/// Stick and d-pad sit under the drawing so the side columns stay short.
	/// Button boxes have neither. A numbered device's stick press is one of
	/// its numbered buttons, so the stick section has no center click.
	func numberedStickAndDpad(stickTitle: String) -> some View {
		VStack(spacing: 16) {
			if visualDescriptor.numberedHasStick {
				stickModeSection(title: stickTitle, side: .left, center: nil)
			}
			if visualDescriptor.numberedHasHat {
				dpadDirectionCluster
			}
		}
		.frame(width: 240)
	}

	/// Buttons an unknown gamepad has past the ones the inferred mapping
	/// names, under the gamepad drawing in two columns like the system rows.
	var extraNumberedButtonsSection: some View {
		let buttons = visualDescriptor.extraNumberedButtons
		let half = (buttons.count + 1) / 2
		return VStack(alignment: .leading, spacing: 8) {
			Text("EXTRA BUTTONS")
				.font(.system(size: 10, weight: .bold))
				.foregroundColor(.secondary)
				.padding(.horizontal, 4)
			HStack(alignment: .top, spacing: 20) {
				VStack(alignment: .trailing, spacing: 8) {
					ForEach(buttons.prefix(half)) { referenceRow(for: $0) }
				}
				.frame(width: 220, alignment: .trailing)
				VStack(alignment: .leading, spacing: 8) {
					ForEach(buttons.dropFirst(half)) { referenceRow(for: $0) }
				}
				.frame(width: 220, alignment: .leading)
			}
		}
	}

	@ViewBuilder
	func numberedButtonGroup(_ buttons: [ControllerButton], title: String? = nil) -> some View {
		if let first = buttons.first?.hidButtonNumber, let last = buttons.last?.hidButtonNumber {
			referenceGroup(title: title ?? "Buttons \(first)–\(last)", buttons: buttons, rowSpacing: 8)
		}
	}
}

/// Minimap for a numbered-button joystick: one round key per button, eight
/// to a row, lit while held.
struct NumberedButtonPanelView: View {
	static let columns = 8
	static let keySize: CGFloat = 30
	static let spacing: CGFloat = 8

	static func previewSize(buttonCount: Int) -> CGSize {
		let rows = max(1, (buttonCount + columns - 1) / columns)
		let width = CGFloat(columns) * keySize + CGFloat(columns - 1) * spacing + 28
		let height = CGFloat(rows) * keySize + CGFloat(rows - 1) * spacing + 28
		return CGSize(width: width, height: height)
	}

	let buttons: [ControllerButton]
	let pressedButtons: Set<ControllerButton>
	var selectedButton: ControllerButton? = nil
	var swapSourceButton: ControllerButton? = nil
	var onButtonTap: (ControllerButton) -> Void = { _ in }
	var onButtonHover: (ControllerButton, Bool) -> Void = { _, _ in }
	var onSwapRequest: ((ControllerButton, ControllerButton) -> Void)?

	var body: some View {
		let grid = Array(repeating: GridItem(.fixed(Self.keySize), spacing: Self.spacing), count: Self.columns)
		LazyVGrid(columns: grid, spacing: Self.spacing) {
			ForEach(buttons, id: \.self) { button in
				key(button)
			}
		}
		.padding(14)
		.background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(white: 0.1)))
		.overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.08)))
		.frame(width: Self.previewSize(buttonCount: buttons.count).width)
	}

	private func key(_ button: ControllerButton) -> some View {
		let pressed = pressedButtons.contains(button)
		let active = pressed || selectedButton == button
		return Text("\(button.hidButtonNumber ?? 0)")
			.font(.system(size: 11, weight: .bold, design: .rounded))
			.foregroundStyle(active ? Color.white : Color.white.opacity(0.75))
			.frame(width: Self.keySize, height: Self.keySize)
			.background(Circle().fill(active ? Color.accentColor : Color(white: 0.24)))
			.overlay(Circle().stroke(Color.orange, lineWidth: 2.5).opacity(swapSourceButton == button ? 1 : 0))
			.scaleEffect(pressed ? 0.92 : 1)
			.contentShape(Circle())
			.controllerAnchor(button, role: .controller)
			.onTapGesture { onButtonTap(button) }
			.onHover { onButtonHover(button, $0) }
			.swappable(button, onSwap: onSwapRequest)
			.animation(.spring(response: 0.2, dampingFraction: 0.65), value: pressed)
	}
}

// MARK: - Azeron Cyborg

extension ControllerVisualView {
	var azeronCyborgLayout: some View {
		AzeronCyborgCalibrationReader { calibration in
			azeronCyborgLayout(calibration: calibration)
		}
	}

	/// Calibrated, the columns follow the hand: thumb keys (and leftovers)
	/// beside the drawing on the thumb side, the four fingers in a grid on the
	/// other side with each tower's keys on the same row. A left-hand unit is
	/// the mirror image.
	@ViewBuilder
	private func azeronCyborgLayout(calibration: AzeronCyborgCalibration) -> some View {
		let buttons = visualDescriptor.numberedButtons
		let unplaced = calibration.unplacedButtons(from: buttons)
		if calibration.isCalibrated {
			let leftHanded = calibration.isLeftHanded
			let thumbColumn = VStack(alignment: leftHanded ? .leading : .trailing, spacing: 16) {
				fingerGroup(.thumb, AzeronCyborgLayout.keys(for: .thumb).compactMap(calibration.button(for:)))
				numberedButtonGroup(unplaced, title: "Other Buttons")
			}
			.frame(width: 240)
			let fingers = azeronFingerGrid(calibration: calibration)
			HStack(alignment: .top, spacing: 28) {
				if leftHanded {
					fingers
					azeronCyborgCenter(calibration: calibration, buttons: buttons)
					thumbColumn
				} else {
					thumbColumn
					azeronCyborgCenter(calibration: calibration, buttons: buttons)
					fingers
				}
			}
			.padding(28)
		} else {
			let (left, right) = Self.numberedColumnSides(unplaced)
			HStack(alignment: .top, spacing: 28) {
				numberedColumns(left, alignment: .trailing)
				azeronCyborgCenter(calibration: calibration, buttons: buttons)
				numberedColumns(right, alignment: .leading)
			}
			.padding(28)
		}
	}

	private func azeronFingerGrid(calibration: AzeronCyborgCalibration) -> some View {
		let fingers = AzeronCyborgLayout.fingerOrder(leftHanded: calibration.isLeftHanded)
		let rows = AzeronCyborgLayout.fingerGridRows(fingers, value: calibration.button(for:))
		return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
			GridRow {
				ForEach(fingers, id: \.self) { finger in
					Text(LocalizedStringKey(finger.displayName))
						.textCase(.uppercase)
						.font(.system(size: 10, weight: .bold))
						.foregroundColor(.secondary)
						.padding(.horizontal, 4)
						.frame(width: 220, alignment: .leading)
				}
			}
			ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
				GridRow {
					ForEach(Array(row.enumerated()), id: \.offset) { _, button in
						if let button {
							referenceRow(for: button).frame(width: 220)
						} else {
							Color.clear.frame(width: 220, height: 1)
						}
					}
				}
			}
		}
	}

	private func azeronCyborgCenter(calibration: AzeronCyborgCalibration, buttons: [ControllerButton]) -> some View {
		VStack(spacing: 16) {
			layerScopeChip(nameMaxWidth: 120)
			AzeronCyborgStickReader(controllerService: controllerService) { stick in
				AzeronCyborgMinimapView(
					calibration: calibration,
					pressedButtons: Set(controllerService.activeButtons),
					stick: stick,
					selectedButton: selectedButton,
					swapSourceButton: swapFirstButton,
					onButtonTap: onButtonTap,
					onButtonHover: handleButtonHover,
					onSwapRequest: performSwap
				)
			}
			.accessibilityHidden(true)
			AzeronCyborgCalibrationBar(calibration: calibration, buttons: buttons)
			numberedStickAndDpad(stickTitle: "Thumbstick")
		}
		.frame(width: AzeronCyborgMinimapView.previewSize.width)
	}

	@ViewBuilder
	private func fingerGroup(_ finger: AzeronFinger, _ buttons: [ControllerButton]) -> some View {
		if !buttons.isEmpty {
			referenceGroup(title: finger.displayName, buttons: buttons, rowSpacing: 8)
		}
	}
}

/// Re-renders its content when the Cyborg calibration changes. The Buttons
/// tab's reference columns come from `ControllerVisualView` helpers, so they
/// can't observe the store themselves.
struct AzeronCyborgCalibrationReader<Content: View>: View {
	@ObservedObject var calibration = AzeronCyborgCalibration.shared
	@ViewBuilder let content: (AzeronCyborgCalibration) -> Content

	var body: some View {
		content(calibration)
	}
}

/// Feeds the live thumbstick position to the drawing without re-rendering
/// the whole Buttons tab at stick rate.
struct AzeronCyborgStickReader<Content: View>: View {
	let controllerService: ControllerService
	@ViewBuilder let content: (CGPoint) -> Content
	@State private var stick: CGPoint = .zero

	var body: some View {
		content(stick)
			.onReceive(controllerService.displayLeftStickSubject) { stick = $0 }
	}
}

