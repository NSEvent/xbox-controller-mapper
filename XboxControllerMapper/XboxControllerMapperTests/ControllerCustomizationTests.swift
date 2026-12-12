import AppKit
import XCTest
@testable import ControllerKeys

@MainActor
final class ControllerCustomizationTests: MappingEngineTestCase {
	func testLayoutsStayPinnedAcrossProfileSwitchesAndControllerActivity() throws {
		profileManager.bindControllerPreview(to: controllerService)
		let first = try XCTUnwrap(profileManager.activeProfile)
		let second = profileManager.createProfile(name: "Second controller")
		let automatic = profileManager.createProfile(name: "Follow hardware")

		profileManager.setControllerPreviewPin(.dualSense, in: first)
		profileManager.setControllerPreviewPin(.xbox, in: second)
		controllerService.recordPreviewActivity(.footPedal)

		XCTAssertEqual(profileManager.activeProfile?.controllerPreviewLayout, .dualSense)
		profileManager.setActiveProfile(second, isAutomatic: true)
		XCTAssertEqual(profileManager.activeProfile?.controllerPreviewLayout, .xbox)
		controllerService.recordPreviewActivity(.xiaomiRemote)
		XCTAssertEqual(profileManager.activeProfile?.controllerPreviewLayout, .xbox)
		profileManager.setActiveProfile(automatic)
		XCTAssertEqual(profileManager.activeProfile?.controllerPreviewLayout, .xiaomiRemote)
		profileManager.setActiveProfile(first)
		profileManager.setControllerPreviewPin(nil, in: profileManager.activeProfile)
		XCTAssertEqual(profileManager.activeProfile?.controllerPreviewLayout, .xiaomiRemote)
	}

	func testEditorKeepsItsProfileAcrossAutomaticActivationAndSavesOnlyThere() throws {
		let initial = try XCTUnwrap(profileManager.activeProfile)
		let edited = profileManager.createProfile(name: "Editing")
		let automatic = profileManager.createProfile(name: "Automatically linked")
		profileManager.selectProfileForEditing(edited)

		XCTAssertEqual(profileManager.activeProfileId, initial.id)
		XCTAssertEqual(profileManager.editingProfileID, edited.id)

		var scope = MappingEditorScope()
		scope.begin(profileId: profileManager.editingProfileID)
		profileManager.setActiveProfile(automatic, isAutomatic: true)
		XCTAssertTrue(scope.canSave(to: profileManager.editingProfileID))
		profileManager.setMapping(KeyMapping(keyCode: 12), for: .a, in: profileManager.editingProfile)

		XCTAssertEqual(profileManager.activeProfileId, automatic.id)
		XCTAssertEqual(profileManager.editingProfile?.buttonMappings[.a]?.keyCode, 12)
		XCTAssertNil(profileManager.activeProfile?.buttonMappings[.a])
	}

	func testExplicitlyOpeningAPreviouslyLoadedProfileKeepsItsLatestEdits() throws {
		profileManager.bindControllerPreview(to: controllerService)
		let stale = profileManager.createProfile(name: "Saved profile")
		profileManager.selectProfileForEditing(stale)
		profileManager.setMapping(KeyMapping(keyCode: 12), for: .a, in: profileManager.editingProfile)
		let other = profileManager.createProfile(name: "Other profile")
		profileManager.selectProfileForEditing(other)

		profileManager.activateAndEditProfile(stale)

		XCTAssertEqual(profileManager.editingProfileID, stale.id)
		XCTAssertEqual(profileManager.activeProfileId, stale.id)
		XCTAssertEqual(profileManager.activeProfile?.buttonMappings[.a]?.keyCode, 12)
		XCTAssertEqual(profileManager.profiles.first(where: { $0.id == stale.id })?.buttonMappings[.a]?.keyCode, 12)
	}

	func testMappingLabelModesUseTheHintAndActualAction() {
		let mapping = KeyMapping(keyCode: 0, hint: "Review card")
		XCTAssertEqual(MappingLabelMode.hints.label(for: mapping, in: nil).text, "Review card")
		XCTAssertEqual(MappingLabelMode.actions.label(for: mapping, in: nil).text, mapping.displayString)
		XCTAssertEqual(MappingLabelMode.both.label(for: mapping, in: nil).text, "Review card · \(mapping.displayString)")
	}
}

final class CustomControllerLayoutTests: XCTestCase {
	func testValidLayoutImportsAndInvalidRegionsStayOutOfLibrary() throws {
		let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
		addTeardownBlock { try FileManager.default.removeItem(at: temporary) }

		let incoming = temporary.appendingPathComponent("incoming.json")
		let library = CustomControllerLayoutLibrary(directory: temporary.appendingPathComponent("library"))
		let bitmap = try XCTUnwrap(NSBitmapImageRep(
			bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
			samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
		))
		let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
		let id = UUID()

		func writeLayout(x: Double) throws {
			let object: [String: Any] = [
				"version": 1, "id": id.uuidString, "name": "Test layout",
				"image": png.base64EncodedString(),
				"controls": [["input": "a", "x": x, "y": 0.1, "width": 0.2, "height": 0.2]]
			]
			try JSONSerialization.data(withJSONObject: object).write(to: incoming, options: .atomic)
		}

		try writeLayout(x: 0.1)
		XCTAssertEqual(try library.importLayout(from: incoming).id, id)
		XCTAssertEqual(library.installedLayouts().first?.controls.first?.input, .a)

		try writeLayout(x: 0.9)
		XCTAssertThrowsError(try library.importLayout(from: incoming))
		XCTAssertEqual(library.installedLayouts().map(\.id), [id])
	}
}
