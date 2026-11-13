import XCTest
@testable import ControllerKeys

final class HIDPPProtocolTests: XCTestCase {
	func testRequestFramesALongReportWithOurSoftwareID() {
		let report = HIDPP.request(device: 0xFF, featureIndex: 9, function: 3, params: [0x00, 0xC3, 0x03])
		XCTAssertEqual(report.count, 20)
		XCTAssertEqual(Array(report.prefix(7)), [0x11, 0xFF, 0x09, 0x3B, 0x00, 0xC3, 0x03])
		XCTAssertTrue(report.dropFirst(7).allSatisfy { $0 == 0 })
	}

	func testParseSeparatesRepliesErrorsAndNotifications() {
		var reply = [UInt8](repeating: 0, count: 20)
		reply[0...4] = [0x11, 0xFF, 0x0D, 0x2B, 0x00]
		XCTAssertEqual(HIDPP.parse(report: reply, device: 0xFF),
					   .response(featureIndex: 0x0D, function: 2, payload: Array(reply[4...])))

		let error: [UInt8] = [0x11, 0xFF, 0xFF, 0x0D, 0x2B, 0x02] + [UInt8](repeating: 0, count: 14)
		XCTAssertEqual(HIDPP.parse(report: error, device: 0xFF), .error(featureIndex: 0x0D, function: 2, code: 0x02))

		var notification = [UInt8](repeating: 0, count: 20)
		notification[0...5] = [0x11, 0xFF, 0x09, 0x00, 0x00, 0xC3]
		XCTAssertEqual(HIDPP.parse(report: notification, device: 0xFF),
					   .notification(featureIndex: 0x09, function: 0, payload: Array(notification[4...])))
	}

	func testParseIgnoresOtherDevicesAppsAndMouseReports() {
		var foreign = [UInt8](repeating: 0, count: 20)
		foreign[0...3] = [0x11, 0xFF, 0x09, 0x01]
		XCTAssertNil(HIDPP.parse(report: foreign, device: 0xFF), "Options+ uses software ID 1")
		XCTAssertNil(HIDPP.parse(report: [0x11, 0x02, 0x09, 0x0B, 0, 0, 0], device: 0x01), "other receiver slot")
		XCTAssertNil(HIDPP.parse(report: [0x02, 0x00, 0x05, 0xFB, 0, 0, 0], device: 0xFF), "plain mouse report")
	}

	func testReceiverSlotErrorEndsLookupEarly() {
		let error: [UInt8] = [0x10, 0x03, 0x8F, 0x00, 0x0B, 0x09, 0x00]
		XCTAssertEqual(HIDPP.parse(report: error, device: 0x03), .error(featureIndex: 0x00, function: 0, code: 0x09))
	}

	func testDivertedButtonsPayloadListsHeldControls() {
		XCTAssertEqual(HIDPP.heldControls(fromDivertedButtonsPayload: [0x00, 0xC3, 0x00, 0x53] + [UInt8](repeating: 0, count: 12)),
					   [0xC3, 0x53])
		XCTAssertEqual(HIDPP.heldControls(fromDivertedButtonsPayload: [UInt8](repeating: 0, count: 16)), [])
	}

	func testSetControlReportingOnlyTouchesTheDivertBit() {
		XCTAssertEqual(HIDPP.setControlReportingParams(0x00C3, divert: true), [0x00, 0xC3, 0x03, 0x00, 0x00])
		XCTAssertEqual(HIDPP.setControlReportingParams(0x0053, divert: false), [0x00, 0x53, 0x02, 0x00, 0x00])
	}

	func testWheelDeltasAreSigned() {
		XCTAssertEqual(HIDPP.verticalWheelDelta(fromPayload: [0x00, 0x00, 0x02]), 2)
		XCTAssertEqual(HIDPP.verticalWheelDelta(fromPayload: [0x00, 0xFF, 0xFF]), -1)
		XCTAssertEqual(HIDPP.thumbWheelDelta(fromPayload: [0xFF, 0xF1]), -15)
	}

	func testDPIListFromCapturedMXMaster3S() {
		// Captured 2026-11-09 from an MX Master 3S over Bluetooth.
		let payload: [UInt8] = [0x00, 0x00, 0xC8, 0xE0, 0x32, 0x1F, 0x40, 0x00, 0x00]
		XCTAssertEqual(HIDPP.dpiRange(fromListPayload: payload), 200...8000)
		XCTAssertEqual(HIDPP.dpiStep(fromListPayload: payload), 50)
	}

	func testThumbWheelStatusRoundTrips() {
		let status = HIDPP.ThumbWheelReporting(statusPayload: [0x01, 0x01, 0x00])
		XCTAssertEqual(status, HIDPP.ThumbWheelReporting(diverted: true, inverted: true))
		XCTAssertEqual(status.params, [0x01, 0x01])
	}
}

final class MXMasterIdentityTests: XCTestCase {
	func testMatchesBluetoothMiceAndReceivers() {
		XCTAssertEqual(MXMasterIdentity.connection(vendorID: 0x046D, productID: 0xB034), .bluetooth)
		XCTAssertEqual(MXMasterIdentity.connection(vendorID: 0x046D, productID: 0xB023), .bluetooth)
		XCTAssertEqual(MXMasterIdentity.connection(vendorID: 0x046D, productID: 0xC52B), .receiver)
		XCTAssertNil(MXMasterIdentity.connection(vendorID: 0x046D, productID: 0xB035))
		XCTAssertNil(MXMasterIdentity.connection(vendorID: 0x05AC, productID: 0xB034))
		XCTAssertTrue(MXMasterIdentity.isMXMaster3(name: "MX Master 3S For Mac"))
		XCTAssertFalse(MXMasterIdentity.isMXMaster3(name: "MX Anywhere 3"))
	}
}

final class MXMasterDevicePlanTests: XCTestCase {
	private func mapping() -> KeyMapping { KeyMapping(keyCode: 0) }

	func testEmptyProfileDivertsEveryButtonButNoWheelOrClick() {
		let plan = MXMasterDevicePlan(profile: Profile(name: "Empty"), settings: .default)
		XCTAssertEqual(plan.divertedControls, Set(HIDPP.ControlID.allCases), "presses must reach the preview")
		XCTAssertFalse(plan.divertVerticalWheel)
		XCTAssertFalse(plan.divertThumbWheel)
		XCTAssertFalse(plan.interceptsClicks)
		XCTAssertTrue(plan.usesNativeBehavior(.mxMasterMiddle, hasBinding: { _ in false }))
	}

	func testDivertsOnlyReferencedWheelsAndClicks() {
		var profile = Profile(name: "MX")
		profile.buttonMappings[.mxMasterBack] = mapping()
		profile.buttonMappings[.mxMasterWheelDown] = mapping()
		profile.buttonMappings[.a] = mapping()
		profile.buttonMappings[.mxMasterThumbWheelLeft] = KeyMapping()
		profile.buttonMappings[.mxMasterRightClick] = mapping()
		let plan = MXMasterDevicePlan(profile: profile, settings: .default)
		XCTAssertTrue(plan.divertVerticalWheel)
		XCTAssertFalse(plan.divertThumbWheel, "an empty mapping keeps the native thumb wheel")
		XCTAssertTrue(plan.interceptsClicks)
	}

	func testStructuralButtonsNeverFallBackToNative() {
		var profile = Profile(name: "MX")
		var layer = Layer(name: "Gesture layer")
		layer.activatorButton = .mxMasterGesture
		layer.buttonMappings[.mxMasterThumbWheelRight] = mapping()
		profile.layers = [layer]
		profile.chordMappings = [ChordMapping(buttons: [.mxMasterMiddle, .a], keyCode: 0)]
		profile.sequenceMappings = [SequenceMapping(steps: [.mxMasterModeShift, .b], keyCode: 0)]
		let plan = MXMasterDevicePlan(profile: profile, settings: .default)
		XCTAssertEqual(plan.structuralButtons, [.mxMasterGesture, .mxMasterMiddle, .mxMasterModeShift])
		XCTAssertTrue(plan.divertThumbWheel)
		XCTAssertFalse(plan.usesNativeBehavior(.mxMasterMiddle, hasBinding: { _ in false }))
		XCTAssertTrue(plan.usesNativeBehavior(.mxMasterBack, hasBinding: { _ in false }))
		XCTAssertFalse(plan.usesNativeBehavior(.mxMasterBack, hasBinding: { $0 == .mxMasterBack }))
	}

	func testNativeFallbackActions() {
		XCTAssertEqual(MXMasterNativeInput.mouseButton(for: .mxMasterMiddle), .center)
		XCTAssertEqual(MXMasterNativeInput.mouseButton(for: .mxMasterBack)?.rawValue, 3)
		XCTAssertEqual(MXMasterNativeInput.mouseButton(for: .mxMasterForward)?.rawValue, 4)
		XCTAssertNil(MXMasterNativeInput.mouseButton(for: .mxMasterGesture))
		XCTAssertEqual(HIDPP.toggledRatchetMode(HIDPP.smartShiftRatchet), HIDPP.smartShiftFreeSpin)
		XCTAssertEqual(HIDPP.toggledRatchetMode(HIDPP.smartShiftFreeSpin), HIDPP.smartShiftRatchet)
	}

	func testClickSenderIdentity() {
		XCTAssertTrue(MXMasterIdentity.isMXMasterService(vendorID: 0x046D, productID: 0xB034, product: "MX Master 3S"))
		XCTAssertTrue(MXMasterIdentity.isMXMasterService(vendorID: 0x046D, productID: 0xC548, product: "USB Receiver"))
		XCTAssertFalse(MXMasterIdentity.isMXMasterService(vendorID: 0x046D, productID: 0xB025, product: "MX Anywhere 3"))
		XCTAssertFalse(MXMasterIdentity.isMXMasterService(vendorID: 0x05AC, productID: 0x0342, product: "Apple Internal Keyboard / Trackpad"))
		XCTAssertFalse(MXMasterIdentity.isMXMasterService(vendorID: nil, productID: nil, product: nil))
	}

	func testDPIClampsAndSnapsToDeviceStep() {
		XCTAssertEqual(MXMasterSettings.clampedDPI(1234), 1250)
		XCTAssertEqual(MXMasterSettings.clampedDPI(50), 200)
		XCTAssertEqual(MXMasterSettings.clampedDPI(9000, range: 200...4000), 4000)
	}

	func testUnsetSettingsLeaveTheMouseAlone() {
		let defaults = UserDefaults(suiteName: "MXMasterDevicePlanTests")!
		defaults.removePersistentDomain(forName: "MXMasterDevicePlanTests")
		XCTAssertEqual(MXMasterSettings.load(from: defaults), .default)
		defaults.set(false, forKey: Config.mxMasterInvertVerticalWheelKey)
		defaults.set(0, forKey: Config.mxMasterSmartShiftKey)
		let settings = MXMasterSettings.load(from: defaults)
		XCTAssertEqual(settings.invertVerticalWheel, false, "an explicit Standard is distinct from unset")
		XCTAssertEqual(settings.smartShiftParam, MXMasterSettings.smartShiftAlwaysRatchet)
		defaults.removePersistentDomain(forName: "MXMasterDevicePlanTests")
	}
}

final class MXMasterWheelRouterTests: XCTestCase {
	func testMappedDirectionTapsOncePerNotch() {
		var router = MXMasterWheelRouter()
		XCTAssertEqual(router.route(verticalNotches: 2, hasBinding: { _ in true }),
					   [.tap(.mxMasterWheelUp), .tap(.mxMasterWheelUp)])
		XCTAssertEqual(router.route(verticalNotches: -1, hasBinding: { _ in true }), [.tap(.mxMasterWheelDown)])
	}

	func testUnmappedDirectionStillScrolls() {
		var router = MXMasterWheelRouter()
		let onlyDown: (ControllerButton) -> Bool = { $0 == .mxMasterWheelDown }
		XCTAssertEqual(router.route(verticalNotches: 3, hasBinding: onlyDown), [.scroll(lines: 3)])
		XCTAssertEqual(router.route(verticalNotches: -1, hasBinding: onlyDown), [.tap(.mxMasterWheelDown)])
	}

	func testThumbWheelAccumulatesIntoSteps() {
		var router = MXMasterWheelRouter()
		let step = MXMasterWheelRouter.thumbWheelUnitsPerStep
		XCTAssertEqual(router.route(thumbUnits: step - 1, hasBinding: { _ in true }), [])
		XCTAssertEqual(router.route(thumbUnits: 1, hasBinding: { _ in true }), [.tap(.mxMasterThumbWheelRight)])
		XCTAssertEqual(router.route(thumbUnits: -(step - 1), hasBinding: { _ in true }), [])
		XCTAssertEqual(router.route(thumbUnits: -1, hasBinding: { _ in true }), [.tap(.mxMasterThumbWheelLeft)])
	}

	func testThumbWheelReversalDropsTravelTowardTheOldDirection() {
		var router = MXMasterWheelRouter()
		let step = MXMasterWheelRouter.thumbWheelUnitsPerStep
		_ = router.route(thumbUnits: step - 1, hasBinding: { _ in true })
		XCTAssertEqual(router.route(thumbUnits: -1, hasBinding: { _ in true }), [], "one unit back must not fire")
		XCTAssertEqual(router.route(thumbUnits: -(step - 1), hasBinding: { _ in false }), [.scroll(lines: -1)])
	}
}

final class MXMasterControlTrackerTests: XCTestCase {
	private typealias Event = MXMasterControlTracker.Event

	func testHeldListBecomesPressAndReleaseEdges() {
		var tracker = MXMasterControlTracker()
		XCTAssertEqual(tracker.process(heldControls: [0xC3]), [Event(button: .mxMasterGesture, pressed: true)])
		XCTAssertEqual(tracker.process(heldControls: [0xC3, 0x53]), [Event(button: .mxMasterBack, pressed: true)])
		XCTAssertEqual(tracker.process(heldControls: [0x53]), [Event(button: .mxMasterGesture, pressed: false)])
		XCTAssertEqual(tracker.process(heldControls: [0x53]), [])
		XCTAssertEqual(tracker.reset(), [Event(button: .mxMasterBack, pressed: false)])
	}

	func testUnknownControlIDsAreIgnored() {
		var tracker = MXMasterControlTracker()
		XCTAssertEqual(tracker.process(heldControls: [0x00D7]), [])
	}
}

final class MXMasterButtonModelTests: XCTestCase {
	func testMXMasterButtonsStayOffGamepadLayouts() {
		for button in ControllerButton.mxMasterButtons {
			XCTAssertTrue(button.isMXMasterOnly)
			XCTAssertFalse(ControllerButton.xboxButtons.contains(button))
			XCTAssertFalse(ControllerButton.dualSenseButtons.contains(button))
		}
		XCTAssertEqual(ControllerVisualDescriptor(family: .mxMaster).supportedButtons, Set(ControllerButton.mxMasterButtons))
	}

	func testEveryDivertableControlHasAButtonAndMinimapFrame() {
		for control in HIDPP.ControlID.allCases {
			XCTAssertTrue(ControllerButton.mxMasterButton(for: control).isMXMasterOnly)
		}
		for button in ControllerButton.mxMasterButtons {
			XCTAssertNotEqual(MXMasterMinimapView.frame(for: button), .zero, "\(button) needs a hit area")
		}
	}
}
