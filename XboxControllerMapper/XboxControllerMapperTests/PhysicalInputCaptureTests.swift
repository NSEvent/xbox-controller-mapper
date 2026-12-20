import XCTest
@testable import ControllerKeys

final class ControllerInputCaptureTests: XCTestCase {
	func testPreHeldButtonMustReleaseAndPressAgain() {
		var capture = ControllerInputCapture(mode: .button, initiallyHeld: [.a])
		XCTAssertNil(capture.receive([.a, .b]))
		XCTAssertNil(capture.receive([]))
		XCTAssertEqual(capture.receive([.b]), [.b])
		XCTAssertNil(capture.receive([.x]))
	}
	func testSequentialTapsAreNotAChord() {
		var capture = ControllerInputCapture(mode: .chord, initiallyHeld: [])
		XCTAssertNil(capture.receive([.a]))
		XCTAssertNil(capture.receive([]))
		XCTAssertNil(capture.receive([.b]))
		XCTAssertNil(capture.receive([]))
		XCTAssertEqual(capture.phase, .listening)
	}
	func testFourButtonChordUsesPeakOverlap() {
		var capture = ControllerInputCapture(mode: .chord, initiallyHeld: [])
		_ = capture.receive([.a, .b])
		_ = capture.receive([.a, .b, .x, .y])
		_ = capture.receive([.b, .x])
		XCTAssertEqual(capture.receive([]), [.a, .b, .x, .y])
	}
	func testCompetingChordsRequireRetry() {
		var capture = ControllerInputCapture(mode: .chord, initiallyHeld: [])
		_ = capture.receive([.a, .b])
		_ = capture.receive([.b])
		_ = capture.receive([.b, .x])
		XCTAssertNil(capture.receive([]))
		XCTAssertEqual(capture.phase, .ambiguous)
	}
	func testMotionGesturesCannotSelectPhysicalButton() {
		var capture = ControllerInputCapture(mode: .button, initiallyHeld: [])
		XCTAssertNil(capture.receive([.gestureTiltBack]))
		XCTAssertEqual(capture.receive([.a]), [.a])
	}
}

@MainActor
final class PhysicalInputCaptureSessionTests: MappingEngineTestCase {
	func testNativeControllerFocusActivatesBlankLinkedProfileAndRestoresDesktop() async throws {
		let game = URL(fileURLWithPath: "/Games/Example Game/game")
		let launcher = "org.example.launcher"
		try (game.path + "\t" + launcher + "\n").write(
			to: testConfigDirectory.appendingPathComponent("native-controller-paths.txt"),
			atomically: true, encoding: .utf8)
		let monitor = AppMonitor(observesWorkspace: false, configDirectory: testConfigDirectory)
		let manager = ProfileManager(appMonitor: monitor, configDirectoryOverride: testConfigDirectory)
		let desktop = try XCTUnwrap(manager.profiles.first(where: { $0.isDefault }))
		var blank = Profile(name: "Gaming", buttonMappings: [:])
		blank.linkedApps = [launcher]
		blank.joystickSettings.leftStick.mode = .none
		blank.joystickSettings.rightStick.mode = .none
		blank.joystickSettings.disableTouchpadAsMouse = true
		let gaming = manager.createProfile(name: blank.name, basedOn: blank)
		let decoded = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(gaming))
		XCTAssertTrue(decoded.buttonMappings.isEmpty)
		let engine = MappingEngine(controllerService: controllerService, profileManager: manager,
			appMonitor: monitor, inputSimulator: mockInputSimulator, midiService: mockMIDIService)
		// Queue the desktop trigger overlay just before the game takes focus.
		engine.handleOnScreenKeyboardPressed(.leftTrigger, holdMode: true)
		monitor.updateNativeControllerFocus(executableURL: nil, bundleID: launcher)
		XCTAssertEqual(manager.activeProfileId, gaming.id)
		monitor.updateNativeControllerFocus(executableURL: game)
		XCTAssertEqual(manager.activeProfileId, gaming.id)
		XCTAssertFalse(engine.state.lock.withLock { engine.state.isEnabled })
		mockInputSimulator.clearEvents()
		controllerService.buttonPressed(.leftTrigger)
		await waitForTasks(0.1)
		XCTAssertFalse(engine.state.lock.withLock { engine.state.commandWheelActive })
		XCTAssertFalse(CommandWheelManager.shared.isVisible)
		XCTAssertFalse(OnScreenKeyboardManager.shared.isVisible)
		XCTAssertFalse(mockInputSimulator.events.contains { if case .startHoldMapping = $0 { return true }; return false })
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Other/game"))
		XCTAssertEqual(manager.activeProfileId, desktop.id)
		XCTAssertTrue(engine.waitingForNeutralInput)
		controllerService.buttonReleased(.leftTrigger)
		await waitForTasks(0.15)
		XCTAssertTrue(engine.state.lock.withLock { engine.state.isEnabled })
		monitor.updateNativeControllerFocus(executableURL: game)
		XCTAssertEqual(manager.activeProfileId, gaming.id)
		monitor.updateNativeControllerFocus(executableURL: nil, bundleID: "com.apple.finder")
		XCTAssertEqual(manager.activeProfileId, desktop.id)
	}

	func testNativeControllerFocusMutesOnlyTheConfiguredPathAndWaitsForNeutral() async throws {
		let game = URL(fileURLWithPath: "/Games/Example Game/game")
		try (game.path + "\n").write(to: testConfigDirectory.appendingPathComponent("native-controller-paths.txt"),
			atomically: true, encoding: .utf8)
		let monitor = AppMonitor(observesWorkspace: false, configDirectory: testConfigDirectory)
		monitor.updateNativeControllerFocus(executableURL: game)
		let engine = MappingEngine(controllerService: controllerService, profileManager: profileManager,
			appMonitor: monitor, inputSimulator: mockInputSimulator, midiService: mockMIDIService)
		XCTAssertEqual(engine.inputPreviewCount, 1)
		XCTAssertFalse(engine.state.lock.withLock { engine.state.isEnabled })
		monitor.updateNativeControllerFocus(executableURL: game)
		controllerService.buttonPressed(.a)
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Other/game"))
		XCTAssertFalse(monitor.nativeControllerFocused)
		XCTAssertTrue(engine.waitingForNeutralInput)
		controllerService.buttonReleased(.a)
		await waitForTasks(0.15)
		XCTAssertEqual(engine.inputPreviewCount, 0)
		XCTAssertTrue(engine.state.lock.withLock { engine.state.isEnabled })
		engine.disable()
		let edit = engine.beginInputPreview()
		monitor.updateNativeControllerFocus(executableURL: game)
		monitor.updateNativeControllerFocus(executableURL: nil)
		XCTAssertEqual(engine.inputPreviewCount, 1)
		engine.endInputPreview(edit)
		XCTAssertFalse(engine.isEnabled)
	}

	func testNativeControllerFolderEntryMatchesEveryExecutableBeneathIt() throws {
		// Emulators such as SharpEmu start each game as its own program under one folder.
		let lines = [
			"/Games/Emulator/\torg.example.emulator",
			"/Games/Emulator/launchers/\torg.example.launchers",
			"/Games/Emulator/launchers/Special/game\torg.example.special",
			"/Games/Plain/",
			"/",
		]
		try (lines.joined(separator: "\n") + "\n").write(
			to: testConfigDirectory.appendingPathComponent("native-controller-paths.txt"),
			atomically: true, encoding: .utf8)
		let monitor = AppMonitor(observesWorkspace: false, configDirectory: testConfigDirectory)

		// Longest folder wins, including for games created after ControllerKeys started.
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Games/Emulator/launchers/PPSA01/Some Game™"))
		XCTAssertTrue(monitor.nativeControllerFocused)
		XCTAssertEqual(monitor.frontmostBundleId, "org.example.launchers")
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Games/Emulator/Emulator.app/Contents/MacOS/emu"))
		XCTAssertTrue(monitor.nativeControllerFocused)
		XCTAssertEqual(monitor.frontmostBundleId, "org.example.emulator")

		// An exact line keeps its own launcher ID.
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Games/Emulator/launchers/Special/game"))
		XCTAssertEqual(monitor.frontmostBundleId, "org.example.special")

		// A folder without a launcher ID mutes output and keeps the app's own bundle ID.
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Games/Plain/game"), bundleID: "org.example.plain")
		XCTAssertTrue(monitor.nativeControllerFocused)
		XCTAssertEqual(monitor.frontmostBundleId, "org.example.plain")

		// Matching respects folder boundaries, and a bare "/" never matches everything.
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Games/Emulator2/game"), bundleID: "org.example.other")
		XCTAssertFalse(monitor.nativeControllerFocused)
		XCTAssertEqual(monitor.frontmostBundleId, "org.example.other")
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Games/Emulator"))
		XCTAssertFalse(monitor.nativeControllerFocused)
		monitor.updateNativeControllerFocus(executableURL: URL(fileURLWithPath: "/Applications/Finder.app/Contents/MacOS/Finder"))
		XCTAssertFalse(monitor.nativeControllerFocused)
	}

	func testPhysicalCaptureSuppressesMappedOutputAndWaitsForRelease() async {
		profileManager.setActiveProfile(Profile(name: "Capture", buttonMappings: [.a: KeyMapping(keyCode: 0)]))
		controllerService.isConnected = true
		let session = PhysicalInputCaptureSession()
		session.start(mode: .button, controller: controllerService, engine: mappingEngine)
		mockInputSimulator.clearEvents()
		controllerService.buttonPressed(.a)
		await waitForTasks(0.1)
		XCTAssertEqual(session.result, [.a])
		XCTAssertFalse(mockInputSimulator.events.contains { if case .startHoldMapping = $0 { return true }; return false })
		session.cancel()
		XCTAssertEqual(mappingEngine.inputPreviewCount, 1)
		controllerService.buttonReleased(.a)
		await waitForTasks(0.15)
		XCTAssertEqual(mappingEngine.inputPreviewCount, 0)
		XCTAssertTrue(mappingEngine.isEnabled)
	}
	func testPreviewPreservesPausedAndLockedPreferences() async {
		mappingEngine.disable()
		mappingEngine.isLocked = true
		let first = mappingEngine.beginInputPreview()
		let second = mappingEngine.beginInputPreview()
		mappingEngine.endInputPreview(first)
		XCTAssertEqual(mappingEngine.inputPreviewCount, 1)
		mappingEngine.endInputPreview(second)
		XCTAssertEqual(mappingEngine.inputPreviewCount, 0)
		XCTAssertFalse(mappingEngine.isEnabled)
		XCTAssertTrue(mappingEngine.isLocked)
	}
	func testCaptureFollowsEditingSelectionAcrossAutomaticProfileChanges() {
		controllerService.isConnected = true
		let session = PhysicalInputCaptureSession()
		defer { session.cancel() }
		let editing = profileManager.createProfile(name: "Editing")
		profileManager.selectProfileForEditing(editing)
		session.start(mode: .button, controller: controllerService, engine: mappingEngine)
		profileManager.setActiveProfile(Profile(name: "Linked"), isAutomatic: true)
		XCTAssertTrue(session.isActive)
		XCTAssertFalse(session.interrupted)
		profileManager.selectProfileForEditing(nil)
		XCTAssertTrue(session.interrupted)
		XCTAssertFalse(session.isActive)
	}

	func testProfileChangeInvalidatesCapturedEditorContext() async {
		controllerService.isConnected = true
		let session = PhysicalInputCaptureSession()
		session.start(mode: .button, controller: controllerService, engine: mappingEngine)
		profileManager.setActiveProfile(Profile(name: "Other"))
		XCTAssertTrue(session.interrupted)
		XCTAssertFalse(session.isActive)
		XCTAssertNil(session.result)
	}
	func testRawObserverReceivesOverlapBeforeChordResolution() async {
		controllerService.isConnected = true
		let session = PhysicalInputCaptureSession()
		session.start(mode: .chord, controller: controllerService, engine: mappingEngine)
		controllerService.buttonPressed(.a)
		controllerService.buttonPressed(.b)
		controllerService.buttonPressed(.x)
		controllerService.buttonReleased(.a)
		controllerService.buttonReleased(.b)
		controllerService.buttonReleased(.x)
		await waitForTasks(0.1)
		XCTAssertEqual(session.result, [.a, .b, .x])
		session.cancel()
	}
}
