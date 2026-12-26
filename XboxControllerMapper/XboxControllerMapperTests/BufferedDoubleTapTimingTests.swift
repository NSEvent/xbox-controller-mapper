import XCTest
import CoreGraphics
@testable import ControllerKeys

@MainActor
final class BufferedDoubleTapTimingTests: MappingEngineTestCase {
	private func install(_ button: ControllerButton = .dpadUp, shift: Bool = false,
		chord: Bool = false, realtime: Bool = false, threshold: TimeInterval = 0.25) async {
		await MainActor.run {
			controllerService.chordWindow = 0.15
			let flags = ModifierFlags(command: true, shift: shift)
			var profile = Profile(name: "Buffered tap timing", buttonMappings: [
				button: KeyMapping(keyCode: 48, modifiers: flags,
					doubleTapMapping: DoubleTapMapping(keyCode: 50, modifiers: flags, threshold: threshold))
			])
			profile.inputLatencyMode = realtime ? .realtime : .standard
			if chord { profile.chordMappings = [ChordMapping(buttons: [button, .b], keyCode: 3)] }
			profileManager.installTestProfile(profile)
		}
		let state = await MainActor.run { mappingEngine.state }
		let ready = await waitForCondition {
			state.lock.withLock { state.activeProfile?.name == "Buffered tap timing" }
		}
		XCTAssertTrue(ready)
		mockInputSimulator.clearEvents()
	}

	private func firstTap(_ button: ControllerButton = .dpadUp) async {
		await MainActor.run { controllerService.buttonPressed(button) }
		await waitForTasks(0.2) // First press is resolved before the physical release.
		await MainActor.run { controllerService.buttonReleased(button) }
		let state = await MainActor.run { mappingEngine.state }
		let pending = await waitForCondition {
			state.lock.withLock { state.pendingSingleTap[button] != nil }
		}
		XCTAssertTrue(pending)
	}

	func testUpNearDeadlineSurvivesChordBuffer() async {
		await checkBufferedSecondPress(.dpadUp, shift: false)
	}

	func testDownNearDeadlineSurvivesChordBufferAndKeepsShift() async {
		await checkBufferedSecondPress(.dpadDown, shift: true)
	}

	private func checkBufferedSecondPress(_ button: ControllerButton, shift: Bool) async {
		await install(button, shift: shift)
		let first = CFAbsoluteTimeGetCurrent() - 1
		let second = first + 0.26 // 240 ms after the first release, inside the 250 ms limit.
		// Replay a delayed chord buffer's physical timestamps. Sleeping until a
		// deadline on CI tests executor scheduling, not the recorded input timing.
		controllerService.emitInputEvent(.buttonPressed(button), timing: .physicalPressBegan(second))
		controllerService.emitInputEvent(.buttonPressed(button), timing: .resolved(first))
		controllerService.emitInputEvent(.buttonReleased(button, holdDuration: 0.02), timing: .resolved(first + 0.02))
		let state = mappingEngine.state
		let reserved = await waitForCondition {
			state.lock.withLock { state.pendingDoubleTapPressTime[button] == second }
		}
		XCTAssertTrue(reserved, "The near-deadline physical press must reserve the double tap")
		// Keep the second press unresolved beyond the single-tap deadline.
		await waitForTasks(0.3)
		XCTAssertTrue(mockInputSimulator.events.isEmpty, "The chord buffer must retain the reserved action")
		controllerService.emitInputEvent(.buttonPressed(button), timing: .resolved(second))
		controllerService.emitInputEvent(.buttonReleased(button, holdDuration: 0.02), timing: .resolved(second + 0.02))
		let flags: CGEventFlags = shift ? [.maskCommand, .maskShift] : .maskCommand
		let fired = await waitForCondition { self.mockInputSimulator.events == [.pressKey(50, flags)] }
		XCTAssertTrue(fired, "Resolving the buffered press must emit the double-tap action")
		await waitForTasks(0.3)
		XCTAssertEqual(mockInputSimulator.events, [.pressKey(50, flags)])
	}

	func testChordWinsOverReservedDoubleTap() async { await checkChordWins(realtime: false) }
	func testRealtimeChordWinsOverReservedDoubleTap() async { await checkChordWins(realtime: true) }

	private func checkChordWins(realtime: Bool) async {
		await install(.a, chord: true, realtime: realtime)
		let first = CFAbsoluteTimeGetCurrent() - 1
		// Replay the callback order from a delayed chord buffer. The second
		// physical press is 180 ms after the first release, independently of
		// how long this test's executor takes to resume on a busy CI host.
		controllerService.emitInputEvent(.buttonPressed(.a), timing: .physicalPressBegan(first + 0.2))
		controllerService.emitInputEvent(.buttonPressed(.a), timing: .resolved(first))
		controllerService.emitInputEvent(.buttonReleased(.a, holdDuration: 0.02), timing: .resolved(first + 0.02))
		let state = mappingEngine.state
		let reserved = await waitForCondition {
			state.lock.withLock { state.pendingDoubleTapPressTime[.a] == first + 0.2 }
		}
		XCTAssertTrue(reserved, "The in-time press must reserve the pending double")
		XCTAssertTrue(mockInputSimulator.events.isEmpty, "Reservation cannot emit an action before chord resolution")
		controllerService.emitInputEvent(.chordDetected([.a, .b]),
			timing: .chordResolved([.a: first + 0.2, .b: first + 0.22]))
		let chordFired = await waitForCondition { self.mockInputSimulator.events == [.pressKey(3, [])] }
		XCTAssertTrue(chordFired)
		controllerService.emitInputEvent(.buttonReleased(.a, holdDuration: 0.2), timing: .resolved(first + 0.4))
		controllerService.emitInputEvent(.buttonReleased(.b, holdDuration: 0.18), timing: .resolved(first + 0.4))
		await waitForTasks(0.35)
		XCTAssertEqual(mockInputSimulator.events, [.pressKey(3, [])])
	}

	func testFastFlushWithDelayedQueueUsesPhysicalTimes() async {
		await install()
		let first = CFAbsoluteTimeGetCurrent() - 1
		await MainActor.run {
			// Fast double-tap flushing can announce DOWN #2 before tap #1's
			// buffered callbacks reach the engine. Both are already old here.
			controllerService.emitInputEvent(.buttonPressed(.dpadUp), timing: .physicalPressBegan(first + 0.2))
			controllerService.emitInputEvent(.buttonPressed(.dpadUp), timing: .resolved(first))
			controllerService.emitInputEvent(.buttonReleased(.dpadUp, holdDuration: 0.02), timing: .resolved(first + 0.02))
			controllerService.emitInputEvent(.buttonPressed(.dpadUp), timing: .resolved(first + 0.2))
			controllerService.emitInputEvent(.buttonReleased(.dpadUp, holdDuration: 0.02), timing: .resolved(first + 0.22))
		}
		await waitForTasks(0.15)
		XCTAssertEqual(mockInputSimulator.events, [.pressKey(50, .maskCommand)])
	}

	func testGenuinelyLateTapRemainsTwoSinglesAfterQueueDelay() async {
		await install()
		let first = CFAbsoluteTimeGetCurrent() - 1
		await MainActor.run {
			controllerService.emitInputEvent(.buttonPressed(.dpadUp), timing: .physicalPressBegan(first + 0.4))
			controllerService.emitInputEvent(.buttonPressed(.dpadUp), timing: .resolved(first))
			controllerService.emitInputEvent(.buttonReleased(.dpadUp, holdDuration: 0.02), timing: .resolved(first + 0.02))
			controllerService.emitInputEvent(.buttonPressed(.dpadUp), timing: .resolved(first + 0.4))
			controllerService.emitInputEvent(.buttonReleased(.dpadUp, holdDuration: 0.02), timing: .resolved(first + 0.42))
		}
		await waitForTasks(0.15)
		XCTAssertEqual(mockInputSimulator.events, [.pressKey(48, .maskCommand), .pressKey(48, .maskCommand)])
	}

	func testDisableClearsReservationWithoutOutput() async {
		await install(threshold: 1)
		await firstTap()
		await MainActor.run { controllerService.buttonPressed(.dpadUp) }
		let state = await MainActor.run { mappingEngine.state }
		let reserved = await waitForCondition {
			state.lock.withLock { state.pendingDoubleTapPressTime[.dpadUp] != nil }
		}
		XCTAssertTrue(reserved)
		await MainActor.run {
			mappingEngine.disable()
			controllerService.buttonReleased(.dpadUp)
		}
		await waitForTasks(1.2)  // Past the double-tap window.
		XCTAssertTrue(mockInputSimulator.events.filter {
			if case .pressKey = $0 { return true }; return false
		}.isEmpty)
		XCTAssertTrue(state.lock.withLock { state.pendingDoubleTapPressTime.isEmpty && state.unresolvedPhysicalTapPresses.isEmpty })
	}

	func testHoldRepeatAndLongHoldKeepExistingTimingPaths() {
		let mapping = KeyMapping(keyCode: 48, doubleTapMapping: DoubleTapMapping(keyCode: 50))
		XCTAssertTrue(MappingEngine.usesPhysicalDoubleTapTiming(mapping))
		var held = mapping; held.isHoldModifier = true
		XCTAssertFalse(MappingEngine.usesPhysicalDoubleTapTiming(held))
		var repeated = mapping; repeated.repeatMapping = RepeatMapping(enabled: true)
		XCTAssertFalse(MappingEngine.usesPhysicalDoubleTapTiming(repeated))
		var longHeld = mapping; longHeld.longHoldMapping = LongHoldMapping(keyCode: 1)
		XCTAssertFalse(MappingEngine.usesPhysicalDoubleTapTiming(longHeld))
	}

	func testProfileSwitchDiscardsBufferedOldPressButAllowsNewTap() async {
		await install()
		await firstTap()
		await MainActor.run { controllerService.buttonPressed(.dpadUp) }
		let state = await MainActor.run { mappingEngine.state }
		let reserved = await waitForCondition {
			state.lock.withLock { state.pendingDoubleTapPressTime[.dpadUp] != nil }
		}
		XCTAssertTrue(reserved)
		await MainActor.run {
			profileManager.installTestProfile(Profile(name: "New context", buttonMappings: [.dpadUp: KeyMapping(keyCode: 9)]))
		}
		await waitForTasks(0.2)
		await MainActor.run { controllerService.buttonReleased(.dpadUp) }
		await waitForTasks(0.35)
		XCTAssertTrue(mockInputSimulator.events.filter {
			if case .pressKey = $0 { return true }; return false
		}.isEmpty, "Buffered press from the old profile cannot become an action in the new profile")
		await MainActor.run {
			controllerService.buttonPressed(.dpadUp)
			controllerService.buttonReleased(.dpadUp)
		}
		await waitForTasks(0.35)
		XCTAssertEqual(mockInputSimulator.events.filter {
			if case .pressKey = $0 { return true }; return false
		}, [.pressKey(9, [])])
		XCTAssertTrue(state.lock.withLock { state.physicalTapPressOwners.isEmpty })
	}

	func testLockUnlockCannotReviveAReservedOldPress() async {
		// Wide enough that a slow machine still sees the second press as a double tap.
		await install(threshold: 1)
		await firstTap()
		await MainActor.run { controllerService.buttonPressed(.dpadUp) }
		let state = await MainActor.run { mappingEngine.state }
		let reserved = await waitForCondition {
			state.lock.withLock { state.pendingDoubleTapPressTime[.dpadUp] != nil }
		}
		XCTAssertTrue(reserved)
		XCTAssertTrue(mappingEngine.performLockToggle())
		XCTAssertFalse(mappingEngine.performLockToggle())
		await waitForTasks(0.2)
		await MainActor.run { controllerService.buttonReleased(.dpadUp) }
		await waitForTasks(1.2)  // Past the double-tap window.
		XCTAssertTrue(mockInputSimulator.events.filter {
			if case .pressKey = $0 { return true }; return false
		}.isEmpty)
	}
}
