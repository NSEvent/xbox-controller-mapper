import CoreGraphics
import XCTest
@testable import ControllerKeys

final class SurfaceDialIdentityTests: XCTestCase {
	func testMatchesSurfaceDialVendorAndProduct() {
		XCTAssertTrue(SurfaceDialIdentity.matches(vendorID: 0x045E, productID: 0x091B))
		XCTAssertFalse(SurfaceDialIdentity.matches(vendorID: 0x045E, productID: 0x0B13), "Xbox controllers share Microsoft's vendor ID")
		XCTAssertFalse(SurfaceDialIdentity.matches(vendorID: nil, productID: nil))
	}

	func testDialButtonsAreHiddenFromGamepadLayouts() {
		for button in ControllerButton.surfaceDialButtons {
			XCTAssertTrue(button.isSurfaceDialOnly)
			XCTAssertEqual(button.category, .special)
		}
		XCTAssertFalse(ControllerButton.a.isSurfaceDialOnly)
	}
}

/// Reports below are verbatim captures from a Surface Dial over BLE
/// (`Scripts/probe-surface-dial.swift`, 2026-11-12).
final class SurfaceDialReportDecoderTests: XCTestCase {
	private func report(_ hex: String) -> [UInt8] {
		hex.split(separator: " ").map { UInt8($0, radix: 16)! }
	}

	func testDetentsAreSignedSixteenBitDeltas() {
		var decoder = SurfaceDialReportDecoder()
		XCTAssertEqual(decoder.process(report: report("01 02 01 00 0a 0b 0c 0d 3a")), [.rotate(1)])
		XCTAssertEqual(decoder.process(report: report("01 02 ff ff 0a 0b 0c 0d 3a")), [.rotate(-1)])
		XCTAssertEqual(decoder.process(report: report("01 02 03 00 0a 0b 0c 0d 3a")), [.rotate(3)])
	}

	func testHandOnDialAloneIsNotAPress() {
		var decoder = SurfaceDialReportDecoder()
		XCTAssertEqual(decoder.process(report: report("01 02 00 00 0a 0b 0c 0d 3a")), [])
		XCTAssertEqual(decoder.process(report: report("01 00 00 00 0a 0b 0c 0d 3a")), [])
	}

	func testHeldPressRepeatsProduceOneEdgeEach() {
		var decoder = SurfaceDialReportDecoder()
		XCTAssertEqual(decoder.process(report: report("01 03 00 00 0a 0b 0c 0d 3a")), [.press(true)])
		XCTAssertEqual(decoder.process(report: report("01 03 00 00 0a 0b 0c 0d 3a")), [], "the press bit repeats while held")
		XCTAssertEqual(decoder.process(report: report("01 03 01 00 0a 0b 0c 0d 3a")), [.rotate(1)], "turning while pressed")
		XCTAssertEqual(decoder.process(report: report("01 02 00 00 0a 0b 0c 0d 3a")), [.press(false)])
	}

	func testSystemControlAndShortReportsAreIgnored() {
		var decoder = SurfaceDialReportDecoder()
		XCTAssertEqual(decoder.process(report: report("32 02")), [])
		XCTAssertEqual(decoder.process(report: []), [])
	}

	func testResetReleasesAHeldPress() {
		var decoder = SurfaceDialReportDecoder()
		_ = decoder.process(report: report("01 03 00 00 0a 0b 0c 0d 3a"))
		XCTAssertEqual(decoder.reset(), [.press(false)])
		XCTAssertEqual(decoder.reset(), [])
	}

	func testFineTicksGatherIntoDetents() {
		var decoder = SurfaceDialReportDecoder(ticksPerDetent: 10)
		for _ in 0..<9 {
			XCTAssertEqual(decoder.process(report: report("01 02 ff ff 0a 0b 0c 0d 3a")), [.motion(ticks: -1)])
		}
		XCTAssertEqual(decoder.process(report: report("01 02 ff ff 0a 0b 0c 0d 3a")), [.motion(ticks: -1), .rotate(-1)])
		XCTAssertEqual(decoder.process(report: report("01 02 eb ff 0a 0b 0c 0d 3a")), [.motion(ticks: -21), .rotate(-2)])
		XCTAssertEqual(decoder.process(report: report("01 02 f7 ff 0a 0b 0c 0d 3a")), [.motion(ticks: -9), .rotate(-1)],
					   "carries the remainder")
	}

	func testSmallTurnBackIsReportedBeforeADetent() {
		var decoder = SurfaceDialReportDecoder(ticksPerDetent: 10)
		_ = decoder.process(report: report("01 02 f6 ff 0a 0b 0c 0d 3a"))
		XCTAssertEqual(decoder.process(report: report("01 02 01 00 0a 0b 0c 0d 3a")), [.motion(ticks: 1), .turnedBack],
					   "1° is enough")
		XCTAssertEqual(decoder.process(report: report("01 02 01 00 0a 0b 0c 0d 3a")), [.motion(ticks: 1)], "once per reversal")
		XCTAssertEqual(decoder.process(report: report("01 02 08 00 0a 0b 0c 0d 3a")), [.motion(ticks: 8), .rotate(1)],
					   "the new direction counts its detent from where it turned")
	}

	func testFirstTurnAndStandardResolutionNeverReportTurningBack() {
		var fine = SurfaceDialReportDecoder(ticksPerDetent: 10)
		XCTAssertEqual(fine.process(report: report("01 02 05 00 0a 0b 0c 0d 3a")), [.motion(ticks: 5)])
		var standard = SurfaceDialReportDecoder()
		_ = standard.process(report: report("01 02 01 00 0a 0b 0c 0d 3a"))
		XCTAssertEqual(standard.process(report: report("01 02 fe ff 0a 0b 0c 0d 3a")), [.rotate(-2)])
	}
}

final class SurfaceDialResolutionTests: XCTestCase {
	/// Feature report 1 as read from the Dial (36 steps per turn).
	private let captured: [UInt8] = [0x01, 0x24, 0x00, 0x00, 0x01, 0x05, 0x50, 0x00]

	func testReadsAndSetsStepsPerTurnKeepingHapticSettings() {
		XCTAssertEqual(SurfaceDialResolution.stepsPerTurn(in: captured), 36)
		let fine = SurfaceDialResolution.report(captured, settingStepsPerTurn: SurfaceDialResolution.fineStepsPerTurn)
		XCTAssertEqual(fine, [0x01, 0x68, 0x01, 0x00, 0x01, 0x05, 0x50, 0x00])
		XCTAssertEqual(SurfaceDialResolution.fineTicksPerDetent, 10)
	}

	func testRejectsOtherReports() {
		XCTAssertNil(SurfaceDialResolution.stepsPerTurn(in: [0x02, 0x24, 0x00]))
		XCTAssertNil(SurfaceDialResolution.report([0x01], settingStepsPerTurn: 360))
	}
}

final class SurfaceDialRotationRouterTests: XCTestCase {
	func testActionDirectionTapsOncePerDetent() {
		XCTAssertEqual(SurfaceDialRotationRouter.route(detents: 3, binding: .action),
					   Array(repeating: .tap(.surfaceDialRotateClockwise), count: 3))
		XCTAssertEqual(SurfaceDialRotationRouter.route(detents: -2, binding: .action),
					   Array(repeating: .tap(.surfaceDialRotateCounterclockwise), count: 2))
	}

	func testUnmappedClockwiseScrollsDown() {
		XCTAssertEqual(SurfaceDialRotationRouter.route(detents: 2, binding: .unmapped), [.scroll(detents: 2)])
		XCTAssertEqual(SurfaceDialRotationRouter.route(detents: -1, binding: .unmapped), [.scroll(detents: -1)])
		XCTAssertEqual(SurfaceDialRotationRouter.route(detents: 0, binding: .action), [])
	}

	func testScrollMappingsFollowTheirKeyNotTheTurnDirection() {
		// Scroll (Reversed): clockwise is mapped to Scroll Up.
		XCTAssertEqual(SurfaceDialRotationRouter.route(detents: 2, binding: .scroll(pageDown: false)), [.scroll(detents: -2)])
		XCTAssertEqual(SurfaceDialRotationRouter.route(detents: -2, binding: .scroll(pageDown: true)), [.scroll(detents: 2)])
	}

	func testBindingClassification() {
		XCTAssertEqual(SurfaceDialRotationBinding(nil), .unmapped)
		XCTAssertEqual(SurfaceDialRotationBinding(KeyMapping()), .unmapped)
		XCTAssertEqual(SurfaceDialRotationBinding(KeyMapping(keyCode: KeyCodeMapping.scrollDown)), .scroll(pageDown: true))
		XCTAssertEqual(SurfaceDialRotationBinding(KeyMapping(keyCode: KeyCodeMapping.scrollUp)), .scroll(pageDown: false))
		let shiftScroll = KeyMapping(keyCode: KeyCodeMapping.scrollDown,
									 modifiers: ModifierFlags(command: false, option: false, shift: true, control: false))
		XCTAssertEqual(SurfaceDialRotationBinding(shiftScroll), .action, "modified scroll keeps the engine's handling")
		XCTAssertEqual(SurfaceDialRotationBinding(KeyMapping(keyCode: KeyCodeMapping.volumeUp)), .action)
	}

	func testHapticClickUsesTheClickWaveform() {
		XCTAssertEqual(SurfaceDialHaptics.clickReport(), [0x01, 0x00, 0x03, 0x00, 0x00])
	}
}

final class SurfaceDialScrollModelTests: XCTestCase {
	private typealias Model = SurfaceDialScrollModel

	func testSlowTurnsStepOncePerDetent() {
		var model = Model()
		// ~6 detents/s, like the captured slow turn.
		for index in 0..<5 {
			XCTAssertEqual(model.detent(direction: 1, at: Double(index) * 0.16), Model.stepPixels)
		}
		XCTAssertFalse(model.isGliding)
		XCTAssertEqual(model.detent(direction: -1, at: 1.0), -Model.stepPixels)
	}

	func testFastSpinGlidesAndAccelerates() {
		var model = Model()
		var time = 0.0
		// ~22 detents/s, like the captured fast spin.
		for _ in 0..<10 {
			_ = model.detent(direction: 1, at: time)
			time += 0.045
		}
		XCTAssertTrue(model.isGliding)
		let unaccelerated = model.rate * Model.stepPixels
		XCTAssertGreaterThan(model.velocity, unaccelerated * 1.5, "fast spins accelerate")

		// After the spin stops, the glide keeps moving and then settles.
		var glided = 0.0
		var frames = 0
		while model.isGliding && frames < 600 {
			time += 1.0 / 120
			glided += model.frame(at: time)
			frames += 1
		}
		XCTAssertGreaterThan(glided, Model.stepPixels * 5)
		XCTAssertFalse(model.isGliding, "friction stops the glide")
		XCTAssertLessThan(frames, 240, "within about 2 seconds")
	}

	func testReversingCatchesTheGlideWithoutScrollingBack() {
		var model = Model()
		var time = 0.0
		for _ in 0..<10 { _ = model.detent(direction: 1, at: time); time += 0.04 }
		XCTAssertTrue(model.isGliding)
		XCTAssertEqual(model.detent(direction: -1, at: time), 0, "the catching detent doesn't scroll back")
		XCTAssertFalse(model.isGliding)
		XCTAssertEqual(model.frame(at: time + 0.1), 0, "nothing keeps coasting")
		XCTAssertEqual(model.detent(direction: -1, at: time + 0.5), -Model.stepPixels, "then turning back scrolls normally")
	}

	func testCapturedShortFlickGlidesAndCanBeCaughtMidCoast() {
		var model = Model()
		// Two detents 15 ms apart, a captured short flick.
		_ = model.detent(direction: -1, at: 0)
		_ = model.detent(direction: -1, at: 0.015)
		XCTAssertTrue(model.isGliding)
		var time = 0.015
		var coasted = 0.0
		for _ in 0..<12 {
			time += 1.0 / 120
			coasted += model.frame(at: time)
		}
		XCTAssertLessThan(coasted, -Model.stepPixels * 2, "the flick coasts upward")
		XCTAssertEqual(model.detent(direction: 1, at: time), 0)
		XCTAssertFalse(model.isGliding)
	}

	func testSlowReversalStillStepsImmediately() {
		var model = Model()
		XCTAssertEqual(model.detent(direction: 1, at: 0), Model.stepPixels)
		XCTAssertEqual(model.detent(direction: -1, at: 0.2), -Model.stepPixels, "no glide, so nothing to catch")
	}

	/// Feeds fine reports (time, ticks) the way the service does: motion
	/// first, then any detents they complete.
	private func replay(_ reports: [(Double, Int)], into model: inout Model) -> Double {
		var remainder = 0
		var total = 0.0
		for (time, ticks) in reports {
			total += model.frame(at: time)
			model.motion(ticks: ticks, ticksPerDetent: 10, at: time)
			remainder += ticks
			let detents = remainder / 10
			remainder -= detents * 10
			for _ in 0..<abs(detents) { total += model.detent(direction: detents > 0 ? 1 : -1, at: time) }
		}
		return total
	}

	private func coast(_ model: inout Model, from start: Double) -> Double {
		var time = start
		var total = 0.0
		for _ in 0..<240 {
			time += 1.0 / 120
			total += model.frame(at: time)
		}
		return total
	}

	func testCapturedFifteenDegreeFlickGlidesFromItsOnlyDetent() {
		var model = Model()
		// A captured 15° flick in 90 ms: one detent, released at ~180°/s.
		let flick: [(Double, Int)] = [(0, -1), (0.015, -1), (0.030, -1), (0.030, -1), (0.045, -1), (0.045, -2),
									  (0.060, -1), (0.060, -1), (0.075, -2), (0.075, -1), (0.090, -1), (0.090, -2)]
		_ = replay(flick, into: &model)
		XCTAssertTrue(model.isGliding)
		XCTAssertLessThan(coast(&model, from: 0.090), -Model.stepPixels * 5, "the flick coasts upward")
		XCTAssertFalse(model.isGliding)
	}

	func testFineTurnThatSettlesToAStopDoesNotGlide() {
		var model = Model()
		// Brisk (~200°/s) then easing off to ~70°/s before letting go.
		var reports: [(Double, Int)] = (0..<6).map { (Double($0) * 0.015, 3) }
		reports += (6..<14).map { (Double($0) * 0.015, 1) }
		_ = replay(reports, into: &model)
		XCTAssertEqual(coast(&model, from: 13 * 0.015), 0, accuracy: 1, "nothing glides past the last step")
		XCTAssertFalse(model.isGliding)
	}

	func testPauseStartsAFreshSlowTurn() {
		var model = Model()
		var time = 0.0
		for _ in 0..<10 { _ = model.detent(direction: 1, at: time); time += 0.04 }
		let leftover = model.pending
		XCTAssertEqual(model.detent(direction: 1, at: time + 1), Model.stepPixels + leftover, accuracy: 0.001,
					   "a slow step lands any still-easing distance at once")
		XCTAssertFalse(model.isGliding)
	}

	func testEverySpinningDetentMovesThePageImmediately() {
		var model = Model()
		var time = 0.0
		var immediate: [Double] = []
		for _ in 0..<8 {
			immediate.append(model.detent(direction: 1, at: time))
			time += 0.045
		}
		XCTAssertTrue(immediate.allSatisfy { $0 >= Model.stepPixels * Model.immediateShare },
					  "no detent may wait for the next frame: \(immediate)")
		// The rest eases in within a few frames (~15 ms time constant).
		let before = model.pending
		_ = model.frame(at: time - 0.045 + 0.030)
		XCTAssertLessThan(abs(model.pending), abs(before) * 0.2)
	}

	func testSteadySpinDistanceMatchesAcceleratedSteps() {
		var model = Model()
		var time = 0.0
		var total = 0.0
		for _ in 0..<20 {
			total += model.detent(direction: 1, at: time)
			for frame in 1...5 { total += model.frame(at: time + Double(frame) / 120) }
			time += 0.045
		}
		// Well above unaccelerated 20 × 32 px.
		XCTAssertGreaterThan(total, 20 * Model.stepPixels * 1.5)
	}
}

@MainActor
final class SurfaceDialMappingTests: MappingEngineTestCase {
	private func configure(_ mappings: [ControllerButton: KeyMapping]) {
		controllerService.setSurfaceDialConnected(true)
		profileManager.setActiveProfile(Profile(name: "Dial", buttonMappings: mappings))
	}

	private func pressCount(_ keyCode: CGKeyCode) -> Int {
		mockInputSimulator.events.filter { if case .pressKey(keyCode, _) = $0 { return true }; return false }.count
	}

	func testDialPressAndRotationTapsReachTheMappingEngine() async {
		configure([
			.surfaceDialPress: KeyMapping(keyCode: 49),
			.surfaceDialRotateClockwise: KeyMapping(keyCode: 124),
		])
		controllerService.handleSurfaceDialInput(button: .surfaceDialPress, pressed: true)
		controllerService.handleSurfaceDialInput(button: .surfaceDialPress, pressed: false)
		for _ in 0..<3 {
			controllerService.handleSurfaceDialInput(button: .surfaceDialRotateClockwise, pressed: true)
			controllerService.handleSurfaceDialInput(button: .surfaceDialRotateClockwise, pressed: false)
		}
		let fired = await waitForCondition { self.pressCount(49) == 1 && self.pressCount(124) == 3 }
		XCTAssertTrue(fired, "one press and three detents should fire 1 + 3 key presses; got \(self.mockInputSimulator.events)")
	}

	func testFastTurnFiresEveryDetentWithoutWaitingForChords() async {
		configure([.surfaceDialRotateClockwise: KeyMapping(keyCode: KeyCodeMapping.volumeUp)])
		XCTAssertTrue(ControllerButton.surfaceDialRotateClockwise.isDetentStep)
		XCTAssertFalse(ControllerButton.surfaceDialPress.isDetentStep, "Press can still start a chord")
		XCTAssertTrue(ControllerButton.mxMasterWheelDown.isDetentStep, "wheel notches are steps too")
		XCTAssertFalse(ControllerButton.mxMasterBack.isDetentStep)
		// A quick quarter turn: 9 detents back to back, as the HID thread sends them.
		for _ in 0..<9 {
			controllerService.handleSurfaceDialInput(button: .surfaceDialRotateClockwise, pressed: true)
			controllerService.handleSurfaceDialInput(button: .surfaceDialRotateClockwise, pressed: false)
		}
		let fired = await waitForCondition { self.pressCount(KeyCodeMapping.volumeUp) == 9 }
		XCTAssertTrue(fired, "every detent steps the volume; got \(self.pressCount(KeyCodeMapping.volumeUp))")
	}

	func testEffectiveBindingDecidesTapVersusScroll() async {
		configure([.surfaceDialRotateClockwise: KeyMapping(keyCode: 124)])
		let resolved = await waitForCondition {
			SurfaceDialRotationBinding(self.mappingEngine.effectiveMappingInActiveProfile(for: .surfaceDialRotateClockwise)) == .action
		}
		XCTAssertTrue(resolved)
		XCTAssertEqual(SurfaceDialRotationBinding(mappingEngine.effectiveMappingInActiveProfile(for: .surfaceDialRotateCounterclockwise)), .unmapped)
	}
}

final class SurfaceDialRotationPresetTests: XCTestCase {
	func testEveryPresetRoundTripsThroughItsMappings() {
		for preset in SurfaceDialRotationPreset.selectable {
			var mappings: [ControllerButton: KeyMapping] = [:]
			preset.apply(to: &mappings)
			XCTAssertEqual(SurfaceDialRotationPreset.resolved(from: mappings), preset, preset.rawValue)
		}
	}

	func testPresetActionsPerDirection() {
		var mappings: [ControllerButton: KeyMapping] = [:]
		SurfaceDialRotationPreset.scroll.apply(to: &mappings)
		XCTAssertEqual(mappings[.surfaceDialRotateClockwise]?.keyCode, KeyCodeMapping.scrollDown)
		XCTAssertEqual(mappings[.surfaceDialRotateCounterclockwise]?.keyCode, KeyCodeMapping.scrollUp)

		SurfaceDialRotationPreset.zoom.apply(to: &mappings)
		XCTAssertEqual(mappings[.surfaceDialRotateClockwise]?.keyCode, KeyCodeMapping.equal)
		XCTAssertEqual(mappings[.surfaceDialRotateClockwise]?.modifiers.command, true)
		XCTAssertEqual(mappings[.surfaceDialRotateCounterclockwise]?.keyCode, KeyCodeMapping.minus)

		SurfaceDialRotationPreset.zoomReversed.apply(to: &mappings)
		XCTAssertEqual(mappings[.surfaceDialRotateClockwise]?.keyCode, KeyCodeMapping.minus)

		SurfaceDialRotationPreset.brightness.apply(to: &mappings)
		XCTAssertEqual(mappings[.surfaceDialRotateClockwise]?.keyCode, KeyCodeMapping.brightnessUp)
		XCTAssertEqual(mappings[.surfaceDialRotateCounterclockwise]?.keyCode, KeyCodeMapping.brightnessDown)
	}

	func testEditingOneDirectionMakesItCustom() {
		var mappings: [ControllerButton: KeyMapping] = [:]
		XCTAssertEqual(SurfaceDialRotationPreset.resolved(from: mappings), .custom, "unmapped is not a preset")
		SurfaceDialRotationPreset.volume.apply(to: &mappings)
		mappings[.surfaceDialRotateClockwise]?.keyCode = KeyCodeMapping.brightnessUp
		XCTAssertEqual(SurfaceDialRotationPreset.resolved(from: mappings), .custom)
	}

	func testPresetLeavesPressMappingAlone() {
		var mappings: [ControllerButton: KeyMapping] = [.surfaceDialPress: KeyMapping(keyCode: 49)]
		SurfaceDialRotationPreset.scrollReversed.apply(to: &mappings)
		XCTAssertEqual(mappings[.surfaceDialPress]?.keyCode, 49)
	}
}

@MainActor
final class SurfaceDialPresetProfileTests: MappingEngineTestCase {
	func testSettingAPresetUpdatesTheActiveProfileAndEnablesTaps() async {
		profileManager.setActiveProfile(Profile(name: "Dial", buttonMappings: [:]))
		profileManager.setSurfaceDialRotationPreset(.zoom)
		let mappings = profileManager.activeProfile?.buttonMappings ?? [:]
		XCTAssertEqual(SurfaceDialRotationPreset.resolved(from: mappings), .zoom)
		let resolved = await waitForCondition { self.mappingEngine.hasEffectiveBinding(for: .surfaceDialRotateCounterclockwise) }
		XCTAssertTrue(resolved, "a preset maps both directions")
	}
}
