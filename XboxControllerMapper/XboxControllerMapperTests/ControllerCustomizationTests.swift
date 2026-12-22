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

	func testDeletingSharedLayoutRestoresBuiltInPreviewsWithoutChangingMappingsOrSelection() throws {
		let deleted = UUID()
		var active = try XCTUnwrap(profileManager.activeProfile)
		active.customControllerLayoutID = deleted
		active.pinnedControllerPreviewLayout = .dualSense
		active.buttonMappings[.a] = KeyMapping(keyCode: 12)
		profileManager.updateProfile(active)

		var editing = profileManager.createProfile(name: "Automatic")
		editing.customControllerLayoutID = deleted
		editing.controllerPreviewLayout = .xbox
		profileManager.updateProfile(editing)
		var untouched = profileManager.createProfile(name: "Separate")
		untouched.customControllerLayoutID = UUID()
		profileManager.updateProfile(untouched)
		profileManager.selectProfileForEditing(editing)

		profileManager.clearCustomControllerLayout(deleted)

		XCTAssertEqual(profileManager.activeProfileId, active.id)
		XCTAssertEqual(profileManager.editingProfileID, editing.id)
		XCTAssertNil(profileManager.activeProfile?.customControllerLayoutID)
		XCTAssertNil(profileManager.editingProfile?.customControllerLayoutID)
		XCTAssertEqual(profileManager.activeProfile?.controllerPreviewLayout, .dualSense)
		XCTAssertEqual(profileManager.activeProfile?.buttonMappings[.a]?.keyCode, 12)
		XCTAssertEqual(profileManager.editingProfile?.controllerPreviewLayout, profileManager.controllerPreviewSelection ?? .active)
		XCTAssertEqual(profileManager.profiles.first { $0.id == untouched.id }?.customControllerLayoutID, untouched.customControllerLayoutID)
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

	func testNeutralCheckUsesTheDeflectedDirectionAfterPreview() async {
		var profile = Profile(name: "Directional")
		profile.joystickSettings.leftStick.mode = .custom
		profile.joystickSettings.leftStick.customDeadzone = 0.2
		profile.joystickSettings.leftStick.cardinalDeadzones = ["left": 0.01, "right": 0.3]
		profileManager.setActiveProfile(profile)
		let preview = mappingEngine.beginInputPreview()
		defer { controllerService.setLeftStickForTesting(.zero) }
		controllerService.setLeftStickForTesting(CGPoint(x: -0.05, y: 0))
		mappingEngine.endInputPreview(preview)
		XCTAssertTrue(mappingEngine.waitingForNeutralInput)
		controllerService.setLeftStickForTesting(CGPoint(x: 0.05, y: 0))
		let resumed = await waitForCondition { self.mappingEngine.inputPreviewCount == 0 }
		XCTAssertTrue(resumed)
	}

	func testRecommendationsOnlyChangeTheProfileBeingEdited() throws {
		let running = try XCTUnwrap(profileManager.activeProfile)
		let editing = profileManager.createProfile(name: "Editing")
		profileManager.selectProfileForEditing(editing)
		profileManager.setMapping(KeyMapping(keyCode: 12), for: .a, in: profileManager.editingProfile)
		let swap = BindingRecommendation(type: .swap(button1: .a, button2: .b), priority: 10, actionDescription1: "Q")
		profileManager.applyRecommendations([swap], in: profileManager.editingProfile)
		XCTAssertEqual(profileManager.editingProfile?.buttonMappings[.b]?.keyCode, 12)
		XCTAssertEqual(profileManager.activeProfile, running)
	}

	func testMappingLabelModesUseTheHintAndActualAction() {
		let mapping = KeyMapping(keyCode: 0, hint: "Review card")
		XCTAssertEqual(MappingLabelMode.hints.label(for: mapping, in: nil).text, "Review card")
		XCTAssertEqual(MappingLabelMode.actions.label(for: mapping, in: nil).text, mapping.displayString)
		XCTAssertEqual(MappingLabelMode.both.label(for: mapping, in: nil).text, "Review card · \(mapping.displayString)")
	}
}

final class CustomControllerLayoutTests: XCTestCase {
	func testPanelOffsetsUseCombinedRegionAndLeaveUnplacedControlsInOrder() throws {
		let raw = """
		[
		  {"input":"a","x":0,"y":0,"width":0.2,"height":0.2,"group":"face"},
		  {"input":"b","x":0.4,"y":0.4,"width":0.2,"height":0.2,"panel":{"group":"face","dx":0.6,"dy":-0.1}},
		  {"input":"x","x":0.2,"y":0.2,"width":0.2,"height":0.2,"group":"face","panel":{"dx":0,"dy":0}},
		  {"input":"y","x":0,"y":0.8,"width":0.2,"height":0.2}
		]
		"""
		let controls = try JSONDecoder().decode([CustomControllerLayout.Control].self, from: Data(raw.utf8))
		let layout = CustomControllerLayout(version: 1, id: UUID(), name: "Grouped", image: Data(), controls: controls)
		let plan = layout.panelPlan
		XCTAssertEqual(plan.panels.count, 1)
		let panel = try XCTUnwrap(plan.panels.first)
		XCTAssertEqual(panel.inputs, [.a, .b, .x])
		XCTAssertEqual(panel.center.x, 0.9, accuracy: 0.001)
		XCTAssertEqual(panel.center.y, 0.2, accuracy: 0.001)
		XCTAssertEqual(plan.list.map(\.input), [.y])
	}

	func testCrowdedPanelsStayWithinCanvasAndClearOfArtworkAndOtherPanels() {
		let centers = [CGPoint(x: -20, y: 0.5), CGPoint(x: 20, y: 0.5)] +
			Array(repeating: CGPoint(x: 0.5, y: 0.5), count: 12)
		let sizes = [CGSize(width: 460, height: 300)] + centers.indices.map {
			CGSize(width: 220, height: $0.isMultiple(of: 2) ? 44 : 160)
		}
		let plan = CustomControllerPanelLayout(centers: centers).arrangement(sizes: sizes)
		XCTAssertEqual(plan.frames.count, sizes.count)
		XCTAssertLessThanOrEqual(plan.size.width, 924)
		let canvas = CGRect(origin: .zero, size: plan.size)
		for (i, frame) in plan.frames.enumerated() {
			XCTAssertTrue(canvas.contains(frame))
			for other in plan.frames.prefix(i) { XCTAssertFalse(frame.intersects(other)) }
		}
	}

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

		let legacy = try XCTUnwrap(library.installedLayouts().first)
		XCTAssertTrue(legacy.panelPlan.panels.isEmpty)
		XCTAssertEqual(legacy.panelPlan.list, legacy.controls)

		try writeLayout(x: 0.9)
		XCTAssertThrowsError(try library.importLayout(from: incoming))
		XCTAssertEqual(library.installedLayouts().map(\.id), [id])

		let original = try XCTUnwrap(library.installedLayouts().first)
		try writeLayout(x: 0.5)
		var pending: CustomControllerLayoutLibrary.Replacement?
		XCTAssertThrowsError(try library.importLayout(from: incoming)) { error in
			pending = error as? CustomControllerLayoutLibrary.Replacement
		}
		let revision = try XCTUnwrap(pending)
		XCTAssertEqual(library.installedLayouts(), [original])
		try writeLayout(x: 0.9) // Changing the source cannot change what was confirmed.
		try library.replace(revision)
		XCTAssertEqual(library.installedLayouts(), [revision.incoming])
		XCTAssertThrowsError(try library.delete(original))
		XCTAssertThrowsError(try library.replace(revision))
		try library.delete(revision.incoming)
		XCTAssertTrue(library.installedLayouts().isEmpty)
		try writeLayout(x: 0.1)
		XCTAssertEqual(try library.importLayout(from: incoming), original)
	}
}
