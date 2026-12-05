import AppKit
import SwiftUI
import XCTest
@testable import ControllerKeys

@MainActor
final class ControllerVisualRenderingTests: XCTestCase {
	private static var retainedControllerServices: [ControllerService] = []

	func testLayerOverrideHighlightsStickWellFaceButtonAndDpadDirection() throws {
		let service = ControllerService(enableHardwareMonitoring: false)
		Self.retainedControllerServices.append(service)
		let style = ControllerMinimapStyle.xbox
		let size = style.previewSize
		let overrides: Set<ControllerButton> = [.leftThumbstick, .a, .dpadUp]
		let image = try render(
			ControllerAnalogOverlay(
				controllerService: service,
				descriptor: ControllerVisualDescriptor.resolved(previewLayout: .xbox, using: service),
				onButtonTap: { _ in },
				overrideColorForButton: { overrides.contains($0) ? Color.cyan : nil }
			)
			.frame(width: size.width, height: size.height).background(Color.black),
			size: size, label: "layer overrides"
		)
		let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
		func cyanPixels(center: CGPoint, inner: CGFloat = 0, outer: CGFloat) -> Int {
			let cx = center.x * size.width, cy = center.y * size.height
			var count = 0
			for y in max(0, Int(cy - outer))..<min(bitmap.pixelsHigh, Int(cy + outer + 1)) {
				for x in max(0, Int(cx - outer))..<min(bitmap.pixelsWide, Int(cx + outer + 1)) {
					let distance = hypot(CGFloat(x) - cx, CGFloat(y) - cy)
					guard distance >= inner, distance <= outer,
						let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
					if color.greenComponent > 0.45, color.blueComponent > 0.6,
						color.redComponent < 0.4 { count += 1 }
				}
			}
			return count
		}
		let wellRadius = size.width * XboxMinimapLayout.stickWellSize / 2
		XCTAssertGreaterThan(cyanPixels(center: XboxMinimapLayout.leftStick,
			inner: wellRadius - 4, outer: wellRadius + 3), 20, "Outline belongs on the stick well")
		XCTAssertEqual(cyanPixels(center: XboxMinimapLayout.leftStick, outer: wellRadius * 0.6), 0,
			"The cap must remain unoutlined")
		XCTAssertEqual(cyanPixels(center: XboxMinimapLayout.rightStick, outer: wellRadius + 3), 0,
			"Inherited stick must not receive an override border")
		let dpadUp = CGPoint(x: XboxMinimapLayout.dpad.x,
			y: XboxMinimapLayout.dpad.y - size.width * XboxMinimapLayout.dpadSize * 0.25 / size.height)
		let dpadDown = CGPoint(x: XboxMinimapLayout.dpad.x,
			y: XboxMinimapLayout.dpad.y + size.width * XboxMinimapLayout.dpadSize * 0.40 / size.height)
		XCTAssertGreaterThan(cyanPixels(center: dpadUp, outer: size.width * 0.05), 8)
		XCTAssertEqual(cyanPixels(center: dpadDown, outer: size.width * 0.018), 0)
		let faceA = CGPoint(x: XboxMinimapLayout.faceCluster.x,
			y: XboxMinimapLayout.faceCluster.y + size.width * XboxMinimapLayout.faceButtonOffset / size.height)
		XCTAssertGreaterThan(cyanPixels(center: faceA, outer: size.width * 0.04), 10)
		try writePNGIfRequested(image, name: "layer-overrides-wells-dpad-face")
	}

	func testJonInspiredProfileRendersEachSelectedLayer() throws {
		let root = URL(fileURLWithPath: #filePath)
			.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
		let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
		let source = try decoder.decode(Profile.self, from: Data(contentsOf:
			root.appendingPathComponent("community-profiles/AeroSpace & Codex.json")))
		let service = ControllerService(enableHardwareMonitoring: false)
		Self.retainedControllerServices.append(service)
		let manager = ProfileManager(configDirectoryOverride: temporaryConfigDirectory(for: .xbox))
		let profile = manager.importFetchedProfile(source)
		manager.setActiveProfile(profile)
		for layer in [nil] + profile.layers.map(Optional.some) {
			let image = try render(
				ControllerVisualView(selectedButton: .constant(nil), selectedLayerId: layer?.id,
					previewLayout: .xbox, onButtonTap: { _ in })
					.environmentObject(service).environmentObject(manager)
					.frame(width: 1400, height: 900).padding(24)
					.background(Color(NSColor.windowBackgroundColor)),
				size: CGSize(width: 1448, height: 948), label: layer?.name ?? "Base"
			)
			XCTAssertGreaterThan(try sampledStats(from: image).foregroundSamples, 250)
			try writePNGIfRequested(image, name: "jon-inspired-\(layer?.name ?? "base")")
		}
	}

	func testAllControllerLayoutsRenderVisibleCanvas() throws {
		for layout in ControllerPreviewLayout.concreteLayouts {
			let image = try renderControllerCanvas(layout)
			let stats = try sampledStats(from: image)

			XCTAssertGreaterThanOrEqual(stats.width, 1100, "\(layout.rawValue) rendered too narrow")
			XCTAssertGreaterThanOrEqual(stats.height, 700, "\(layout.rawValue) rendered too short")
			XCTAssertGreaterThan(stats.distinctColorBuckets, 20, "\(layout.rawValue) rendered mostly blank")
			XCTAssertGreaterThan(stats.foregroundSamples, 250, "\(layout.rawValue) has too little foreground content")
			XCTAssertGreaterThan(stats.foregroundBounds.width, 300, "\(layout.rawValue) foreground is too narrow")
			XCTAssertGreaterThan(stats.foregroundBounds.height, 180, "\(layout.rawValue) foreground is too short")

			try writePNGIfRequested(image, name: "canvas-\(layout.rawValue)")
		}
	}

	func testAllPairingMinimapsRenderVisibleForeground() throws {
		for layout in ControllerPreviewLayout.concreteLayouts {
			let image = try renderPairingMinimap(layout)
			let stats = try sampledStats(from: image)
			let expectations = minimapExpectations(for: layout)

			XCTAssertGreaterThan(stats.distinctColorBuckets, 10, "\(layout.rawValue) minimap rendered mostly blank")
			XCTAssertGreaterThan(
				stats.foregroundSamples,
				expectations.minForegroundSamples,
				"\(layout.rawValue) minimap has too little foreground content"
			)
			XCTAssertGreaterThan(
				stats.foregroundBounds.width,
				expectations.minForegroundWidth,
				"\(layout.rawValue) minimap foreground is too narrow"
			)
			XCTAssertGreaterThan(
				stats.foregroundBounds.height,
				expectations.minForegroundHeight,
				"\(layout.rawValue) minimap foreground is too short"
			)

			try writePNGIfRequested(image, name: "minimap-\(layout.rawValue)")
		}
	}

	func testCalibratedAzeronCyborgRendersInBothHands() throws {
		let suite = "ControllerVisualRenderingTests.azeron"
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
		defaults.removePersistentDomain(forName: suite)
		defer { defaults.removePersistentDomain(forName: suite) }
		let calibration = AzeronCyborgCalibration(defaults: defaults)
		for (index, key) in AzeronCyborgLayout.keys.enumerated() {
			calibration.assign(try XCTUnwrap(ControllerButton.hidButton(number: index + 1)), to: key)
		}

		let size = AzeronCyborgMinimapView.previewSize
		for leftHanded in [false, true] {
			calibration.isLeftHanded = leftHanded
			let image = try render(
				AzeronCyborgMinimapView(
					calibration: calibration,
					pressedButtons: [.hidButton5, .dpadUp],
					stick: CGPoint(x: 0.6, y: 0.4)
				)
				.background(Color.black),
				size: size, label: leftHanded ? "cyborg left" : "cyborg right"
			)
			let stats = try sampledStats(from: image)
			XCTAssertGreaterThan(stats.foregroundSamples, 250)
			XCTAssertGreaterThan(stats.foregroundBounds.width, 250)
			try writePNGIfRequested(image, name: "azeron-cyborg-calibrated-\(leftHanded ? "left" : "right")")
		}
	}

	/// The Buttons tab scales the canvas to fit its natural size, so a
	/// 32-button layout must grow wide rather than tall.
	func testNumberedLayoutsKeepAGamepadLikeNaturalHeight() throws {
		for layout in [ControllerPreviewLayout.hidJoystick, .azeronCyborg] {
			let controllerService = ControllerService(enableHardwareMonitoring: false)
			Self.retainedControllerServices.append(controllerService)
			let renderer = ImageRenderer(content: ControllerVisualView(
				selectedButton: .constant(nil),
				selectedLayerId: nil,
				previewLayout: layout,
				onButtonTap: { _ in }
			)
			.environmentObject(controllerService)
			.environmentObject(ProfileManager(configDirectoryOverride: temporaryConfigDirectory(for: layout)))
			.background(Color(NSColor.windowBackgroundColor)))
			renderer.scale = 1
			let image = try XCTUnwrap(renderer.nsImage, "\(layout.rawValue) did not render")

			XCTAssertLessThanOrEqual(image.size.height, 820, "\(layout.rawValue) natural height")
			XCTAssertLessThanOrEqual(image.size.width, 1800, "\(layout.rawValue) natural width")
			try writePNGIfRequested(image, name: "natural-\(layout.rawValue)")
		}
	}

	func testNoControllerChooserRendersVisibleCompactGrid() throws {
		let image = try renderPairingChooser()
		let stats = try sampledStats(from: image)

		XCTAssertGreaterThan(stats.distinctColorBuckets, 12, "Pairing chooser rendered mostly blank")
		XCTAssertGreaterThan(stats.foregroundSamples, 500, "Pairing chooser has too little foreground content")
		XCTAssertGreaterThan(stats.foregroundBounds.width, 420, "Pairing chooser foreground is too narrow")
		XCTAssertGreaterThan(stats.foregroundBounds.height, 240, "Pairing chooser foreground is too short")

		try writePNGIfRequested(image, name: "pairing-chooser-compact")
	}

	private func renderControllerCanvas(_ layout: ControllerPreviewLayout) throws -> NSImage {
		let controllerService = ControllerService(enableHardwareMonitoring: false)
		Self.retainedControllerServices.append(controllerService)
		let profileManager = ProfileManager(configDirectoryOverride: temporaryConfigDirectory(for: layout))
		let content = ControllerVisualView(
			selectedButton: .constant(nil),
			selectedLayerId: nil,
			previewLayout: layout,
			onButtonTap: { _ in }
		)
		.environmentObject(controllerService)
		.environmentObject(profileManager)

		return try render(
			content
				.frame(width: 1120, height: 720)
				.padding(24)
				.background(Color(NSColor.windowBackgroundColor)),
			size: CGSize(width: 1168, height: 768),
			label: layout.rawValue
		)
	}

	private func renderPairingMinimap(_ layout: ControllerPreviewLayout) throws -> NSImage {
		let controllerService = ControllerService(enableHardwareMonitoring: false)
		let pressedButtons = layout.pairingGuide?.pairingButtons ?? []
		controllerService.activeButtons = pressedButtons
		Self.retainedControllerServices.append(controllerService)

		let content = StaticControllerMinimapPreview(
			controllerService: controllerService,
			descriptor: ControllerVisualDescriptor.resolved(previewLayout: layout, using: controllerService),
			pressedButtons: pressedButtons,
			targetWidth: 280,
			remoteTargetHeight: 320
		)

		return try render(
			content
				.frame(width: 420, height: 420)
				.background(Color(NSColor.windowBackgroundColor)),
			size: CGSize(width: 420, height: 420),
			label: "\(layout.rawValue) minimap"
		)
	}

	private func renderPairingChooser() throws -> NSImage {
		let content = ControllerPairingHintView(previewLayout: .active, onSelectLayout: { _ in })

		return try render(
			content
				.frame(width: 560)
				.padding(20)
				.background(Color(NSColor.windowBackgroundColor)),
			size: CGSize(width: 600, height: 430),
			label: "pairing chooser"
		)
	}

	private func render<Content: View>(_ content: Content, size: CGSize, label: String) throws -> NSImage {
		let renderer = ImageRenderer(content: content)
		renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
		renderer.scale = 1

		return try XCTUnwrap(renderer.nsImage, "\(label) did not produce an NSImage")
	}

	private func temporaryConfigDirectory(for layout: ControllerPreviewLayout) -> URL {
		let directory = FileManager.default.temporaryDirectory
			.appendingPathComponent("ControllerVisualRenderingTests-\(layout.rawValue)-\(UUID().uuidString)", isDirectory: true)
		addTeardownBlock {
			try? FileManager.default.removeItem(at: directory)
		}
		return directory
	}

	private func sampledStats(from image: NSImage) throws -> RenderStats {
		let tiffData = try XCTUnwrap(image.tiffRepresentation, "Rendered image has no TIFF representation")
		let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiffData), "Rendered image could not be decoded")
		let background = try XCTUnwrap(bitmap.colorAt(x: 0, y: 0), "Rendered image has no background sample")
		var foregroundSamples = 0
		var colorBuckets = Set<Int>()
		var minForegroundX = Int.max
		var minForegroundY = Int.max
		var maxForegroundX = Int.min
		var maxForegroundY = Int.min
		let xStride = max(1, bitmap.pixelsWide / 96)
		let yStride = max(1, bitmap.pixelsHigh / 72)

		for y in stride(from: 0, to: bitmap.pixelsHigh, by: yStride) {
			for x in stride(from: 0, to: bitmap.pixelsWide, by: xStride) {
				guard let color = bitmap.colorAt(x: x, y: y), color.alphaComponent > 0.05 else { continue }
				colorBuckets.insert(Self.bucket(color))
				guard Self.colorDistance(color, background) > 0.03 else { continue }

				foregroundSamples += 1
				minForegroundX = min(minForegroundX, x)
				minForegroundY = min(minForegroundY, y)
				maxForegroundX = max(maxForegroundX, x)
				maxForegroundY = max(maxForegroundY, y)
			}
		}

		return RenderStats(
			width: bitmap.pixelsWide,
			height: bitmap.pixelsHigh,
			foregroundSamples: foregroundSamples,
			foregroundBounds: foregroundSamples > 0
				? CGRect(
					x: minForegroundX,
					y: minForegroundY,
					width: maxForegroundX - minForegroundX + 1,
					height: maxForegroundY - minForegroundY + 1
				)
				: .zero,
			distinctColorBuckets: colorBuckets.count
		)
	}

	private static func bucket(_ color: NSColor) -> Int {
		let rgb = color.usingColorSpace(.deviceRGB) ?? color
		let r = Int((rgb.redComponent * 31).rounded())
		let g = Int((rgb.greenComponent * 31).rounded())
		let b = Int((rgb.blueComponent * 31).rounded())
		let a = Int((rgb.alphaComponent * 31).rounded())
		return (r << 15) | (g << 10) | (b << 5) | a
	}

	private static func colorDistance(_ lhs: NSColor, _ rhs: NSColor) -> CGFloat {
		let left = lhs.usingColorSpace(.deviceRGB) ?? lhs
		let right = rhs.usingColorSpace(.deviceRGB) ?? rhs
		return max(
			abs(left.redComponent - right.redComponent),
			abs(left.greenComponent - right.greenComponent),
			abs(left.blueComponent - right.blueComponent),
			abs(left.alphaComponent - right.alphaComponent)
		)
	}

	private func minimapExpectations(for layout: ControllerPreviewLayout) -> RenderExpectations {
		if layout == .appleTVRemote || layout == .xiaomiRemote {
			return RenderExpectations(
				minForegroundSamples: 80,
				minForegroundWidth: 45,
				minForegroundHeight: 220
			)
		}

		return RenderExpectations(
			minForegroundSamples: 120,
			minForegroundWidth: 150,
			minForegroundHeight: 70
		)
	}

	private func writePNGIfRequested(_ image: NSImage, name: String) throws {
		guard let directoryPath = ProcessInfo.processInfo.environment["CONTROLLERKEYS_RENDER_SNAPSHOT_DIR"],
			  !directoryPath.isEmpty else { return }

		let directory = URL(fileURLWithPath: directoryPath, isDirectory: true)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

		let tiffData = try XCTUnwrap(image.tiffRepresentation, "Rendered image has no TIFF representation")
		let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiffData), "Rendered image could not be decoded")
		let pngData = try XCTUnwrap(
			bitmap.representation(using: .png, properties: [:]),
			"Rendered image could not be encoded as PNG"
		)
		try pngData.write(to: directory.appendingPathComponent("\(name).png"))
	}
}

private struct RenderStats {
	let width: Int
	let height: Int
	let foregroundSamples: Int
	let foregroundBounds: CGRect
	let distinctColorBuckets: Int
}

private struct RenderExpectations {
	let minForegroundSamples: Int
	let minForegroundWidth: CGFloat
	let minForegroundHeight: CGFloat
}

private struct StaticControllerMinimapPreview: View {
	let controllerService: ControllerService
	let descriptor: ControllerVisualDescriptor
	let pressedButtons: Set<ControllerButton>
	let targetWidth: CGFloat
	let remoteTargetHeight: CGFloat

	var body: some View {
		Group {
			if descriptor.isXiaomiRemote {
				xiaomiRemoteMinimap
			} else if descriptor.isBeamdeskHands {
				beamdeskHandsMinimap
			} else if descriptor.isS29Ring {
				s29RingMinimap
			} else if descriptor.isFootPedal {
				footPedalMinimap
			} else if descriptor.isAzeronCyborg {
				scaled(AzeronCyborgMinimapView(calibration: .shared, pressedButtons: pressedButtons),
					size: AzeronCyborgMinimapView.previewSize)
			} else if descriptor.isHIDJoystick {
				scaled(NumberedButtonPanelView(buttons: descriptor.numberedButtons, pressedButtons: pressedButtons),
					size: NumberedButtonPanelView.previewSize(buttonCount: descriptor.numberedButtons.count))
			} else if descriptor.isOuraRing {
				ouraRingMinimap
			} else if descriptor.isAppleTVRemote {
				appleTVRemoteMinimap
			} else {
				gamepadMinimap
			}
		}
		.allowsHitTesting(false)
		.accessibilityHidden(true)
	}

	private var gamepadMinimap: some View {
		let style = descriptor.minimapStyle ?? .xbox
		let size = style.previewSize
		let scale = targetWidth / size.width

		return ZStack {
			ControllerBodyView(style: style)
				.frame(width: size.width, height: size.height)

			ControllerAnalogOverlay(
				controllerService: controllerService,
				descriptor: descriptor,
				onButtonTap: { _ in },
				overrideColorForButton: { pressedButtons.contains($0) ? Color.accentColor : nil }
			)
			.frame(width: size.width, height: size.height)
		}
		.frame(width: size.width, height: size.height)
		.scaleEffect(scale)
		.frame(width: targetWidth, height: (size.height * scale).rounded())
	}

	private var xiaomiRemoteMinimap: some View {
		let size = XiaomiRemoteMinimapView.previewSize
		let scale = remoteTargetHeight / size.height
		return XiaomiRemoteMinimapView(pressedButtons: pressedButtons)
			.scaleEffect(scale).frame(width: (size.width * scale).rounded(), height: remoteTargetHeight)
	}

	private func scaled(_ view: some View, size: CGSize) -> some View {
		let scale = targetWidth / size.width
		return view
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: targetWidth, height: (size.height * scale).rounded())
	}

	private var footPedalMinimap: some View {
		let size = FootPedalMinimapView.previewSize
		let scale = targetWidth / size.width

		return FootPedalMinimapView(pressedButtons: pressedButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: targetWidth, height: (size.height * scale).rounded())
	}

	private var s29RingMinimap: some View {
		let size = S29RingMinimapView.previewSize
		let scale = targetWidth / size.width

		return S29RingMinimapView(pressedButtons: pressedButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: targetWidth, height: (size.height * scale).rounded())
	}

	private var beamdeskHandsMinimap: some View {
		let size = BeamdeskHandsMinimapView.previewSize
		let scale = targetWidth / size.width

		return BeamdeskHandsMinimapView(pressedButtons: pressedButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: targetWidth, height: (size.height * scale).rounded())
	}

	private var appleTVRemoteMinimap: some View {
		let size = AppleTVRemoteMinimapView.previewSize
		let scale = remoteTargetHeight / size.height

		return AppleTVRemoteMinimapView(controllerService: controllerService)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: (size.width * scale).rounded(), height: remoteTargetHeight)
	}

	private var ouraRingMinimap: some View {
		let size = OuraRingMinimapView.previewSize
		let scale = targetWidth / size.width

		return OuraRingMinimapView(isTapPressed: pressedButtons.contains { $0.isOuraRingOnly })
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: targetWidth, height: (size.height * scale).rounded())
	}
}
