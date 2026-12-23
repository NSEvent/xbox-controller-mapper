import XCTest
@testable import ControllerKeys

/// Pointer fixes that shipped without a test: touchpad burst coalescing
/// (05cc3560), gyro with an idle stick (b50186f4), and Wii tilt axes (7d4d6765).
final class PointerPipelineRegressionTests: MappingEngineTestCase {

	func testTouchpadBurstBehindABusyQueueBecomesOneMoveWithTheFullDistance() async throws {
		await installProfile()
		let (pollingQueue, state) = await MainActor.run { (mappingEngine.pollingQueue, mappingEngine.state) }

		// Stand in for a slow drain: nothing on the polling queue can run.
		pollingQueue.suspend()
		await MainActor.run {
			for _ in 0..<200 { controllerService.emitInputEvent(.touchpadMoved(CGPoint(x: 0.01, y: -0.005))) }
		}
		let pending = state.lock.withLock { state.coalescedTouchpadDelta }
		pollingQueue.resume()
		pollingQueue.sync {}

		XCTAssertEqual(pending.x, 2, accuracy: 0.0001)
		XCTAssertEqual(pending.y, -1, accuracy: 0.0001)
		XCTAssertEqual(moves.count, 1, "a burst must not replay sample by sample")

		// The next sample schedules its own flush.
		await MainActor.run { controllerService.emitInputEvent(.touchpadMoved(CGPoint(x: 0.5, y: 0))) }
		pollingQueue.sync {}
		XCTAssertEqual(moves.count, 2)
		XCTAssertEqual(state.lock.withLock { state.coalescedTouchpadDelta }, .zero)
	}

	func testBurstQueuedBeforeDisableDoesNotMoveThePointerAfterReenable() async throws {
		await installProfile()
		let pollingQueue = await MainActor.run { mappingEngine.pollingQueue }
		pollingQueue.suspend()
		await MainActor.run {
			controllerService.emitInputEvent(.touchpadMoved(CGPoint(x: 1, y: 1)))
			mappingEngine.disable()
			mappingEngine.enable()
		}
		pollingQueue.resume()
		pollingQueue.sync {}
		XCTAssertTrue(moves.allSatisfy { $0 == .zero }, "\(moves)")
	}

	func testGyroMovesThePointerWhileTheStickIsCentered() async throws {
		var settings = JoystickSettings()
		settings.gyroAimingEnabled = true
		settings.gyroActivationMode = .alwaysOn
		settings.gyroAimingDeadzone = 0
		await installProfile(settings)
		controllerService.setLeftStickForTesting(.zero)
		let (engine, pollingQueue, storage) = await MainActor.run {
			(mappingEngine!, mappingEngine.pollingQueue, controllerService.storage)
		}
		storage.lock.withLock {
			storage.applyControllerTypeLocked(.dualSense)
		}

		// The first active tick starts calibration and drops stale samples.
		pollingQueue.sync { engine.processJoysticks(now: 100) }
		mockInputSimulator.clearEvents()
		storage.lock.withLock {
			storage.motionPitchAccum = 1
			storage.motionRollAccum = 1
			storage.motionSampleCount = 1
		}
		pollingQueue.sync { engine.processJoysticks(now: 100 + Config.joystickPollInterval) }

		let move = try XCTUnwrap(moves.last, "gyro must not depend on the stick leaving its deadzone")
		XCTAssertLessThan(move.x, 0)
		XCTAssertLessThan(move.y, 0, "pitch up moves the cursor up")
	}

	func testWiiTiltMovesTheCursorTheWayTheRemoteLeans() {
		func delta(_ x: Float, _ y: Float) -> CGPoint {
			ControllerService.wiimoteTiltDelta(accelX: x, accelY: y, rollSpeed: 30, pitchSpeed: 44, deadzone: 0.12)
		}
		XCTAssertEqual(delta(1, 0), CGPoint(x: 30, y: 0), "roll right")
		XCTAssertEqual(delta(-1, 0), CGPoint(x: -30, y: 0), "roll left")
		XCTAssertEqual(delta(0, 1), CGPoint(x: 0, y: 44), "nose down")
		XCTAssertEqual(delta(0, -1), CGPoint(x: 0, y: -44), "nose up")
		XCTAssertEqual(delta(0.12, -0.12), .zero, "a steady hand stays put")
		XCTAssertEqual(delta(3, -3), CGPoint(x: 30, y: -44), "a hard shake can't exceed the top speed")
		XCTAssertLessThan(delta(0.3, 0).x, 30 * 0.3, "gentle tilts are finer than linear")
	}

	private var moves: [CGPoint] {
		mockInputSimulator.events.compactMap {
			guard case .moveMouse(let dx, let dy) = $0 else { return nil }
			return CGPoint(x: dx, y: dy)
		}
	}

	private func installProfile(_ settings: JoystickSettings = JoystickSettings()) async {
		var profile = Profile(name: "Pointer")
		profile.joystickSettings = settings
		await MainActor.run { profileManager.installTestProfile(profile) }
		mockInputSimulator.clearEvents()
	}
}
