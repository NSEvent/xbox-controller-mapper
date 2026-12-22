import SwiftUI

struct StreamOverlayPreferences: Equatable {
	static let scaleKey = "streamOverlayScale"
	static let opacityKey = "streamOverlayOpacity"
	static let pinKey = "streamOverlayAlwaysOnTop"
	static let textKey = "streamOverlayTextOnly"
	static let scaleRange = 0.5...2.0
	static let opacityRange = 0.25...1.0

	let scale: Double
	let opacity: Double
	let alwaysOnTop: Bool
	let textOnly: Bool

	init(scale: Double = 1, opacity: Double = 1, alwaysOnTop: Bool = true, textOnly: Bool = false) {
		self.scale = scale.isFinite ? min(Self.scaleRange.upperBound, max(Self.scaleRange.lowerBound, scale)) : 1
		self.opacity = opacity.isFinite ? min(1, max(Self.opacityRange.lowerBound, opacity)) : 1
		self.alwaysOnTop = alwaysOnTop
		self.textOnly = textOnly
	}

	init(defaults: UserDefaults) {
		self.init(
			scale: defaults.object(forKey: Self.scaleKey) as? Double ?? 1,
			opacity: defaults.object(forKey: Self.opacityKey) as? Double ?? 1,
			alwaysOnTop: defaults.object(forKey: Self.pinKey) as? Bool ?? true,
			textOnly: defaults.bool(forKey: Self.textKey)
		)
	}

	var baseSize: CGSize { CGSize(width: 220, height: textOnly ? 36 : 200) }
	var size: CGSize { CGSize(width: baseSize.width * scale, height: baseSize.height * scale) }

	/// Preserve the upper left edge on resize. Clamp restored positions when
	/// screen resolution or the space taken up by the Dock changes.
	func frame(topLeft: CGPoint, on screen: CGRect) -> CGRect {
		let fit = min(1, screen.width / size.width, screen.height / size.height)
		let width = size.width * fit
		let height = size.height * fit
		let x = min(screen.maxX - width, max(screen.minX, topLeft.x))
		let y = min(screen.maxY - height, max(screen.minY, topLeft.y - height))
		return CGRect(x: x, y: y, width: width, height: height)
	}
}

struct StreamOverlaySettings: View {
	@AppStorage("streamOverlayEnabled") private var enabled = false
	@AppStorage(StreamOverlayPreferences.scaleKey) private var scale = 1.0
	@AppStorage(StreamOverlayPreferences.opacityKey) private var opacity = 1.0
	@AppStorage(StreamOverlayPreferences.pinKey) private var alwaysOnTop = true
	@AppStorage(StreamOverlayPreferences.textKey) private var textOnly = false

	private var settings: StreamOverlayPreferences {
		StreamOverlayPreferences(scale: scale, opacity: opacity, alwaysOnTop: alwaysOnTop, textOnly: textOnly)
	}

	var body: some View {
		Section("Stream Overlay") {
			Toggle("Show Stream Overlay", isOn: $enabled)
			Toggle("Text Only", isOn: $textOnly)
			Toggle("Keep on Top", isOn: $alwaysOnTop)
			HStack {
				Slider(value: $scale, in: StreamOverlayPreferences.scaleRange, step: 0.05) { Text("Size") }
				Text(settings.scale, format: .percent.precision(.fractionLength(0)))
					.monospacedDigit().frame(width: 52, alignment: .trailing)
			}
			HStack {
				Slider(value: $opacity, in: StreamOverlayPreferences.opacityRange, step: 0.05) { Text("Opacity") }
				Text(settings.opacity, format: .percent.precision(.fractionLength(0)))
					.monospacedDigit().frame(width: 52, alignment: .trailing)
			}
			HStack {
				Text("Drag the overlay to move it. Text Only shows held actions and the last shortcut without the controller diagram.")
					.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
				Spacer()
				Button("Reset") {
					scale = 1
					opacity = 1
					alwaysOnTop = true
					textOnly = false
				}.controlSize(.small)
			}
		}
		.onChange(of: settings) { _, updated in StreamOverlayManager.shared.apply(updated) }
	}
}
