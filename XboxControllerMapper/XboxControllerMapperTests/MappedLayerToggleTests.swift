import XCTest
@testable import ControllerKeys

@MainActor
final class MappedLayerToggleTests: MappingEngineTestCase {
	func testLayerPickerRequiresTargetAndRoundTripsWithProfile() throws {
		let layer = Layer(name: "Editing")
		let command = SystemCommand.toggleLayer(layerId: layer.id, layerName: layer.name)
		var selection = ProfileCommandSelection()
		selection.mode = .toggleLayer
		XCTAssertNil(selection.systemCommand)
		selection.load(command)
		XCTAssertEqual(selection.systemCommand, command)
		XCTAssertEqual(command.category, .profile)

		let profile = Profile(name: "Editing", buttonMappings: [
			.x: KeyMapping(doubleTapMapping: DoubleTapMapping(systemCommand: command))
		], chordMappings: [ChordMapping(buttons: [.view, .menu], systemCommand: command)], layers: [layer])
		let data = try JSONEncoder().encode(profile)
		let saved = try JSONDecoder().decode(Profile.self, from: data)
		XCTAssertEqual(saved.chordMappings.first?.systemCommand, command)
		XCTAssertEqual(saved.buttonMappings[.x]?.doubleTapMapping?.systemCommand, command)
		let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(command))
		let encoded = try XCTUnwrap(json as? [String: Any])
		XCTAssertEqual(encoded["type"] as? String, "switchProfile")
		XCTAssertNotEqual(encoded["profileId"] as? String, layer.id.uuidString)
	}

	func testChordLatchesAnUnassignedLayerAndDoubleTapReturnsToBase() async {
		let layer = Layer(name: "Editing", buttonMappings: [.a: .key(50)])
		let command = SystemCommand.toggleLayer(layerId: layer.id, layerName: layer.name)
		let profile = Profile(name: "Test", buttonMappings: [
			.a: .key(10),
			.x: KeyMapping(keyCode: 11, doubleTapMapping: DoubleTapMapping(threshold: 0.5, systemCommand: command))
		], chordMappings: [ChordMapping(buttons: [.view, .menu], systemCommand: command)],
			inputLatencyMode: .realtime, layers: [layer])
		profileManager.setActiveProfile(profile)
		let ready = await waitForCondition {
			self.mappingEngine.state.lock.withLock { self.mappingEngine.state.activeProfile?.id == profile.id }
		}
		XCTAssertTrue(ready)
		controllerService.emitInputEvent(.buttonPressed(.a))
		controllerService.emitInputEvent(.chordDetected([.view, .menu]))
		controllerService.emitInputEvent(.buttonReleased(.view, holdDuration: 0.1))
		controllerService.emitInputEvent(.buttonReleased(.menu, holdDuration: 0.1))
		let latched = await waitForCondition {
			self.mappingEngine.state.lock.withLock { self.mappingEngine.state.latchedLayerId == layer.id }
				&& self.mockInputSimulator.events.contains {
					if case .stopHoldMapping(let held) = $0 { return held.keyCode == 10 }
					return false
				}
		}
		XCTAssertTrue(latched, "Switching the layer must release an output replaced in the new layer")
		controllerService.emitInputEvent(.buttonReleased(.a, holdDuration: 0.2))

		for _ in 0..<2 {
			controllerService.emitInputEvent(.buttonPressed(.x))
			controllerService.emitInputEvent(.buttonReleased(.x, holdDuration: 0.05))
		}
		let off = await waitForCondition {
			self.mappingEngine.state.lock.withLock { self.mappingEngine.state.latchedLayerId == nil }
		}
		XCTAssertTrue(off)
		XCTAssertFalse(mockInputSimulator.events.contains {
			if case .pressKey(let key, _) = $0 { return key == 11 || key == 50 }
			return false
		})
	}

	func testStaleTargetsAndPausedMappingCannotChangeLayers() async {
		let layer = Layer(name: "Target")
		let profile = Profile(name: "Current", layers: [layer])
		profileManager.setActiveProfile(profile)
		let ready = await waitForCondition {
			self.mappingEngine.state.lock.withLock { self.mappingEngine.state.activeProfile?.id == profile.id }
		}
		XCTAssertTrue(ready)
		let executor = mappingEngine.mappingExecutor.systemCommandExecutor
		let toggle = SystemCommand.toggleLayer(layerId: layer.id)
		XCTAssertFalse(executor.execute(toggle, sourceProfileId: UUID()))
		XCTAssertFalse(executor.execute(.toggleLayer(layerId: UUID()), sourceProfileId: profile.id))
		mappingEngine.disable()
		XCTAssertFalse(executor.execute(toggle, sourceProfileId: profile.id))
		XCTAssertNil(mappingEngine.state.lock.withLock { mappingEngine.state.latchedLayerId })
	}
}
