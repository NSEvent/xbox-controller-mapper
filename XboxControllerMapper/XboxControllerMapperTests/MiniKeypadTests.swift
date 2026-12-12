import IOKit.hid
import XCTest
@testable import ControllerKeys

final class MiniKeypadIdentityTests: XCTestCase {
	func testMatchesPCsensorMK321UOnly() {
		XCTAssertTrue(MiniKeypadIdentity.matches(vendorID: 0x3553, productID: 0xC011))
		XCTAssertFalse(MiniKeypadIdentity.matches(vendorID: 0x3553, productID: 0xB001), "PCsensor foot switch")
		XCTAssertFalse(MiniKeypadIdentity.matches(vendorID: 0x05F3, productID: 0x00FF), "VEC pedal")
		XCTAssertFalse(MiniKeypadIdentity.matches(vendorID: nil, productID: nil))
	}

	@MainActor
	func testDriverDescriptorMatchesOnlyTheKeypad() {
		let descriptor = MiniKeypadHIDDriverDescriptor()
		XCTAssertEqual(descriptor.matchingCriteria, [.vendorProduct(vendorID: 0x3553, productID: 0xC011)])
		XCTAssertEqual(CFArrayGetCount(descriptor.matchingCFArray), 1)
	}

	func testKeyboardIsNotAdoptedByGenericHIDPath() {
		let usages = GenericHIDDriverDescriptor.standardControllerCriteria
		XCTAssertFalse(usages.contains(.usage(page: Int(kHIDPage_GenericDesktop), usage: Int(kHIDUsage_GD_Keyboard))))
	}
}

final class MiniKeypadReportDecoderTests: XCTestCase {
	private typealias Event = MiniKeypadReportDecoder.Event

	/// Distinct outputs per key, one per report channel.
	private let mixed: [ControllerButton: Set<MiniKeypadReportDecoder.Token>] = [
		.miniKeypadLeft: [.key(0xE0), .key(0x06)],   // Ctrl+C
		.miniKeypadMiddle: [.key(0xE0), .key(0x19)], // Ctrl+V
		.miniKeypadRight: [.consumer(0xCD)],          // Play/Pause
	]

	private func boot(_ modifiers: UInt8 = 0, _ keys: UInt8...) -> [UInt8] {
		[0x01, modifiers, 0x00] + keys + Array(repeating: 0, count: 6 - keys.count)
	}

	private func nkro(_ usages: UInt16...) -> [UInt8] {
		var report = [UInt8](repeating: 0, count: MiniKeypadReportDecoder.nkroReportLength)
		for usage in usages {
			let bit = Int(usage) - 0x04
			report[bit / 8] |= 1 << (bit % 8)
		}
		return report
	}

	func testBootKeyboardReportsPressAndReleaseEachKey() {
		var decoder = MiniKeypadReportDecoder(keySignatures: [
			.miniKeypadLeft: [.key(0x1E)], .miniKeypadMiddle: [.key(0x1F)], .miniKeypadRight: [.key(0x20)],
		])
		XCTAssertEqual(decoder.process(report: boot(0, 0x1E), reportID: 1), [Event(button: .miniKeypadLeft, pressed: true)])
		XCTAssertEqual(decoder.process(report: boot(), reportID: 1), [Event(button: .miniKeypadLeft, pressed: false)])
		XCTAssertEqual(decoder.process(report: boot(0, 0x20), reportID: 1), [Event(button: .miniKeypadRight, pressed: true)])
		XCTAssertEqual(decoder.process(report: boot(0, 0x20), reportID: 1), [], "a repeated snapshot is not a new press")
		XCTAssertEqual(decoder.process(report: boot(), reportID: 1), [Event(button: .miniKeypadRight, pressed: false)])
	}

	func testNKROBitmapMapsBitToUsage() {
		XCTAssertEqual(MiniKeypadReportDecoder.snapshot(report: nkro(0x04, 0x1F, 0xDB), reportID: 0)?.tokens,
		               [.key(0x04), .key(0x1F), .key(0xDB)])
		var decoder = MiniKeypadReportDecoder(keySignatures: [.miniKeypadMiddle: [.key(0x1F)]])
		XCTAssertEqual(decoder.process(report: nkro(0x1F), reportID: 0), [Event(button: .miniKeypadMiddle, pressed: true)])
		XCTAssertEqual(decoder.process(report: nkro(), reportID: 0), [Event(button: .miniKeypadMiddle, pressed: false)])
	}

	func testModifierCombosStayDistinctAndChordIndependently() {
		var decoder = MiniKeypadReportDecoder(keySignatures: mixed)
		XCTAssertEqual(decoder.process(report: boot(0x01, 0x06), reportID: 1), [Event(button: .miniKeypadLeft, pressed: true)])
		// Middle joins: both combos are now fully present.
		XCTAssertEqual(decoder.process(report: boot(0x01, 0x06, 0x19), reportID: 1), [Event(button: .miniKeypadMiddle, pressed: true)])
		XCTAssertEqual(decoder.process(report: boot(0x01, 0x19), reportID: 1), [Event(button: .miniKeypadLeft, pressed: false)])
		XCTAssertEqual(decoder.process(report: boot(), reportID: 1), [Event(button: .miniKeypadMiddle, pressed: false)])
		XCTAssertEqual(decoder.process(report: boot(0, 0x06), reportID: 1), [], "C without Ctrl is not the left key")
	}

	func testConsumerAndMouseReportsResolveKeys() {
		var decoder = MiniKeypadReportDecoder(keySignatures: mixed)
		XCTAssertEqual(decoder.process(report: [0x03, 0x00, 0xCD, 0x00], reportID: 3), [Event(button: .miniKeypadRight, pressed: true)])
		XCTAssertEqual(decoder.process(report: [0x03, 0x00, 0x00, 0x00], reportID: 3), [Event(button: .miniKeypadRight, pressed: false)])

		var mouse = MiniKeypadReportDecoder(keySignatures: [.miniKeypadLeft: [.mouse(1)], .miniKeypadRight: [.mouse(2)]])
		XCTAssertEqual(mouse.process(report: [0x02, 0x02, 0, 0, 0], reportID: 2), [Event(button: .miniKeypadRight, pressed: true)])
		XCTAssertEqual(mouse.process(report: [0x02, 0x00, 0, 0, 0], reportID: 2), [Event(button: .miniKeypadRight, pressed: false)])
	}

	func testChannelsCombineAcrossInterfaces() {
		var decoder = MiniKeypadReportDecoder(keySignatures: [.miniKeypadLeft: [.key(0xE0), .key(0x06)]])
		// Modifier on the boot interface, key on the NKRO bitmap.
		XCTAssertEqual(decoder.process(report: boot(0x01), reportID: 1), [])
		XCTAssertEqual(decoder.process(report: nkro(0x06), reportID: 0), [Event(button: .miniKeypadLeft, pressed: true)])
		XCTAssertEqual(decoder.process(report: boot(), reportID: 1), [Event(button: .miniKeypadLeft, pressed: false)])
	}

	func testMalformedVendorAndRolloverReportsKeepHeldState() {
		var decoder = MiniKeypadReportDecoder(keySignatures: [.miniKeypadLeft: [.key(0x1E)]])
		_ = decoder.process(report: boot(0, 0x1E), reportID: 1)
		XCTAssertEqual(decoder.process(report: boot(0, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01), reportID: 1), [], "ErrorRollOver")
		XCTAssertEqual(decoder.process(report: [0x01, 0x00], reportID: 1), [], "truncated")
		XCTAssertEqual(decoder.process(report: [0x02, 0x00], reportID: 1), [], "ID byte disagrees with report ID")
		XCTAssertEqual(decoder.process(report: Array(repeating: 0, count: 26), reportID: 0), [], "short NKRO bitmap")
		XCTAssertEqual(decoder.process(report: [0x04] + Array(repeating: 0, count: 8), reportID: 4), [], "unknown report")
		XCTAssertEqual(decoder.process(report: [], reportID: 0), [])
		XCTAssertEqual(decoder.pressedButtons, [.miniKeypadLeft])
	}

	func testResetReleasesEveryHeldKeyLeftToRight() {
		var decoder = MiniKeypadReportDecoder(keySignatures: [
			.miniKeypadLeft: [.key(0x1E)], .miniKeypadMiddle: [.key(0x1F)], .miniKeypadRight: [.key(0x20)],
		])
		_ = decoder.process(report: boot(0, 0x20, 0x1E, 0x1F), reportID: 1)
		XCTAssertEqual(decoder.reset(), [
			Event(button: .miniKeypadLeft, pressed: false),
			Event(button: .miniKeypadMiddle, pressed: false),
			Event(button: .miniKeypadRight, pressed: false),
		])
		XCTAssertEqual(decoder.reset(), [])
	}

	/// Kevin's labelled capture, 2026-12-11: tap left, middle, right; hold
	/// left; press all three. Report 1 on the boot interface, ID byte kept.
	func testReplaysLabelledHardwareCapture() {
		let capture: [String] = [
			"01 00 00 04 00 00 00 00 00", "01 00 00 00 00 00 00 00 00",
			"01 00 00 05 00 00 00 00 00", "01 00 00 00 00 00 00 00 00",
			"01 00 00 06 00 00 00 00 00", "01 00 00 00 00 00 00 00 00",
			"01 00 00 04 00 00 00 00 00", "01 00 00 00 00 00 00 00 00",
			"01 00 00 05 00 00 00 00 00", "01 00 00 05 06 00 00 00 00", "01 00 00 05 06 04 00 00 00",
			"01 00 00 05 06 00 00 00 00", "01 00 00 06 00 00 00 00 00", "01 00 00 00 00 00 00 00 00",
		]
		var decoder = MiniKeypadReportDecoder()
		let events = capture.flatMap { line in
			decoder.process(report: line.split(separator: " ").map { UInt8($0, radix: 16)! }, reportID: 1)
		}
		let (left, middle, right) = (ControllerButton.miniKeypadLeft, ControllerButton.miniKeypadMiddle, ControllerButton.miniKeypadRight)
		XCTAssertEqual(events, [
			Event(button: left, pressed: true), Event(button: left, pressed: false),
			Event(button: middle, pressed: true), Event(button: middle, pressed: false),
			Event(button: right, pressed: true), Event(button: right, pressed: false),
			Event(button: left, pressed: true), Event(button: left, pressed: false),
			Event(button: middle, pressed: true), Event(button: right, pressed: true), Event(button: left, pressed: true),
			Event(button: left, pressed: false), Event(button: middle, pressed: false), Event(button: right, pressed: false),
		])
		XCTAssertTrue(decoder.pressedButtons.isEmpty)
	}

	func testFactorySignaturesCoverEachKeyDistinctly() {
		let signatures = MiniKeypadReportDecoder.factoryKeySignatures
		XCTAssertEqual(Set(signatures.keys), Set(ControllerButton.miniKeypadButtons))
		XCTAssertEqual(Set(signatures.values).count, 3, "each key needs its own output")
		XCTAssertFalse(signatures.values.contains { $0.isEmpty })
	}
}

@MainActor
final class MiniKeypadNativeKeyMapTests: XCTestCase {
	private let src = MiniKeypadNativeKeyMap.sourceKey
	private let dst = MiniKeypadNativeKeyMap.destinationKey

	func testBlockingMapCoversEveryKeyboardUsageAndKeepsUnrelatedEntries() {
		let consumer: [String: UInt64] = [src: 0xC_0000_00CD, dst: 0xC_0000_00B5]
		let installed = MiniKeypadNativeKeyMap.blockingMap(previous: [consumer])
		XCTAssertTrue(installed.contains(consumer))
		XCTAssertEqual(installed.count, 1 + (0xE7 - 0x04 + 1))
		XCTAssertTrue(installed.contains([src: 0x7_0000_0004, dst: 0x7_0000_0000]))
		XCTAssertTrue(installed.contains([src: 0x7_0000_00E7, dst: 0x7_0000_0000]))
	}

	func testBlockingReplacesOverlappingEntryAndRestoresIt() {
		let escapeToF18: [String: UInt64] = [src: 0x7_0000_0029, dst: 0x7_0000_006D]
		let installed = MiniKeypadNativeKeyMap.blockingMap(previous: [escapeToF18])
		XCTAssertFalse(installed.contains(escapeToF18))
		XCTAssertEqual(MiniKeypadNativeKeyMap.blockingMap(previous: installed), installed, "idempotent")
		XCTAssertEqual(
			MiniKeypadNativeKeyMap.restoredMap(previous: [escapeToF18], installed: installed, current: installed),
			[escapeToF18]
		)
	}

	func testRestorePreservesAnotherRemappersInterveningChange() {
		let installed = MiniKeypadNativeKeyMap.blockingMap(previous: [])
		let extra: [String: UInt64] = [src: 0xC_0000_00E9, dst: 0xC_0000_00EA]
		XCTAssertEqual(
			MiniKeypadNativeKeyMap.restoredMap(previous: [], installed: installed, current: installed + [extra]),
			[extra]
		)
	}
}

final class MiniKeypadButtonInventoryTests: XCTestCase {
	func testKeypadButtonsStayOffGamepadLayouts() {
		for button in ControllerButton.miniKeypadButtons {
			XCTAssertTrue(button.isMiniKeypadOnly)
			XCTAssertTrue(button.isAuxiliaryDeviceButton, "keypad input must not buzz the gamepad")
			XCTAssertFalse(ControllerButton.xboxButtons.contains(button))
			XCTAssertFalse(ControllerButton.dualSenseButtons.contains(button))
			XCTAssertFalse(ControllerButton.dualShockButtons.contains(button))
			XCTAssertFalse(ControllerButton.nintendoButtons.contains(button))
		}
	}

	func testKeypadLayoutExposesExactlyThreeKeys() {
		let descriptor = ControllerVisualDescriptor.concrete(for: .miniKeypad)!
		XCTAssertEqual(descriptor.supportedButtons, Set(ControllerButton.miniKeypadButtons))
		XCTAssertFalse(descriptor.hasSticks)
		XCTAssertFalse(descriptor.hasTriggers)
		XCTAssertNil(descriptor.minimapStyle)
		XCTAssertEqual(descriptor.displayName, "PCsensor 3-Key Keypad")
		XCTAssertNotNil(ControllerPreviewLayout.miniKeypad.pairingGuide)
	}

	@MainActor
	func testActiveKeypadWinsOnlyBelowThePedal() {
		let storage = ControllerStorage()
		let state = storage.lock.withLock { storage.controllerPresentationStateLocked }
		XCTAssertEqual(
			ControllerVisualDescriptor.active(from: state, ouraRingIsActive: false, beamdeskHandsAreActive: false, miniKeypadIsActive: true).family,
			.miniKeypad
		)
		XCTAssertEqual(
			ControllerVisualDescriptor.active(from: state, ouraRingIsActive: false, beamdeskHandsAreActive: false, footPedalIsActive: true, miniKeypadIsActive: true).family,
			.footPedal
		)
		XCTAssertEqual(
			ControllerVisualDescriptor.active(from: state, ouraRingIsActive: false, beamdeskHandsAreActive: false, miniKeypadIsActive: true, surfaceDialIsActive: true).family,
			.miniKeypad
		)
	}
}

final class MiniKeypadMinimapGeometryTests: XCTestCase {
	private typealias G = MiniKeypadGeometry

	func testBodyMatchesPublishedFootprintAspect() {
		// 75 × 37 mm footprint: the drawn top face is the width scaled by
		// 37/75 and foreshortened by the camera's sin(22°).
		XCTAssertEqual(G.topDepth / G.bodyWidth, 37.0 / 75.0 * 0.375, accuracy: 0.001)
	}

	func testKeysAreOrderedEvenlySpacedAndDoNotOverlap() {
		let boxes = ControllerButton.miniKeypadButtons.map(G.keyBox(for:))
		XCTAssertEqual(boxes.count, 3)
		for (left, right) in zip(boxes, boxes.dropFirst()) {
			XCTAssertLessThan(left.maxX, right.minX)
			XCTAssertEqual(right.midX - left.midX, G.keyPitch, accuracy: 0.001)
		}
		XCTAssertEqual(boxes[1].midX, G.bodyMinX + G.bodyWidth / 2, accuracy: 0.001)
	}

	func testEverythingFitsThePreviewIncludingPressTravel() {
		let preview = CGRect(origin: .zero, size: MiniKeypadMinimapView.previewSize)
		let body = CGRect(x: G.bodyMinX, y: G.bodyMinY, width: G.bodyWidth, height: G.topDepth + G.frontHeight)
		XCTAssertTrue(preview.contains(body))
		for button in ControllerButton.miniKeypadButtons {
			let key = G.keyBox(for: button)
			XCTAssertTrue(preview.contains(key), "\(button) key leaves the preview")
			XCTAssertTrue(preview.contains(key.offsetBy(dx: 0, dy: G.pressTravel)))
			XCTAssertTrue(body.contains(G.wellRect(for: button)), "\(button) well leaves the body")
			XCTAssertGreaterThan(key.minY, 0)
		}
	}

	func testFrontPanelSitsInsideTheFrontBand() {
		XCTAssertGreaterThan(G.panelMinX, G.bodyMinX + G.cornerX)
		XCTAssertLessThan(G.panelMinX + G.panelWidth, G.bodyMinX + G.bodyWidth - G.cornerX)
	}
}

@MainActor
final class ScreenshotPreviewLayoutTests: XCTestCase {
	func testLiveModeHonorsThePinnedPreview() {
		XCTAssertEqual(ContentView.effectivePreviewLayout(pinned: .miniKeypad, screenshotVariant: nil), .miniKeypad)
		XCTAssertEqual(ContentView.effectivePreviewLayout(pinned: nil, screenshotVariant: nil), .active)
	}

	func testScreenshotModeFollowsTheStagedDeviceOverAPinnedPreview() {
		XCTAssertEqual(ContentView.effectivePreviewLayout(pinned: .miniKeypad, screenshotVariant: "foot-pedal"), .active)
		XCTAssertEqual(ContentView.effectivePreviewLayout(pinned: nil, screenshotVariant: "mini-keypad"), .active)
	}
}
