import XCTest
@testable import ControllerKeys

/// A key held down by a stick must come back up when something else takes the
/// stick over: a layer with another stick mode, the command wheel, or the
/// directory navigator. Polling is driven by hand, so there are no timing waits
/// between "stick moved" and "tick processed".
final class StickOutputHandoffTests: MappingEngineTestCase {
	private let wKey: CGKeyCode = 13
	private let upArrow: CGKeyCode = 126
	private var now: CFAbsoluteTime = 1_000

	override func tearDown() async throws {
		await MainActor.run { DirectoryNavigatorManager.shared.hide() }
		try await super.tearDown()
	}

	// MARK: - Layers

	func testToggleLayerReleasesStickKeysWhenItChangesTheMode() async throws {
		try await holdWThenActivateMouseLayer(style: .toggle)
		XCTAssertFalse(mockInputSimulator.heldDirectionKeys.contains(wKey))
	}

	func testHoldLayerReleasesStickKeysWhenItChangesTheMode() async throws {
		try await holdWThenActivateMouseLayer(style: .hold)
		controllerService.setLeftStickForTesting(.zero)
		await tick()
		XCTAssertFalse(mockInputSimulator.heldDirectionKeys.contains(wKey))
	}

	func testStickKeysHeldAcrossAHoldLayerAreReleasedOnceTheLayerEnds() async throws {
		try await holdWThenActivateMouseLayer(style: .hold)
		controllerService.setLeftStickForTesting(.zero)
		await MainActor.run { controllerService.emitInputEvent(.buttonReleased(.leftBumper, holdDuration: 0.2)) }
		await drainInput()
		await tick()
		XCTAssertFalse(mockInputSimulator.heldDirectionKeys.contains(wKey))
	}

	func testHoldLayerReleasesDirectionMappingsWhenItChangesTheMode() async throws {
		var profile = layerProfile(style: .hold, baseMode: .custom)
		profile.buttonMappings[.leftStickUp] = shiftHold
		await install(profile)
		try await pushLeftStickUpUntilHeld(shiftHold)

		await press(.leftBumper)
		await tick()
		await assertStopped(shiftHold)
	}

	/// The stick direction is what holds the layer. Dropping it as soon as the
	/// layer changes the mode would close the layer and press it again, forever.
	func testDirectionThatHoldsTheLayerStaysPressedUntilTheStickCenters() async throws {
		try await assertStickHoldsLayerSteadily(deflection: 0.9)
	}

	/// 0.2 is past the direction's deadzone but inside the layer's larger one.
	func testLayerHeldByAStickDoesNotFlickerWhenItsDeadzoneIsLarger() async throws {
		try await assertStickHoldsLayerSteadily(deflection: 0.2, customDeadzone: 0.15, layerDeadzone: 0.25)
	}

	/// Real sticks rarely rest at exactly 0. Only deadzones that can press a
	/// direction decide when it lets go, so a mouse deadzone of 0 has no say.
	func testLayerHeldByAStickClosesWhenTheStickRestsSlightlyOffCenter() async throws {
		try await assertStickHoldsLayerSteadily(deflection: 0.9, layerDeadzone: 0, rest: 0.01)
	}

	func testLayerHeldByADPadStickClosesWhenTheStickRestsSlightlyOffCenter() async throws {
		try await assertStickHoldsLayerSteadily(deflection: 0.9, customDeadzone: 0, rest: 0.01, baseMode: .dpad)
	}

	private func assertStickHoldsLayerSteadily(
		deflection: Double, customDeadzone: Double? = nil, layerDeadzone: Double? = nil,
		rest: Double = 0, baseMode: StickMode = .custom
	) async throws {
		var profile = layerProfile(style: .hold, baseMode: baseMode)
		profile.layers[0].activatorButton = baseMode == .dpad ? .dpadUp : .leftStickUp
		if let customDeadzone { profile.joystickSettings.leftStick.customDeadzone = customDeadzone }
		if let layerDeadzone { profile.layers[0].leftStickTuning?.mouseDeadzone = layerDeadzone }
		await install(profile)
		let state = await engineState()
		let isActive = { state.lock.withLock { !state.effectiveActiveLayerIds.isEmpty } }

		controllerService.setLeftStickForTesting(CGPoint(x: 0, y: deflection))
		await tick()
		let opened = await waitForCondition(timeout: 2) { isActive() }
		XCTAssertTrue(opened)
		for _ in 0..<20 {
			await tick()
			await waitForTasks(0.01)
			XCTAssertTrue(isActive(), "the layer must not flicker while the stick is held")
		}

		controllerService.setLeftStickForTesting(CGPoint(x: 0, y: rest))
		await tick()
		let closed = await waitForCondition(timeout: 2) { !isActive() }
		XCTAssertTrue(closed, "centering the stick lets go of the layer")
	}

	// MARK: - Overlays that take the right stick

	func testCommandWheelReleasesRightStickKeys() async throws {
		try await holdUpArrowWithRightStick()
		let state = await engineState()
		state.lock.withLock { state.commandWheelActive = true }
		controllerService.setRightStickForTesting(.zero)
		await tick()
		XCTAssertFalse(mockInputSimulator.heldDirectionKeys.contains(upArrow))

		// Closing the wheel gives the stick back.
		state.lock.withLock { state.commandWheelActive = false }
		controllerService.setRightStickForTesting(CGPoint(x: 0, y: 0.9))
		await tick()
		XCTAssertTrue(mockInputSimulator.heldDirectionKeys.contains(upArrow))
	}

	func testDirectoryNavigatorReleasesRightStickKeys() async throws {
		try await holdUpArrowWithRightStick()
		await MainActor.run { DirectoryNavigatorManager.shared.show() }
		XCTAssertTrue(DirectoryNavigatorManager.shared.threadSafeIsVisible)
		controllerService.setRightStickForTesting(.zero)
		await tick()
		XCTAssertFalse(mockInputSimulator.heldDirectionKeys.contains(upArrow))
	}

	// MARK: - Boundaries that already release

	func testLockAndDisableReleaseStickKeys() async throws {
		try await holdUpArrowWithRightStick()
		await MainActor.run { _ = mappingEngine.performLockToggle() }
		XCTAssertFalse(mockInputSimulator.heldDirectionKeys.contains(upArrow), "lock")
		await MainActor.run { _ = mappingEngine.performLockToggle() }
		await tick()
		XCTAssertTrue(mockInputSimulator.heldDirectionKeys.contains(upArrow), "the stick is still pushed")
		await MainActor.run { mappingEngine.disable() }
		XCTAssertFalse(mockInputSimulator.heldDirectionKeys.contains(upArrow), "disable")
	}

	// MARK: - Helpers

	private func holdWThenActivateMouseLayer(style: LayerActivationStyle) async throws {
		let profile = layerProfile(style: style, baseMode: .wasdKeys)
		await install(profile)

		controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
		await tick()
		XCTAssertTrue(mockInputSimulator.heldDirectionKeys.contains(wKey), "precondition: W is held")

		await press(.leftBumper)
		let state = await engineState()
		XCTAssertEqual(state.lock.withLock { state.effectiveActiveLayerIds }, profile.layers.map(\.id),
			"precondition: the layer is active")
		await tick()
	}

	private func holdUpArrowWithRightStick() async throws {
		var profile = Profile(name: "Handoff")
		profile.joystickSettings.rightStick.mode = .arrowKeys
		await MainActor.run { profileManager.installTestProfile(profile) }
		await drainInput()
		controllerService.setRightStickForTesting(CGPoint(x: 0, y: 0.9))
		await tick()
		XCTAssertTrue(mockInputSimulator.heldDirectionKeys.contains(upArrow), "precondition: Up is held")
	}

	private let shiftHold = KeyMapping(modifiers: .shift, isHoldModifier: true)

	private func layerProfile(style: LayerActivationStyle, baseMode: StickMode) -> Profile {
		var profile = Profile(name: "Handoff")
		profile.joystickSettings.leftStick.mode = baseMode
		var override = StickTuningOverride()
		override.mode = .mouse
		profile.layers = [Layer(name: "Aim", activatorButton: .leftBumper, activationStyle: style, leftStickTuning: override)]
		return profile
	}

	private func install(_ profile: Profile) async {
		await MainActor.run { profileManager.installTestProfile(profile) }
		await drainInput()
	}

	private func press(_ button: ControllerButton) async {
		await MainActor.run { controllerService.emitInputEvent(.buttonPressed(button)) }
		await drainInput()
	}

	private func pushLeftStickUpUntilHeld(_ mapping: KeyMapping) async throws {
		controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
		await tick()
		let mock = mockInputSimulator!
		let held = await waitForCondition(timeout: 2) { mock.events.contains(.startHoldMapping(mapping)) }
		XCTAssertTrue(held, "precondition: the direction's mapping is held")
	}

	private func assertStopped(_ mapping: KeyMapping, file: StaticString = #filePath, line: UInt = #line) async {
		let mock = mockInputSimulator!
		let stopped = await waitForCondition(timeout: 2) { mock.events.contains(.stopHoldMapping(mapping)) }
		XCTAssertTrue(stopped, file: file, line: line)
	}

	private func engineState() async -> MappingEngine.EngineState {
		await MainActor.run { mappingEngine.state }
	}

	private func tick() async {
		now += 1.0 / 120
		let time = now
		let (engine, queue) = await MainActor.run { (mappingEngine!, mappingEngine.pollingQueue) }
		queue.sync { engine.processJoysticks(now: time) }
	}

	private func drainInput() async {
		let queue = await MainActor.run { mappingEngine.inputQueue }
		queue.sync {}
	}
}
