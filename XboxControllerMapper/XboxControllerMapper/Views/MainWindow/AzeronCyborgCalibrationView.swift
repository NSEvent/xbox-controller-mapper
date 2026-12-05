import SwiftUI

/// Under the Cyborg drawing: start calibration, flip for a left-hand unit.
struct AzeronCyborgCalibrationBar: View {
	@ObservedObject var calibration: AzeronCyborgCalibration
	let buttons: [ControllerButton]
	@State private var showsCalibration = false

	var body: some View {
		VStack(spacing: 6) {
			HStack(spacing: 12) {
				Button(calibration.isCalibrated ? "Recalibrate Keys" : "Calibrate Keys") {
					showsCalibration = true
				}
				.controlSize(.small)
				Toggle("Left-hand unit", isOn: $calibration.isLeftHanded)
					.toggleStyle(.checkbox)
					.controlSize(.small)
			}
			if !calibration.isCalibrated {
				Text("Press each key once so the drawing shows which button it sends.")
					.font(.caption)
					.foregroundStyle(.secondary)
					.multilineTextAlignment(.center)
					.fixedSize(horizontal: false, vertical: true)
			}
		}
		// The sheet inherits the Buttons tab's ControllerService and
		// MappingEngine; the bar itself must not touch them, since previews
		// and render tests draw it without a MappingEngine.
		.sheet(isPresented: $showsCalibration) {
			AzeronCyborgCalibrationView(calibration: calibration, buttons: buttons)
		}
	}
}

/// Walks every key on the drawing: highlight it, wait for the numbered button
/// it sends, record it, move on. Edits a draft that only Done saves, so
/// Cancel, Escape or closing the window leave the calibration as it was.
/// Mapping is muted while this is open so presses only light the drawing,
/// never fire the profile's actions.
struct AzeronCyborgCalibrationView: View {
	let calibration: AzeronCyborgCalibration
	let buttons: [ControllerButton]
	@StateObject private var draft: AzeronCyborgCalibration
	@EnvironmentObject private var controllerService: ControllerService
	@EnvironmentObject private var mappingEngine: MappingEngine
	@Environment(\.dismiss) private var dismiss

	@State private var step = 0
	/// Draft assignments before each step, so Back undoes a capture fully,
	/// including a button it moved off an earlier key.
	@State private var history: [[String: Int]] = []
	@State private var previewToken: UUID?
	@State private var note: String?

	private let keys = AzeronCyborgLayout.keys

	init(calibration: AzeronCyborgCalibration, buttons: [ControllerButton]) {
		self.calibration = calibration
		self.buttons = buttons
		_draft = StateObject(wrappedValue: calibration.draft())
	}

	private var currentKey: AzeronCyborgKey? {
		keys.indices.contains(step) ? keys[step] : nil
	}

	var body: some View {
		VStack(spacing: 16) {
			Text("Calibrate Azeron Cyborg")
				.font(.title3.weight(.semibold))

			Group {
				if let key = currentKey {
					Text("Press **\(key.displayName)**")
				} else {
					Text("Done. \(draft.assignments.count) of \(keys.count) keys placed.")
				}
			}
			.font(.headline)

			Text(note ?? progressText)
				.font(.callout)
				.foregroundStyle(.secondary)
				.frame(height: 18)

			AzeronCyborgMinimapView(
				calibration: draft,
				pressedButtons: Set(controllerService.activeButtons),
				highlightedKeyID: currentKey?.id
			)

			Toggle("Left-hand unit", isOn: $draft.isLeftHanded)
				.toggleStyle(.checkbox)

			HStack {
				Button("Cancel", role: .cancel) { dismiss() }
					.keyboardShortcut(.cancelAction)
				Spacer()
				Button("Back") { goBack() }
					.disabled(history.isEmpty)
				Button("Skip Key") { advance() }
					.disabled(currentKey == nil)
				Button("Done") {
					calibration.adopt(draft)
					dismiss()
				}
				.keyboardShortcut(.defaultAction)
			}
		}
		.padding(24)
		.frame(width: AzeronCyborgMinimapView.previewSize.width + 120)
		.onAppear {
			if previewToken == nil { previewToken = mappingEngine.beginInputPreview() }
		}
		.onDisappear {
			if let previewToken { mappingEngine.endInputPreview(previewToken) }
			previewToken = nil
		}
		.onChange(of: controllerService.activeButtons) { old, new in
			capture(newlyPressed: new.subtracting(old))
		}
	}

	private var progressText: String {
		guard currentKey != nil else {
			let unplaced = draft.unplacedButtons(from: buttons).count
			return "\(unplaced) other buttons stay mappable under Other Buttons."
		}
		return "Key \(step + 1) of \(keys.count). Skip keys your Cyborg doesn't have."
	}

	private func capture(newlyPressed: Set<ControllerButton>) {
		guard let key = currentKey,
		      let button = newlyPressed.compactMap({ pressed in pressed.hidButtonNumber.map { (pressed, $0) } })
		          .min(by: { $0.1 < $1.1 })?.0 else { return }
		if let previous = draft.key(for: button), previous.id != key.id {
			note = "Button \(button.hidButtonNumber ?? 0) moved here from \(previous.displayName)."
		} else {
			note = nil
		}
		history.append(draft.assignments)
		draft.assign(button, to: key)
		step += 1
	}

	private func advance() {
		note = nil
		history.append(draft.assignments)
		step = min(step + 1, keys.count)
	}

	private func goBack() {
		guard let previous = history.popLast() else { return }
		note = nil
		draft.replaceAll(with: previous)
		step = max(step - 1, 0)
	}
}
