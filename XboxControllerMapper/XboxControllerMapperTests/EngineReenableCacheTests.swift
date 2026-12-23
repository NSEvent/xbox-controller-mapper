import XCTest
@testable import ControllerKeys

/// Disabling the engine clears its chord, sequence and layer lookups. Turning it
/// back on must rebuild them (5c0824f3); before that fix, plain buttons kept
/// working, so chords and layers failed silently until the next profile change.
final class EngineReenableCacheTests: MappingEngineTestCase {
	private let chordKey: CGKeyCode = 11
	private let sequenceKey: CGKeyCode = 12
	private let layerKey: CGKeyCode = 14

	override func setUp() async throws {
		try await super.setUp()
		var profile = Profile(name: "Caches", buttonMappings: [.a: .key(1)])
		profile.chordMappings = [ChordMapping(buttons: [.x, .y], keyCode: chordKey)]
		profile.sequenceMappings = [SequenceMapping(steps: [.dpadUp, .dpadDown], keyCode: sequenceKey)]
		profile.layers = [Layer(name: "L", activatorButton: .leftBumper, buttonMappings: [.a: .key(layerKey)])]
		await MainActor.run { profileManager.installTestProfile(profile) }
	}

	func testChordSequenceAndLayerWorkAfterDisableAndEnable() async throws {
		await MainActor.run { mappingEngine.disable() }
		await assertCachesEmpty()
		await MainActor.run { mappingEngine.enable() }
		await assertEverythingFires()
	}

	/// Previews and native-gamepad games mute through the same path.
	func testChordSequenceAndLayerWorkAfterAnInputPreview() async throws {
		await MainActor.run {
			let token = mappingEngine.beginInputPreview()
			mappingEngine.endInputPreview(token)
			XCTAssertEqual(mappingEngine.inputPreviewCount, 0, "precondition: neutral input ends the preview")
		}
		await assertEverythingFires()
	}

	private func assertCachesEmpty() async {
		let state = await MainActor.run { mappingEngine.state }
		XCTAssertTrue(state.lock.withLock { state.chordLookup.isEmpty }, "precondition: disable clears the lookups")
	}

	private func assertEverythingFires(file: StaticString = #filePath, line: UInt = #line) async {
		await send([.chordDetected([.x, .y]), .buttonReleased(.x, holdDuration: 0.05), .buttonReleased(.y, holdDuration: 0.05)])
		await expect(chordKey, "chord", file: file, line: line)

		for button in [ControllerButton.dpadUp, .dpadDown] {
			await send([.buttonPressed(button), .buttonReleased(button, holdDuration: 0.05)])
			// Steps closer together than the chord window count as one press.
			await waitForTasks(0.1)
		}
		await expect(sequenceKey, "sequence", file: file, line: line)

		await send([.buttonPressed(.leftBumper), .buttonPressed(.a), .buttonReleased(.a, holdDuration: 0.05),
			.buttonReleased(.leftBumper, holdDuration: 0.1)])
		await expect(layerKey, "layer", file: file, line: line)
	}

	private func send(_ events: [ControllerInputEvent]) async {
		await MainActor.run { events.forEach { controllerService.emitInputEvent($0) } }
	}

	private func expect(_ key: CGKeyCode, _ what: String, file: StaticString, line: UInt) async {
		let mock = mockInputSimulator!
		let fired = await waitForCondition(timeout: 2) {
			mock.events.contains { if case .pressKey(key, _) = $0 { return true } else { return false } }
		}
		XCTAssertTrue(fired, "\(what) must fire: \(mock.events)", file: file, line: line)
	}
}
