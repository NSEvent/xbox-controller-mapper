import AppKit
import SwiftUI
import XCTest
@testable import ControllerKeys

/// The Buttons tab's Cyborg columns follow the hand (feedback from the first
/// Cyborg owner, 2026-12-05), and its mapping tiles stay readable in Light Mode.
@MainActor
final class AzeronCyborgButtonsTabTests: XCTestCase {
	func testFingersRunInHandOrderAndMirrorForLeftHand() {
		XCTAssertEqual(AzeronCyborgLayout.fingerOrder(leftHanded: false), [.index, .middle, .ring, .pinky])
		XCTAssertEqual(AzeronCyborgLayout.fingerOrder(leftHanded: true), [.pinky, .ring, .middle, .index])
	}

	func testFingerGridLinesUpKeysAtTheSameTowerSlot() {
		let numbers = ["index.forward": 17, "pinky.forward": 14, "middle.top": 12, "index.outer": 5, "pinky.outer": 23]
		let rows = AzeronCyborgLayout.fingerGridRows(AzeronCyborgLayout.fingerOrder(leftHanded: false)) { numbers[$0.id] }

		XCTAssertEqual(rows.map { $0.map { $0 ?? 0 } }, [
			[17, 0, 0, 14],
			[0, 12, 0, 0],
			[5, 0, 0, 23],
		], "Fingertip keys share a row, empty slots stay blank, and slots nobody calibrated are dropped")
	}

	func testMappingTileCardTurnsLightInLightModeOnly() throws {
		let adaptive = try cardLuminance(adaptsToLightMode: true, scheme: .light)
		let darkCard = try cardLuminance(adaptsToLightMode: false, scheme: .light)
		let adaptiveInDark = try cardLuminance(adaptsToLightMode: true, scheme: .dark)

		XCTAssertGreaterThan(adaptive, 0.85, "Light Mode tiles need a light card under their dark text")
		XCTAssertLessThan(darkCard, 0.7, "Cards with hard-coded white text keep the dark look")
		XCTAssertEqual(adaptiveInDark, darkCard, accuracy: 0.02, "Dark Mode is unchanged")
	}

	/// The Buttons tab reads the shared calibration, so this borrows it and
	/// puts it back. Set CONTROLLERKEYS_RENDER_SNAPSHOT_DIR to look at it.
	func testCalibratedButtonsTabRendersInBothHandsAndSchemes() throws {
		let calibration = AzeronCyborgCalibration.shared
		let saved = (calibration.assignments, calibration.isLeftHanded)
		addTeardownBlock { @MainActor in
			calibration.replaceAll(with: saved.0)
			calibration.isLeftHanded = saved.1
		}
		calibration.replaceAll(with: Dictionary(uniqueKeysWithValues:
			AzeronCyborgLayout.keys.enumerated().map { ($1.id, $0 + 1) }))

		let service = ControllerService(enableHardwareMonitoring: false)
		Self.retainedServices.append(service)
		let directory = FileManager.default.temporaryDirectory
			.appendingPathComponent("AzeronCyborgButtonsTabTests-\(UUID().uuidString)", isDirectory: true)
		addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
		let manager = ProfileManager(configDirectoryOverride: directory)

		for leftHanded in [false, true] {
			calibration.isLeftHanded = leftHanded
			for scheme in [ColorScheme.light, .dark] {
				let renderer = ImageRenderer(content: ControllerVisualView(
					selectedButton: .constant(nil), selectedLayerId: nil,
					previewLayout: .azeronCyborg, onButtonTap: { _ in })
					.environmentObject(service).environmentObject(manager)
					.background(Color(white: scheme == .light ? 0.93 : 0.13))
					.environment(\.colorScheme, scheme))
				renderer.scale = 1
				let image = try XCTUnwrap(renderer.nsImage)
				XCTAssertLessThanOrEqual(image.size.width, 1800, "Calibrated Cyborg layout grew too wide")
				XCTAssertLessThanOrEqual(image.size.height, 820, "Calibrated Cyborg layout grew too tall")
				try writePNGIfRequested(image, name: "cyborg-tab-\(leftHanded ? "left" : "right")-\(scheme == .light ? "light" : "dark")")
			}
		}
	}

	private static var retainedServices: [ControllerService] = []

	private func writePNGIfRequested(_ image: NSImage, name: String) throws {
		guard let path = ProcessInfo.processInfo.environment["CONTROLLERKEYS_RENDER_SNAPSHOT_DIR"], !path.isEmpty else { return }
		let directory = URL(fileURLWithPath: path, isDirectory: true)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
		try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
			.write(to: directory.appendingPathComponent("\(name).png"))
	}

	/// Renders the card over a white window and samples its center.
	private func cardLuminance(adaptsToLightMode: Bool, scheme: ColorScheme) throws -> CGFloat {
		let card = GlassCardBackground(adaptsToLightMode: adaptsToLightMode)
			.frame(width: 80, height: 50)
			.padding(10)
			.background(Color.white)
			.environment(\.colorScheme, scheme)
		let renderer = ImageRenderer(content: card)
		renderer.scale = 1
		let image = try XCTUnwrap(renderer.nsImage)
		let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
		let color = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
		return (color.redComponent + color.greenComponent + color.blueComponent) / 3
	}
}
