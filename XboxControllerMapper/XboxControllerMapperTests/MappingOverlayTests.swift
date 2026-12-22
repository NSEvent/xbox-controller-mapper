import CoreGraphics
import XCTest
@testable import ControllerKeys

final class MappingOverlayTests: MappingEngineTestCase {
	@MainActor
	func testLegacyProfilesDefaultOffAndModeSurvivesSave() throws {
		let legacy = #"{"id":"00000000-0000-0000-0000-000000000001","name":"Legacy"}"#
		var profile = try JSONDecoder().decode(Profile.self, from: Data(legacy.utf8))
		XCTAssertEqual(profile.mappingOverlayMode, .off)
		XCTAssertEqual(profile.mappingOverlayPosition, .bottomLeft)
		let original = profile
		for mode in [MappingOverlayMode.activeLayer, .cheatSheet] {
			profile.mappingOverlayMode = mode
			XCTAssertNotEqual(profile, original)
			let decoded = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(profile))
			XCTAssertEqual(decoded.mappingOverlayMode, mode)
		}
	}

	func testNinePositionsRespectSecondaryScreenOriginMenuBarAndNotch() {
		let screen = CGRect(x: -1440, y: -100, width: 1440, height: 900)
		let bounds = MappingOverlayPosition.bounds(visible: screen, screen: screen, safeTop: 36)
		XCTAssertEqual(bounds.maxY, 748)
		let size = CGSize(width: 320, height: 200)
		let frames = MappingOverlayPosition.allCases.map { $0.frame(for: size, in: bounds) }
		XCTAssertEqual(frames.map(\.minX), [-1424, -880, -336, -1424, -880, -336, -1424, -880, -336])
		XCTAssertEqual(frames.map(\.minY), [548, 548, 548, 232, 232, 232, -84, -84, -84])
		let visible = CGRect(x: -1440, y: -33, width: 1440, height: 790)
		let menu = MappingOverlayPosition.bounds(visible: visible, screen: screen, safeTop: 36)
		XCTAssertEqual(menu.maxY, visible.maxY - 16)
		XCTAssertEqual(MappingOverlayPosition.topCenter.frame(for: screen.size, in: menu), menu)
	}

	@MainActor
	func testPositionPersistsWithoutInterruptingHeldLayer() throws {
		let layer = Layer(name: "Editing", activatorButton: .leftBumper)
		var profile = Profile(name: "Left", layers: [layer])
		profile.mappingOverlayMode = .activeLayer
		profileManager.installTestProfile(profile)
		controllerService.isConnected = true
		let state = mappingEngine.state
		state.lock.withLock { state.activeLayerIds = [layer.id] }
		for position in MappingOverlayPosition.allCases {
			profile.mappingOverlayPosition = position
			let reloaded = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(profile))
			XCTAssertEqual(reloaded.mappingOverlayPosition, position)
			profileManager.updateProfile(profile)
			XCTAssertEqual(MappingOverlayManager.snapshot(for: mappingEngine)?.position, position)
		}
	}

	@MainActor
	func testGuideUsesRunningProfileAndHidesDuringPauseDisconnectOrLock() {
		var running = Profile(name: "Running")
		profileManager.installTestProfile(running)
		controllerService.isConnected = true
		XCTAssertNil(MappingOverlayManager.snapshot(for: mappingEngine))
		running.mappingOverlayMode = .cheatSheet
		profileManager.updateProfile(running)
		let editing = Profile(name: "Editing")
		profileManager.profiles.append(editing)
		profileManager.selectProfileForEditing(editing)
		XCTAssertEqual(MappingOverlayManager.snapshot(for: mappingEngine)?.profileName, "Running")
		controllerService.isConnected = false
		XCTAssertNil(MappingOverlayManager.snapshot(for: mappingEngine))
		controllerService.isConnected = true
		mappingEngine.isLocked = true
		XCTAssertNil(MappingOverlayManager.snapshot(for: mappingEngine))
		mappingEngine.isLocked = false
		let token = mappingEngine.beginInputPreview()
		XCTAssertNil(MappingOverlayManager.snapshot(for: mappingEngine))
		mappingEngine.endInputPreview(token)
		mappingEngine.disable()
		XCTAssertNil(MappingOverlayManager.snapshot(for: mappingEngine))
	}

	@MainActor
	func testIndicatorTracksAppToggleAndHeldLayersThenDisappearsOnBase() {
		let app = Layer(name: "Review")
		let toggle = Layer(name: "Editing", activatorButton: .a, activationStyle: .toggle)
		let held = Layer(name: "Navigation", activatorButton: .b)
		var profile = Profile(name: "Micro", layers: [app, toggle, held])
		profile.mappingOverlayMode = .activeLayer
		profileManager.installTestProfile(profile)
		controllerService.isConnected = true
		let state = mappingEngine.state
		XCTAssertNil(MappingOverlayManager.snapshot(for: mappingEngine))
		state.lock.withLock { state.appActivatedLayerId = app.id }
		XCTAssertEqual(MappingOverlayManager.snapshot(for: mappingEngine)?.layerName, "Review")
		state.lock.withLock { state.latchedLayerId = toggle.id }
		XCTAssertEqual(MappingOverlayManager.snapshot(for: mappingEngine)?.layerName, "Editing")
		state.lock.withLock { state.activeLayerIds = [held.id] }
		let guide = MappingOverlayManager.snapshot(for: mappingEngine)
		XCTAssertEqual(guide?.layerName, "Navigation")
		XCTAssertEqual(guide?.rows, [])
		state.lock.withLock {
			state.activeLayerIds = []
			state.latchedLayerId = nil
			state.appActivatedLayerId = nil
		}
		XCTAssertNil(MappingOverlayManager.snapshot(for: mappingEngine))
	}

	@MainActor
	func testCheatSheetUsesOverridesFallthroughAndHoldOnlyActionsWithoutExposingURLs() throws {
		let layer = Layer(name: "Edit", activatorButton: .leftBumper, buttonMappings: [
			.a: KeyMapping(keyCode: 1, hint: "Save")
		])
		var profile = Profile(name: "Study", buttonMappings: [
			.a: KeyMapping(keyCode: 0, hint: "Default"),
			.b: KeyMapping(keyCode: 3, hint: "Mark"),
			.x: KeyMapping(longHoldMapping: LongHoldMapping(keyCode: 5, hint: "Archive")),
			.y: KeyMapping(systemCommand: .openLink(url: "https://example.org/private")),
			.micMute: KeyMapping(keyCode: 6, hint: "Unsupported")
		], layers: [layer])
		profile.mappingOverlayMode = .cheatSheet
		let guide = try XCTUnwrap(MappingOverlaySnapshot(
			profile: profile, descriptor: .init(family: .eightBitDo(.micro)),
			layerIDs: [layer.id], availableActivators: [.leftBumper: layer.id],
			connected: true, enabled: true
		))
		let actions = guide.rows.map(\.action)
		XCTAssertTrue(actions.contains("Save"))
		XCTAssertTrue(actions.contains("Mark"))
		XCTAssertTrue(actions.contains("Archive"))
		XCTAssertTrue(actions.contains { $0.contains("Edit") })
		XCTAssertFalse(actions.contains { $0.contains("example.org") })
		XCTAssertFalse(actions.contains("Default"))
		XCTAssertFalse(actions.contains("Unsupported"))
	}
}
