import XCTest
@testable import ControllerKeys

final class SequenceLayerRoutingTests: XCTestCase {
	private func state(
		_ layer: Layer, base: [ControllerButton: KeyMapping] = [:], latched: Layer? = nil
	) -> MappingEngine.EngineState {
		let state = MappingEngine.EngineState()
		var sequence = SequenceMapping(chordSteps: [SequenceStep([.a]), SequenceStep([.b, .x])], keyCode: 12)
		sequence.layerID = layer.id
		let profile = Profile(name: "Steps", buttonMappings: base, sequenceMappings: [sequence],
							  layers: [layer] + (latched.map { [$0] } ?? []))
		state.activeProfile = profile
		state.applyProfileIndex(MappingProfileIndex(profile: profile))
		state.latchedLayerId = latched?.id
		state.sequenceDetector.configure(sequences: profile.sequenceMappings)
		return state
	}

	/// All transitions fit in a single 150 ms chord window.
	private func play(_ button: ControllerButton, in state: MappingEngine.EngineState) -> [SequenceMapping] {
		let timeline: [Set<ControllerButton>] = [
			[button], [button, .a], [button], [button, .b], [button, .b, .x], [button, .x], [button]
		]
		return timeline.enumerated().flatMap { index, held in
			state.receiveSequenceButtons(held, at: Double(index) * 0.01, remoteContext: false)
		}
	}

	func testHoldAndChordStepsBeforeRoutingDoNotActivateLiveLayer() {
		let layer = Layer(name: "Review", activatorButton: .leftTrigger)
		let engine = state(layer)
		XCTAssertEqual(play(.leftTrigger, in: engine).map(\.layerID), [layer.id])
		XCTAssertTrue(engine.activeLayerIds.isEmpty)
		XCTAssertTrue(engine.buttonsActingAsLayerActivators.isEmpty)
		XCTAssertTrue(engine.physicalButtonResolutions.isEmpty)
	}

	func testPhysicalPaddleIsRemovedBeforeAndAfterLogicalResolution() {
		let layer = Layer(name: "Review", activatorButton: .leftPaddle)
		let engine = state(layer)
		let paddle = ControllerButton.xboxPaddle1
		XCTAssertTrue(engine.receiveSequenceButtons([paddle], at: 0, remoteContext: false).isEmpty)
		XCTAssertTrue(engine.receiveSequenceButtons([paddle, .a], at: 0.01, remoteContext: false).isEmpty)
		XCTAssertTrue(engine.receiveSequenceButtons([paddle], at: 0.02, remoteContext: false).isEmpty)
		engine.physicalButtonResolutions[paddle] = .leftPaddle
		engine.activeLayerIds = [layer.id]
		XCTAssertTrue(engine.receiveSequenceButtons([paddle, .b, .x], at: 0.2, remoteContext: false).isEmpty)
		let result = engine.receiveSequenceButtons([paddle], at: 0.21, remoteContext: false)
		XCTAssertEqual(result.map(\.layerID), [layer.id])
	}

	func testHeldAcrossResetOrClaimedActivatorCannotStartScopedSequence() {
		let layer = Layer(name: "Review", activatorButton: .leftTrigger)
		let reset = state(layer)
		reset.sequenceDetector.resetPhysical(initiallyHeld: [.leftTrigger])
		XCTAssertTrue(play(.leftTrigger, in: reset).isEmpty)
		let latched = Layer(name: "Other", activationStyle: .toggle, buttonMappings: [.leftTrigger: .key(2)])
		XCTAssertTrue(play(.leftTrigger, in: state(layer, latched: latched)).isEmpty)
		let lock = state(layer, base: [.leftTrigger: .key(KeyCodeMapping.controllerLock)])
		XCTAssertTrue(play(.leftTrigger, in: lock).isEmpty)
		let toggle = Layer(name: "Toggle", activatorButton: .leftTrigger, activationStyle: .toggle)
		XCTAssertTrue(play(.leftTrigger, in: state(toggle)).isEmpty)
	}

	func testScopedPaddleBindingDoesNotBlockBaseAlias() {
		let layer = Layer(name: "Review", activatorButton: .leftTrigger)
		var sequence = SequenceMapping(chordSteps: [SequenceStep([.xboxPaddle1]), SequenceStep([.a])])
		sequence.layerID = layer.id
		let profile = Profile(name: "Steps", buttonMappings: [.leftPaddle: .key(4)],
							  sequenceMappings: [sequence], layers: [layer])
		func resolve(_ active: [UUID]) -> ControllerButton {
			ButtonMappingResolutionPolicy.resolvedButton(button: .xboxPaddle1, profile: profile,
				activeLayerIds: active, layerActivatorMap: [.leftTrigger: layer.id])
		}
		XCTAssertEqual(resolve([]), .leftPaddle)
		XCTAssertEqual(resolve([layer.id]), .xboxPaddle1)
		XCTAssertEqual(resolve([UUID()]), .leftPaddle)
	}
}
