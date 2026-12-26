import XCTest
@testable import ControllerKeys

/// Controller Lock on a double tap or long hold (d5be40be). The lock keycode is
/// an internal marker: it must toggle the lock, never reach macOS as a key, and
/// the same gesture must unlock without also firing the primary mapping.
final class AlternateGestureLockTests: MappingEngineTestCase {
	private let primaryKey: CGKeyCode = 1

	func testDoubleTapLocksAndUnlocksWithoutSendingAKey() async throws {
		await install(KeyMapping(
			keyCode: primaryKey,
			doubleTapMapping: DoubleTapMapping(keyCode: KeyCodeMapping.controllerLock, threshold: 0.5)
		))
		for expected in [true, false] {
			await doubleTap()
			await assertLocked(expected)
			// Longer than the threshold, so a stray single-tap fallback would show.
			await waitForTasks(0.7)
			XCTAssertEqual(keyPresses, [], "locked=\(expected)")
		}
		await tap()
		await waitForKeyPress()
		XCTAssertEqual(keyPresses, [primaryKey], "after unlocking, a single tap works again")
	}

	func testSingleTapWhileLockedNeitherUnlocksNorFires() async throws {
		await install(KeyMapping(
			keyCode: primaryKey,
			doubleTapMapping: DoubleTapMapping(keyCode: KeyCodeMapping.controllerLock, threshold: 0.2)
		))
		await MainActor.run { _ = mappingEngine.performLockToggle() }
		await tap()
		await waitForTasks(0.4)
		await tap()
		await waitForTasks(0.4)
		await assertLocked(true)
		XCTAssertEqual(keyPresses, [])
	}

	func testLongHoldLocksAndUnlocksWithoutSendingAKey() async throws {
		await install(KeyMapping(
			keyCode: primaryKey,
			longHoldMapping: LongHoldMapping(keyCode: KeyCodeMapping.controllerLock, threshold: 1.0)
		))
		for expected in [true, false] {
			await press()
			await assertLocked(expected)
			await release(after: 1.2)
			await waitForTasks(0.1)
			await assertLocked(expected)
			XCTAssertEqual(keyPresses, [], "locked=\(expected)")
		}
		await tap()
		await waitForKeyPress()
		XCTAssertEqual(keyPresses, [primaryKey], "the first tap after unlocking works")
	}

	func testFirstTapAfterUnlockingWithAChordWorks() async throws {
		var profile = Profile(name: "Lock", buttonMappings: [.a: .key(primaryKey)])
		profile.chordMappings = [ChordMapping(buttons: [.a, .b], keyCode: KeyCodeMapping.controllerLock)]
		await MainActor.run { profileManager.installTestProfile(profile) }
		await drainInput()
		for expected in [true, false] {
			await MainActor.run {
				controllerService.emitInputEvent(.chordDetected([.a, .b]))
				controllerService.emitInputEvent(.buttonReleased(.a, holdDuration: 0.1))
				controllerService.emitInputEvent(.buttonReleased(.b, holdDuration: 0.1))
			}
			await assertLocked(expected)
		}
		await waitForTasks(0.3)
		XCTAssertEqual(keyPresses, [])
		await tap()
		await waitForKeyPress()
		XCTAssertEqual(keyPresses, [primaryKey])
	}

	func testShortPressWhileLockedDoesNotUnlockLater() async throws {
		await install(KeyMapping(
			keyCode: primaryKey,
			longHoldMapping: LongHoldMapping(keyCode: KeyCodeMapping.controllerLock, threshold: 1.0)
		))
		await MainActor.run { _ = mappingEngine.performLockToggle() }
		await press()
		await release(after: 0.05)
		await waitForTasks(1.2) // Past the threshold.
		await assertLocked(true)
		XCTAssertEqual(keyPresses, [])
	}

	/// The lock already lifts the mouse button. If the user unlocks before
	/// letting go, that release must not become a new click.
	func testMouseButtonHeldAcrossLockAndUnlockDoesNotClickOnRelease() async throws {
		let click = KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick)
		await install(click)
		await press()
		await drainInput()
		XCTAssertTrue(mockInputSimulator.events.contains(.startHoldMapping(click)), "precondition: click is held")
		await MainActor.run {
			_ = mappingEngine.performLockToggle()
			_ = mappingEngine.performLockToggle()
		}
		XCTAssertTrue(mockInputSimulator.events.contains(.stopHoldMapping(click)))
		mockInputSimulator.clearEvents()

		await release(after: 1)
		await waitForTasks(0.2)
		XCTAssertEqual(mockInputSimulator.events, [])

		await tap()
		await waitForTasks(0.2)
		XCTAssertFalse(mockInputSimulator.events.isEmpty, "the next press works normally")
	}

	/// Same release, but the button went down while the controller was locked.
	func testButtonPressedWhileLockedDoesNotFireWhenReleasedAfterUnlock() async throws {
		await install(KeyMapping(keyCode: primaryKey))
		await MainActor.run { _ = mappingEngine.performLockToggle() }
		await press()
		await drainInput()
		await MainActor.run { _ = mappingEngine.performLockToggle() }
		await release(after: 0.05)
		await waitForTasks(0.2)
		XCTAssertEqual(keyPresses, [])

		await tap()
		await waitForKeyPress()
		XCTAssertEqual(keyPresses, [primaryKey], "the next press works normally")
	}

	/// The press that completes an unlock sequence must not also start its own
	/// hold mapping: the ignored release would never end it.
	func testUnlockSequenceEndingInAHoldMappingDoesNotLeaveItStuck() async throws {
		let click = KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick)
		var profile = Profile(name: "Lock", buttonMappings: [.a: click])
		profile.sequenceMappings = [SequenceMapping(steps: [.b, .a], keyCode: KeyCodeMapping.controllerLock)]
		await MainActor.run { profileManager.installTestProfile(profile) }
		await drainInput()
		await MainActor.run { _ = mappingEngine.performLockToggle() }
		mockInputSimulator.clearEvents()

		await MainActor.run {
			controllerService.emitInputEvent(.buttonPressed(.b))
			controllerService.emitInputEvent(.buttonReleased(.b, holdDuration: 0.03))
		}
		await waitForTasks(0.1)
		await tap()
		await assertLocked(false)
		await waitForTasks(0.1)
		XCTAssertEqual(mockInputSimulator.events, [])

		await tap()
		XCTAssertTrue(mockInputSimulator.events.contains(.startHoldMapping(click)), "the next press works normally")
		XCTAssertTrue(mockInputSimulator.events.contains(.stopHoldMapping(click)))
	}

	/// A toggle layer already ignores its activator's release. Locking on top of
	/// that must not make the next press of the activator do nothing.
	func testToggleLayerActivatorHeldAcrossALockWorksOnTheNextPress() async throws {
		var profile = Profile(name: "Lock")
		profile.layers = [Layer(name: "L", activatorButton: .a, activationStyle: .toggle)]
		await MainActor.run { profileManager.installTestProfile(profile) }
		await drainInput()
		let state = await MainActor.run { mappingEngine.state }
		let isLatched = { state.lock.withLock { state.latchedLayerId != nil } }
		await press()
		await drainInput()
		XCTAssertTrue(isLatched(), "precondition: the layer is on")
		await MainActor.run {
			_ = mappingEngine.performLockToggle()
			_ = mappingEngine.performLockToggle()
		}
		await release(after: 0.05)
		XCTAssertTrue(isLatched())
		await tap()
		XCTAssertFalse(isLatched(), "the next press turns the layer off")
	}

	/// Locking swallows orphaned releases, but a held layer needs its own.
	func testLayerHeldAcrossALockStillClosesOnRelease() async throws {
		var profile = Profile(name: "Lock")
		profile.layers = [Layer(name: "L", activatorButton: .a)]
		await MainActor.run { profileManager.installTestProfile(profile) }
		await drainInput()
		await press()
		await drainInput()
		let state = await MainActor.run { mappingEngine.state }
		XCTAssertFalse(state.lock.withLock { state.activeLayerIds.isEmpty }, "precondition: the layer is held")
		await MainActor.run {
			_ = mappingEngine.performLockToggle()
			_ = mappingEngine.performLockToggle()
		}
		await release(after: 0.05)
		XCTAssertTrue(state.lock.withLock { state.activeLayerIds.isEmpty })
	}

	// MARK: - Helpers

	private var keyPresses: [CGKeyCode] {
		mockInputSimulator.events.compactMap {
			switch $0 {
			case .pressKey(let key, _), .keyDown(let key): return key
			case .executeMapping(let mapping), .startHoldMapping(let mapping): return mapping.keyCode
			default: return nil
			}
		}
	}

	private func waitForKeyPress() async {
		_ = await waitForCondition { !self.keyPresses.isEmpty }
		await waitForTasks(0.1) // A duplicate would arrive here.
	}

	private func install(_ mapping: KeyMapping) async {
		await MainActor.run {
			profileManager.installTestProfile(Profile(name: "Lock", buttonMappings: [.a: mapping]))
		}
		await drainInput()
	}

	private func press() async {
		await MainActor.run { controllerService.emitInputEvent(.buttonPressed(.a)) }
	}

	private func release(after duration: TimeInterval) async {
		if duration < 0.5 { await waitForTasks(duration) }
		await MainActor.run { controllerService.emitInputEvent(.buttonReleased(.a, holdDuration: duration)) }
		await drainInput()
	}

	private func tap() async {
		await press()
		await release(after: 0.03)
	}

	/// Queues both taps at once. Sleeping between them lets a busy CI runner
	/// miss the double-tap threshold.
	private func doubleTap() async {
		await MainActor.run {
			for _ in 0..<2 {
				controllerService.emitInputEvent(.buttonPressed(.a))
				controllerService.emitInputEvent(.buttonReleased(.a, holdDuration: 0.03))
			}
		}
		await drainInput()
	}

	private func assertLocked(_ expected: Bool, file: StaticString = #filePath, line: UInt = #line) async {
		let state = await MainActor.run { mappingEngine.state }
		let matched = await waitForCondition(timeout: 2) { state.lock.withLock { state.isLocked } == expected }
		XCTAssertTrue(matched, "expected locked=\(expected)", file: file, line: line)
	}

	private func drainInput() async {
		let queue = await MainActor.run { mappingEngine.inputQueue }
		queue.sync {}
	}
}
