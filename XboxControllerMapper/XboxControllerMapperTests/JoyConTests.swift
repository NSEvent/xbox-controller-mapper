import AppKit
import SwiftUI
import XCTest
@testable import ControllerKeys

/// Joy-Con support: raw report decoding, vertical Pro-Controller-compatible
/// mapping, stick calibration, edge/battery tracking, detection and the visual
/// descriptor for a single Joy-Con and a pair.
final class JoyConTests: XCTestCase {

	// MARK: - Helpers

	private func parse(_ side: JoyConSide, reportID: UInt32, _ bytes: [UInt8]) -> JoyConHIDState? {
		bytes.withUnsafeBufferPointer {
			JoyConHIDParser(side: side).parse(reportID: reportID, report: $0.baseAddress!, length: $0.count)
		}
	}

	/// 0x30 report (byte 0 = report ID) with the given button bytes and a
	/// 12-bit stick packed at the side's offset.
	private func fullReport(battery: UInt8 = 0x80, right: UInt8 = 0, shared: UInt8 = 0, left: UInt8 = 0,
							stickOffset: Int = 6, stick: (Int, Int) = (2048, 2048)) -> [UInt8] {
		var bytes = [UInt8](repeating: 0, count: 49)
		bytes[0] = 0x30
		bytes[2] = battery
		bytes[3] = right
		bytes[4] = shared
		bytes[5] = left
		bytes[stickOffset] = UInt8(stick.0 & 0xFF)
		bytes[stickOffset + 1] = UInt8(((stick.0 >> 8) & 0x0F) | ((stick.1 & 0x0F) << 4))
		bytes[stickOffset + 2] = UInt8((stick.1 >> 4) & 0xFF)
		return bytes
	}

	// MARK: - Parser: full 0x30

	func testFullReport_leftButtonsAndOwnSharedBitsOnly() {
		// Left byte: Down|Left|SL|ZL. Shared: Minus|Capture plus right-only Home/Plus.
		let state = parse(.left, reportID: 0x30, fullReport(shared: 0x01 | 0x20 | 0x10 | 0x02, left: 0x01 | 0x08 | 0x20 | 0x80))
		XCTAssertEqual(state?.pressed, [.down, .left, .sl, .zl, .minus, .capture])
	}

	func testFullReport_rightButtonsAndOwnSharedBitsOnly() {
		// Right byte: A|Y|SR|R. Shared: Plus|Home|RStick plus left-only Minus.
		let state = parse(.right, reportID: 0x30, fullReport(right: 0x08 | 0x01 | 0x10 | 0x40, shared: 0x02 | 0x10 | 0x04 | 0x01, stickOffset: 9))
		XCTAssertEqual(state?.pressed, [.a, .y, .sr, .r, .plus, .home, .stick])
	}

	func testFullReport_ignoresOtherHalfButtonByte() {
		XCTAssertEqual(parse(.left, reportID: 0x30, fullReport(right: 0xFF))?.pressed, [])
	}

	func testFullReport_unpacksTwelveBitStickAtSideOffset() {
		let left = parse(.left, reportID: 0x30, fullReport(stickOffset: 6, stick: (0x123, 0xABC)))
		XCTAssertEqual(left?.rawStick?.x, 0x123)
		XCTAssertEqual(left?.rawStick?.y, 0xABC)
		let right = parse(.right, reportID: 0x30, fullReport(stickOffset: 9, stick: (0xFFF, 0x000)))
		XCTAssertEqual(right?.rawStick?.x, 0xFFF)
		XCTAssertEqual(right?.rawStick?.y, 0x000)
	}

	func testFullReport_battery() {
		XCTAssertEqual(parse(.left, reportID: 0x30, fullReport(battery: 0x8E))?.battery, JoyConBattery(level: 1, isCharging: false))
		XCTAssertEqual(parse(.left, reportID: 0x30, fullReport(battery: 0x6E))?.battery, JoyConBattery(level: 0.75, isCharging: false))
		XCTAssertEqual(parse(.right, reportID: 0x30, fullReport(battery: 0x5E))?.battery, JoyConBattery(level: 0.5, isCharging: true))
		XCTAssertEqual(parse(.right, reportID: 0x30, fullReport(battery: 0x20))?.battery, JoyConBattery(level: 0.25, isCharging: false))
	}

	func testShortOrUnknownReportsAreIgnored() {
		XCTAssertNil(parse(.left, reportID: 0x30, [0x30, 0, 0, 0, 0]))
		XCTAssertNil(parse(.left, reportID: 0x21, [UInt8](repeating: 0, count: 49)))
	}

	// MARK: - Parser: simple 0x3F

	func testSimpleReport_leftBitsAndHatInVerticalFrame() {
		// byte1: Left(0x01) | SR(0x20); byte2: L(0x40) | LStick(0x04).
		// Hat 0 = sideways up = toward the rail = vertical right on a (L).
		let state = parse(.left, reportID: 0x3F, [0x3F, 0x01 | 0x20, 0x40 | 0x04, 0x00, 0, 0, 0, 0, 0, 0, 0, 0])
		XCTAssertEqual(state?.pressed, [.left, .sr, .l, .stick])
		XCTAssertEqual(state?.hatStick?.x, 1)
		XCTAssertEqual(state?.hatStick?.y, 0)
		XCTAssertNil(state?.rawStick)
		XCTAssertNil(state?.battery)
	}

	func testSimpleReport_rightBitsAndHat() {
		// Hat 0 on a (R) points toward its rail = vertical left.
		let state = parse(.right, reportID: 0x3F, [0x3F, 0x02 | 0x10, 0x10 | 0x80 | 0x08, 0x00, 0, 0, 0, 0, 0, 0, 0, 0])
		XCTAssertEqual(state?.pressed, [.x, .sl, .home, .zr, .stick])
		XCTAssertEqual(state?.hatStick?.x, -1)
		XCTAssertEqual(state?.hatStick?.y, 0)
	}

	// MARK: - Mapping (vertical, Pro Controller identities)

	func testLeftJoyConUsesLeftHalfOfProController() {
		let map: [(JoyConPhysicalButton, ControllerButton)] = [
			(.up, .dpadUp), (.down, .dpadDown), (.left, .dpadLeft), (.right, .dpadRight),
			(.minus, .view), (.capture, .share), (.l, .leftBumper), (.zl, .leftTrigger),
			(.stick, .leftThumbstick), (.sl, .joyConLeftSL), (.sr, .joyConLeftSR),
		]
		for (physical, logical) in map {
			XCTAssertEqual(JoyConMapping.controllerButton(for: physical, side: .left), logical, "\(physical)")
		}
	}

	func testRightJoyConUsesRightHalfOfProController() {
		let map: [(JoyConPhysicalButton, ControllerButton)] = [
			(.a, .a), (.b, .b), (.x, .x), (.y, .y),
			(.plus, .menu), (.home, .xbox), (.r, .rightBumper), (.zr, .rightTrigger),
			(.stick, .rightThumbstick), (.sl, .joyConRightSL), (.sr, .joyConRightSR),
		]
		for (physical, logical) in map {
			XCTAssertEqual(JoyConMapping.controllerButton(for: physical, side: .right), logical, "\(physical)")
		}
	}

	func testHalvesNeverShareAnIdentity() {
		let left = Set(JoyConMapping.controllerButtons(for: .left))
		let right = Set(JoyConMapping.controllerButtons(for: .right))
		XCTAssertEqual(left.count, 11)
		XCTAssertEqual(right.count, 11)
		XCTAssertTrue(left.isDisjoint(with: right))
	}

	func testPairIsProControllerPlusFourRailButtons() {
		let pair = JoyConMapping.supportedButtons(for: .pair)
		let pro = Set(ControllerButton.nintendoButtons)
		XCTAssertEqual(pair.subtracting(pro), Set(ControllerButton.joyConRailButtons))
		XCTAssertTrue(pro.subtracting(pair).isEmpty, "every Pro Controller control must exist on a pair: \(pro.subtracting(pair))")
	}

	func testRailButtonsOnlyAppearOnJoyCons() {
		for button in ControllerButton.joyConRailButtons {
			XCTAssertTrue(button.isJoyConOnly)
			XCTAssertFalse(ControllerButton.nintendoButtons.contains(button))
			XCTAssertFalse(ControllerButton.xboxButtons.contains(button))
			XCTAssertFalse(ControllerButton.dualSenseButtons.contains(button))
		}
	}

	func testHatConversionRoundTrip() {
		// Vertical up on a (L) is sideways left; on a (R) sideways right.
		let l = JoyConMapping.verticalStick(fromSideways: (-1, 0), side: .left)
		XCTAssertEqual(l.x, 0); XCTAssertEqual(l.y, 1)
		let r = JoyConMapping.verticalStick(fromSideways: (1, 0), side: .right)
		XCTAssertEqual(r.x, 0); XCTAssertEqual(r.y, 1)
	}

	// MARK: - Calibration

	func testCalibrationCentersOnRestingSampleAndReachesFullScale() {
		var cal = JoyConStickCalibration()
		let rest = cal.normalize(x: 1950, y: 2110)
		XCTAssertEqual(rest.x, 0); XCTAssertEqual(rest.y, 0)
		let full = cal.normalize(x: 1950 + JoyConStickCalibration.defaultReach, y: 2110 - JoyConStickCalibration.defaultReach)
		XCTAssertEqual(full.x, 1); XCTAssertEqual(full.y, -1)
	}

	func testCalibrationWidensReachAndClamps() {
		var cal = JoyConStickCalibration()
		_ = cal.normalize(x: 2048, y: 2048)
		XCTAssertEqual(cal.normalize(x: 2048 + 1500, y: 2048).x, 1)
		XCTAssertEqual(cal.normalize(x: 2048 + 750, y: 2048).x, 0.5, accuracy: 0.001)
	}

	func testCalibrationIgnoresHeldStickAsCenter() {
		var cal = JoyConStickCalibration()
		XCTAssertEqual(cal.normalize(x: 3500, y: 2048).x, 1, "a deflected first sample must not become the center")
	}

	// MARK: - Tracker

	func testTrackerEmitsEdgesOnce() {
		let tracker = JoyConHIDInputTracker()
		var state = JoyConHIDState(pressed: [.a, .sr])
		let press = tracker.process(key: "r", side: .right, state: state)
		XCTAssertEqual(Set(press.buttonChanges.map(\.button)), [.a, .joyConRightSR])
		XCTAssertTrue(press.buttonChanges.allSatisfy(\.pressed))
		XCTAssertTrue(press.meaningful)
		XCTAssertEqual(press.side, .right)

		XCTAssertTrue(tracker.process(key: "r", side: .right, state: state).isEmpty)

		state.pressed = [.sr]
		let release = tracker.process(key: "r", side: .right, state: state)
		XCTAssertEqual(release.buttonChanges, [.init(button: .a, pressed: false)])
		XCTAssertFalse(release.meaningful, "a release alone must not steal the active slot")
	}

	func testTrackerKeepsDevicesIndependent() {
		let tracker = JoyConHIDInputTracker()
		_ = tracker.process(key: "l", side: .left, state: JoyConHIDState(pressed: [.sl]))
		let other = tracker.process(key: "r", side: .right, state: JoyConHIDState(pressed: [.sl]))
		XCTAssertEqual(other.buttonChanges, [.init(button: .joyConRightSL, pressed: true)])
		XCTAssertEqual(tracker.remove(key: "l"), [.joyConLeftSL])
		XCTAssertEqual(tracker.remove(key: "l"), [])
	}

	func testTrackerStickIsVerticalAndThrottled() {
		let tracker = JoyConHIDInputTracker()
		var state = JoyConHIDState()
		state.rawStick = (2048, 2048)
		_ = tracker.process(key: "l", side: .left, state: state)
		state.rawStick = (2048, 2048 + JoyConStickCalibration.defaultReach)  // pushed up
		let up = tracker.process(key: "l", side: .left, state: state)
		XCTAssertEqual(up.stick?.x ?? 1, 0, accuracy: 0.001)
		XCTAssertEqual(up.stick?.y ?? 0, 1, accuracy: 0.001)
		XCTAssertTrue(up.meaningful)
		state.rawStick = (2049, 2048 + JoyConStickCalibration.defaultReach)  // sub-epsilon wiggle
		XCTAssertNil(tracker.process(key: "l", side: .left, state: state).stick)
	}

	func testTrackerReportsBatteryOnlyOnChange() {
		let tracker = JoyConHIDInputTracker()
		var state = JoyConHIDState()
		state.battery = JoyConBattery(level: 1, isCharging: false)
		XCTAssertEqual(tracker.process(key: "l", side: .left, state: state).battery, state.battery)
		XCTAssertNil(tracker.process(key: "l", side: .left, state: state).battery)
		state.battery = JoyConBattery(level: 0.75, isCharging: false)
		let drop = tracker.process(key: "l", side: .left, state: state)
		XCTAssertEqual(drop.battery?.level, 0.75)
		XCTAssertFalse(drop.meaningful, "a battery change must not steal the active slot")
	}

	// MARK: - Detection

	/// macOS keeps a combined "Joy-Con (L/R)" controller alive after one half
	/// powers off; the attached HID halves decide what is shown.
	func testPairNarrowsToTheAttachedHalf() {
		let narrow = ControllerService.effectiveJoyConLayout
		XCTAssertEqual(narrow(.pair, [.left, .right]), .pair)
		XCTAssertEqual(narrow(.pair, [.left]), .left)
		XCTAssertEqual(narrow(.pair, [.right]), .right)
		XCTAssertEqual(narrow(.pair, []), .pair, "no HID reading yet: trust GameController")
		XCTAssertEqual(narrow(.left, [.left, .right]), .left)
		XCTAssertEqual(narrow(.right, []), .right)
	}

	func testJoyConLayoutDetection() {
		XCTAssertEqual(ControllerService.joyConLayout(vendorName: "Joy-Con (L)", productCategory: "Nintendo Switch Joy-Con (L)"), .left)
		XCTAssertEqual(ControllerService.joyConLayout(vendorName: nil, productCategory: "Nintendo Switch Joy-Con (R)"), .right)
		XCTAssertEqual(ControllerService.joyConLayout(vendorName: "Joy-Con (L/R)", productCategory: "Nintendo Switch Joy-Con (L/R)"), .pair)
		XCTAssertEqual(ControllerService.joyConLayout(vendorName: nil, productCategory: "Nintendo Switch Joy-Con (L/R)"), .pair)
		XCTAssertNil(ControllerService.joyConLayout(vendorName: "Pro Controller", productCategory: "Switch Pro Controller"))
		XCTAssertNil(ControllerService.joyConLayout(vendorName: "Xbox Wireless Controller", productCategory: "Xbox One"))
		XCTAssertNil(ControllerService.joyConSide(vendorName: nil, productCategory: "Nintendo Switch Joy-Con (L/R)"))
		XCTAssertEqual(ControllerService.joyConSide(vendorName: "Joy-Con (R)", productCategory: "Gamepad"), .right)
	}

	func testProductIDs() {
		XCTAssertEqual(JoyConSide(productID: 0x2006), .left)
		XCTAssertEqual(JoyConSide(productID: 0x2007), .right)
		XCTAssertNil(JoyConSide(productID: 0x2009))
		XCTAssertEqual(
			Set(JoyConHIDDriverDescriptor().matchingCriteria),
			[.vendorProduct(vendorID: 0x057E, productID: 0x2006), .vendorProduct(vendorID: 0x057E, productID: 0x2007)]
		)
	}

	// MARK: - Descriptor

	func testActiveJoyConsResolveToJoyConFamilies() {
		func family(_ side: ControllerJoyConSide) -> ControllerVisualFamily {
			ControllerVisualDescriptor.active(from: ControllerPresentationState(controllerType: .nintendo(side), eightBitDoModel: nil)).family
		}
		XCTAssertEqual(family(.left), .joyCon(.left))
		XCTAssertEqual(family(.right), .joyCon(.right))
		XCTAssertEqual(family(.pair), .joyCon(.pair))
		XCTAssertEqual(family(.unknown), .nintendo)
		XCTAssertEqual(ControllerVisualDescriptor.concrete(for: .joyConPair)?.family, .joyCon(.pair))
	}

	func testSingleJoyConDescriptorExposesOnlyItsHalf() {
		let left = ControllerVisualDescriptor(family: .joyCon(.left))
		XCTAssertTrue(left.isNintendo, "Joy-Cons use Nintendo labels")
		XCTAssertTrue(left.supportedButtons.isSuperset(of: [.dpadUp, .view, .share, .leftBumper, .leftTrigger, .leftThumbstick, .leftStickUp, .joyConLeftSL, .joyConLeftSR]))
		XCTAssertTrue(left.supportedButtons.isDisjoint(with: [.a, .menu, .xbox, .rightThumbstick, .rightStickUp, .joyConRightSL]))
		XCTAssertFalse(left.supportsCommandWheel, "the command wheel needs a right stick")
		XCTAssertEqual(left.rightSystemButtons, [])

		let right = ControllerVisualDescriptor(family: .joyCon(.right))
		XCTAssertTrue(right.supportsCommandWheel)
		XCTAssertTrue(right.supportedButtons.isDisjoint(with: [.dpadUp, .view, .share, .leftThumbstick, .joyConLeftSL]))
		XCTAssertEqual(right.shoulderButtons(side: .left), [])
	}

	func testRailButtonLabels() {
		XCTAssertEqual(ControllerButton.joyConLeftSL.shortLabel, "SL")
		XCTAssertEqual(ControllerButton.joyConRightSR.shortLabel, "SR")
		XCTAssertEqual(ControllerButton.joyConRightSL.displayName, "SL (Right Joy-Con)")
	}
}

@MainActor
final class JoyConMinimapRenderingTests: XCTestCase {
	private static var retainedServices: [ControllerService] = []

	/// Renders every layout with a few controls held (incl. both halves'
	/// SL/SR); set CONTROLLERKEYS_RENDER_SNAPSHOT_DIR to inspect the PNGs.
	func testMinimapsRenderAtTheirPreviewSize() throws {
		let service = ControllerService(enableHardwareMonitoring: false)
		Self.retainedServices.append(service)
		service.activeButtons = [.joyConLeftSL, .joyConRightSR, .a, .dpadLeft, .leftTrigger]
		for layout in [JoyConLayout.left, .right, .pair] {
			let size = JoyConMinimapView.previewSize(for: layout)
			let renderer = ImageRenderer(
				content: JoyConMinimapView(layout: layout, controllerService: service)
					.frame(width: size.width, height: size.height)
					.background(Color(white: 0.16))
			)
			renderer.scale = 2
			let image = try XCTUnwrap(renderer.nsImage, "\(layout)")
			XCTAssertEqual(image.size, NSSize(width: size.width, height: size.height))
			if let path = ProcessInfo.processInfo.environment["CONTROLLERKEYS_RENDER_SNAPSHOT_DIR"] {
				let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
				try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
					.write(to: URL(fileURLWithPath: path).appendingPathComponent("joycon-\(layout.rawValue).png"))
			}
		}
	}
}
