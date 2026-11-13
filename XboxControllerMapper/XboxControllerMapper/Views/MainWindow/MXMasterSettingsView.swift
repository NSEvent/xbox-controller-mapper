import AppKit
import SwiftUI

/// MX Master settings: pointer DPI, per-wheel scroll direction and SmartShift,
/// written to the mouse over HID++ by `MXMasterInputService`. Values persist
/// globally in UserDefaults; an unset value leaves the mouse's own setting
/// alone. Button and wheel *actions* live in the Buttons tab like any other
/// controller.
struct MXMasterSettingsView: View {
	@EnvironmentObject private var controllerService: ControllerService

	@AppStorage(Config.mxMasterDPIKey) private var dpi: Int?
	@AppStorage(Config.mxMasterInvertVerticalWheelKey) private var invertVerticalWheel: Bool?
	@AppStorage(Config.mxMasterInvertThumbWheelKey) private var invertThumbWheel: Bool?
	@AppStorage(Config.mxMasterSmartShiftKey) private var smartShift: Int?

	@State private var optionsPlusRunning = false

	var body: some View {
		Form {
			Section("Status") {
				Label(
					controllerService.isMXMasterConnected ? "MX Master connected" : "No MX Master 3 / 3S found",
					systemImage: controllerService.isMXMasterConnected ? "checkmark.circle.fill" : "computermouse"
				)
				.foregroundStyle(controllerService.isMXMasterConnected ? Color.green : .secondary)

				if optionsPlusRunning {
					Label("Logi Options+ is running. It reprograms the same buttons and settings, so quit it while ControllerKeys manages the mouse.", systemImage: "exclamationmark.triangle.fill")
						.font(.system(size: 12))
						.foregroundStyle(.orange)
						.fixedSize(horizontal: false, vertical: true)
				}

				Text("Map left and right click, the middle, back, forward, gesture and mode-shift buttons, and each direction of both wheels in the Buttons tab (MX Master 3 layout). A button with nothing mapped keeps doing what it normally does, and the pointer is never taken over. Remapping left or right click needs Accessibility. Turning mapping off hands every control back to the mouse.")
					.font(.system(size: 11))
					.foregroundStyle(.tertiary)
					.fixedSize(horizontal: false, vertical: true)
			}

			Section("Pointer") {
				Toggle("Set pointer sensitivity", isOn: dpiOverrideEnabled)
					.help("Writes the sensor DPI to the mouse. Off leaves the mouse's current DPI alone.")
				if let dpi {
					SliderRow(
						label: "Sensitivity",
						value: Binding(
							get: { Double(dpi) },
							set: { self.dpi = MXMasterSettings.clampedDPI(Int($0)) }
						),
						range: Double(MXMasterSettings.dpiRange.lowerBound)...Double(MXMasterSettings.dpiRange.upperBound),
						description: "Sensor resolution in DPI. Higher moves the pointer farther per inch. The MX Master 3 tops out at 4000; the 3S at 8000.",
						specifier: "%.0f DPI"
					)
				}
			}

			Section("Scrolling") {
				Picker("Main wheel direction", selection: $invertVerticalWheel) {
					Text("Mouse default").tag(Bool?.none)
					Text("Standard").tag(Bool?.some(false))
					Text("Reversed").tag(Bool?.some(true))
				}
				Picker("Thumb wheel direction", selection: $invertThumbWheel) {
					Text("Mouse default").tag(Bool?.none)
					Text("Standard").tag(Bool?.some(false))
					Text("Reversed").tag(Bool?.some(true))
				}
				Text("Reverses each wheel on the mouse itself, on top of macOS natural scrolling, which flips every mouse and trackpad together.")
					.font(.system(size: 11))
					.foregroundStyle(.tertiary)
					.fixedSize(horizontal: false, vertical: true)
			}

			Section("SmartShift") {
				Picker("Ratchet mode", selection: smartShiftMode) {
					Text("Mouse default").tag(SmartShiftMode.mouseDefault)
					Text("Always ratchet").tag(SmartShiftMode.alwaysRatchet)
					Text("Free spin when flicked").tag(SmartShiftMode.automatic)
				}
				if let smartShift, smartShift > 0 {
					SliderRow(
						label: "Free-spin threshold",
						value: Binding(
							get: { Double(smartShift) },
							set: { self.smartShift = Int($0.rounded()) }
						),
						range: Double(MXMasterSettings.smartShiftRange.lowerBound)...Double(MXMasterSettings.smartShiftRange.upperBound),
						description: "How fast you must spin the wheel before it releases into free spin. Higher needs a harder flick.",
						specifier: "%.0f"
					)
				}
			}
		}
		.formStyle(.grouped)
		.onAppear(perform: refreshOptionsPlusStatus)
		.onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
			refreshOptionsPlusStatus()
		}
		.onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
			refreshOptionsPlusStatus()
		}
	}

	private var dpiOverrideEnabled: Binding<Bool> {
		Binding(
			get: { dpi != nil },
			set: { dpi = $0 ? 1000 : nil }
		)
	}

	private enum SmartShiftMode: Hashable {
		case mouseDefault, alwaysRatchet, automatic
	}

	private var smartShiftMode: Binding<SmartShiftMode> {
		Binding(
			get: {
				guard let smartShift else { return .mouseDefault }
				return smartShift == 0 ? .alwaysRatchet : .automatic
			},
			set: { mode in
				switch mode {
				case .mouseDefault: smartShift = nil
				case .alwaysRatchet: smartShift = 0
				case .automatic: smartShift = 10
				}
			}
		)
	}

	private func refreshOptionsPlusStatus() {
		optionsPlusRunning = NSWorkspace.shared.runningApplications.contains {
			$0.bundleIdentifier?.hasPrefix("com.logi.optionsplus") == true
				|| $0.localizedName?.localizedCaseInsensitiveContains("logioptionsplus") == true
		}
	}
}
