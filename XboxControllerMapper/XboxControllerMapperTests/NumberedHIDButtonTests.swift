import XCTest
@testable import ControllerKeys

final class NumberedHIDButtonTests: XCTestCase {
	func testNumberedButtonsRoundTripThroughHIDUsage() {
		XCTAssertEqual(ControllerButton.numberedHIDButtons.count, 32)
		for number in 1...32 {
			let button = ControllerButton.hidButton(number: number)
			XCTAssertEqual(button?.hidButtonNumber, number)
			XCTAssertEqual(button?.displayName, "Button \(number)")
		}
		XCTAssertNil(ControllerButton.hidButton(number: 0))
		XCTAssertNil(ControllerButton.hidButton(number: 33))
		XCTAssertNil(ControllerButton.a.hidButtonNumber)
	}

	func testGamepadFamiliesNeverListNumberedButtons() {
		for list in [ControllerButton.xboxButtons, ControllerButton.dualSenseButtons,
		             ControllerButton.dualShockButtons, ControllerButton.nintendoButtons] {
			XCTAssertFalse(list.contains(where: \.isNumberedHIDButton))
		}
		XCTAssertFalse(ControllerVisualDescriptor(family: .xbox).supportedButtons.contains(where: \.isNumberedHIDButton))
	}

	@MainActor
	func testCyborgBeatsVirtualHIDInEitherArrivalOrder() {
		// Cyborg already plugged in: skip the single shared fallback timer, so
		// a subsequent virtual device cannot displace the keypad during startup.
		XCTAssertEqual(ControllerService.genericHIDConnectionPlan(
			vendorID: 0x16D0, productID: 0x113C, activeName: nil), .openCyborg)
		XCTAssertEqual(ControllerService.genericHIDConnectionPlan(
			vendorID: 0, productID: 0, activeName: "Azeron Cyborg"), .ignore)

		// VirtualHID is usable alone. Hot-plugging the keypad must still work.
		XCTAssertEqual(ControllerService.genericHIDConnectionPlan(
			vendorID: 0, productID: 0, activeName: nil), .waitForGameController)
		XCTAssertEqual(ControllerService.genericHIDConnectionPlan(
			vendorID: 0x16D0, productID: 0x113C, activeName: "VirtualHID"), .openCyborg)
		XCTAssertEqual(ControllerService.genericHIDConnectionPlan(
			vendorID: 0x16D0, productID: 0x12F7, activeName: " virtualHID "), .openCyborg)
	}

	@MainActor
	func testVirtualHIDPressIsVisibleBeforeCyborgTakesOwnership() {
		let service = ControllerService(enableHardwareMonitoring: false)
		service.controllerName = "VirtualHID"
		// Simulate a backed-up input queue. A press must be visible immediately
		// to the switch's release sweep, even if the queue has not run yet.
		service.controllerQueue.suspend()
		defer { service.controllerQueue.resume() }
		service.routeActiveControllerButton(.a, pressed: true)
		XCTAssertTrue(service.storage.lock.withLock { service.storage.activeButtons.contains(.a) })
		service.routeActiveControllerButton(.a, pressed: false)
		XCTAssertFalse(service.storage.lock.withLock { service.storage.activeButtons.contains(.a) })
	}

	@MainActor
	func testCyborgPriorityDoesNotPreemptOtherDevicesOrApplyToSharedVendor() {
		for name in ["DualShock 4", "Azeron Cyborg", "VirtualHID Pro"] {
			XCTAssertEqual(ControllerService.genericHIDConnectionPlan(
				vendorID: 0x16D0, productID: 0x113C, activeName: name), .ignore)
		}
		XCTAssertEqual(ControllerService.genericHIDConnectionPlan(
			vendorID: 0x16D0, productID: 0x1192, activeName: "VirtualHID"), .ignore)
		XCTAssertEqual(ControllerService.genericHIDConnectionPlan(
			vendorID: 0x16D0, productID: 0x1192, activeName: nil), .waitForGameController)
	}

	func testAzeronCyborgAlwaysMapsAsNumberedButtons() {
		let layout = HIDElementLayout(buttonUsages: Array(1...32), axisUsages: [0x30, 0x31, 0x32, 0x35], hasHat: true)
		let device = NumberedHIDDevice.resolve(vendorID: 0x16D0, productID: 0x113C, layout: layout, hasSDLMapping: false)
		XCTAssertEqual(device, NumberedHIDDevice(kind: .azeronCyborg, buttonNumbers: Array(1...32)))
		XCTAssertEqual(
			NumberedHIDDevice.resolve(vendorID: 0x16D0, productID: 0x12F7, layout: layout, hasSDLMapping: false)?.kind,
			.azeronCyborg
		)
		// Shared pid.codes vendor block: other products stay on the generic rules.
		XCTAssertEqual(
			NumberedHIDDevice.resolve(vendorID: 0x16D0, productID: 0x1192, layout: layout, hasSDLMapping: false)?.kind,
			.gamepadExtras
		)
	}

	func testUnknownGamepadsKeepNamedButtonsAndNumberOnlyTheRest() {
		let clone = HIDElementLayout(buttonUsages: Array(1...16), axisUsages: [0x30, 0x31, 0x32, 0x35], hasHat: true)
		let gamepad = HIDElementLayout(buttonUsages: Array(1...12), axisUsages: [0x30, 0x31, 0x32, 0x35], hasHat: true)
		let huge = HIDElementLayout(buttonUsages: Array(1...64), axisUsages: [0x30, 0x31], hasHat: false)

		XCTAssertEqual(NumberedHIDDevice.resolve(vendorID: 1, productID: 2, layout: clone, hasSDLMapping: false),
			NumberedHIDDevice(kind: .gamepadExtras, buttonNumbers: [13, 14, 15, 16]))
		XCTAssertNil(NumberedHIDDevice.resolve(vendorID: 1, productID: 2, layout: clone, hasSDLMapping: true))
		XCTAssertNil(NumberedHIDDevice.resolve(vendorID: 1, productID: 2, layout: gamepad, hasSDLMapping: false))
		XCTAssertNil(NumberedHIDDevice.resolve(vendorID: 1, productID: 2, layout: nil, hasSDLMapping: false))
		XCTAssertEqual(NumberedHIDDevice.resolve(vendorID: 1, productID: 2, layout: huge, hasSDLMapping: false)?.buttonNumbers,
			Array(13...32))
		XCTAssertEqual(GenericHIDController.inferredButtonNameCount, 12)
	}

	func testButtonBoxesMapAsNumberedJoysticksByTheirOwnUsages() {
		let box = HIDElementLayout(buttonUsages: [1, 2, 3, 17, 18, 40], axisUsages: [], hasHat: false)
		XCTAssertTrue(NumberedHIDDevice.isButtonBox(box))
		XCTAssertEqual(
			NumberedHIDDevice.resolve(vendorID: 1, productID: 2, layout: box, hasSDLMapping: false),
			NumberedHIDDevice(kind: .joystick, buttonNumbers: [1, 2, 3, 17, 18], hasStick: false, hasHat: false)
		)
		XCTAssertFalse(NumberedHIDDevice.isButtonBox(HIDElementLayout(buttonUsages: [40], axisUsages: [], hasHat: false)))
		XCTAssertFalse(NumberedHIDDevice.isButtonBox(HIDElementLayout(buttonUsages: [1], axisUsages: [], hasHat: true)))
	}

	func testNumberedMappingLeavesButtonsUnnamedAndOnlyDrivesLeftStick() {
		let layout = HIDElementLayout(buttonUsages: Array(1...32), axisUsages: [0x30, 0x31, 0x32, 0x35], hasHat: true)
		let mapping = GenericHIDController.numberedMapping(layout: layout, name: "Azeron Cyborg", guid: "x")

		XCTAssertEqual(Set(mapping.buttonMap.keys), ["dpup", "dpdown", "dpleft", "dpright"])
		XCTAssertFalse(mapping.buttonMap.values.contains { if case .button = $0 { return true } else { return false } })
		XCTAssertEqual(Set(mapping.axisMap.keys), ["leftx", "lefty"])
		XCTAssertEqual(mapping.axisMap["leftx"], .axis(0, inverted: false, polarity: .full))
		XCTAssertEqual(mapping.axisMap["lefty"], .axis(1, inverted: false, polarity: .full))
	}

	func testActiveDescriptorUsesNumberedFamilyAndButtonCount() {
		var state = ControllerPresentationState(controllerType: .xbox, eightBitDoModel: nil)
		state.numberedHIDDevice = NumberedHIDDevice(kind: .joystick, buttonNumbers: Array(1...20))
		let joystick = ControllerVisualDescriptor.active(from: state)
		XCTAssertEqual(joystick.family, .hidJoystick)
		XCTAssertEqual(joystick.numberedButtons.count, 20)
		XCTAssertTrue(joystick.supportedButtons.contains(.hidButton20))
		XCTAssertFalse(joystick.supportedButtons.contains(.hidButton21))
		XCTAssertTrue(joystick.supportedButtons.contains(.leftStickUp))
		XCTAssertTrue(joystick.supportedButtons.contains(.dpadLeft))
		XCTAssertFalse(joystick.supportedButtons.contains(.a))
		XCTAssertFalse(joystick.supportedButtons.contains(.rightStickUp))
		XCTAssertFalse(joystick.hasTriggers)
		XCTAssertFalse(joystick.supportsCommandWheel)
		XCTAssertEqual(joystick.shoulderButtons(side: .left), [])

		state.numberedHIDDevice = NumberedHIDDevice(kind: .joystick, buttonNumbers: [1, 2, 17], hasStick: false, hasHat: false)
		let box = ControllerVisualDescriptor.active(from: state)
		XCTAssertEqual(box.numberedButtons, [.hidButton1, .hidButton2, .hidButton17])
		XCTAssertEqual(box.supportedButtons, [.hidButton1, .hidButton2, .hidButton17])

		state.numberedHIDDevice = NumberedHIDDevice(kind: .azeronCyborg, buttonNumbers: Array(1...32))
		XCTAssertEqual(ControllerVisualDescriptor.active(from: state).family, .azeronCyborg)
		XCTAssertEqual(
			ControllerVisualDescriptor.resolved(previewLayout: .azeronCyborg, presentationState: state).numberedButtons.count,
			32
		)
	}

	func testGamepadExtrasAddNumberedButtonsToTheGamepadLayout() {
		var state = ControllerPresentationState(controllerType: .xbox, eightBitDoModel: nil)
		state.numberedHIDDevice = NumberedHIDDevice(kind: .gamepadExtras, buttonNumbers: [13, 14])
		let pad = ControllerVisualDescriptor.active(from: state)
		XCTAssertEqual(pad.family, .xbox)
		XCTAssertEqual(pad.extraNumberedButtons, [.hidButton13, .hidButton14])
		XCTAssertTrue(pad.numberedButtons.isEmpty)
		XCTAssertTrue(pad.supportedButtons.isSuperset(of: [.a, .rightStickUp, .leftTrigger, .hidButton13, .hidButton14]))
		XCTAssertTrue(pad.supportsCommandWheel)

		let otherPreview = ControllerVisualDescriptor.resolved(previewLayout: .dualSense, presentationState: state)
		XCTAssertTrue(otherPreview.extraNumberedButtons.isEmpty)
		XCTAssertFalse(otherPreview.supportedButtons.contains(.hidButton13))
	}

	@MainActor
	func testNumberedButtonsSplitIntoShortColumnsOnBothSides() {
		let all = ControllerVisualView.numberedColumnSides(ControllerButton.numberedHIDButtons)
		XCTAssertEqual(all.left.map(\.count), [8, 8])
		XCTAssertEqual(all.right.map(\.count), [8, 8])
		XCTAssertEqual(all.left.first?.first, .hidButton1)
		XCTAssertEqual(all.right.last?.last, .hidButton32)

		let twenty = ControllerVisualView.numberedColumnSides(Array(ControllerButton.numberedHIDButtons.prefix(20)))
		XCTAssertEqual(twenty.left.map(\.count), [8, 8])
		XCTAssertEqual(twenty.right.map(\.count), [4])

		let none = ControllerVisualView.numberedColumnSides([])
		XCTAssertTrue(none.left.isEmpty && none.right.isEmpty)
	}

	func testNumberedPressesFollowTheActiveNumberedPreview() {
		let cyborg = ControllerVisualDescriptor(family: .azeronCyborg)
		XCTAssertEqual(
			ControllerPreviewAutoFollow.layout(button: .hidButton12, source: nil, activeDescriptor: cyborg),
			.azeronCyborg
		)
	}
}

@MainActor
final class AzeronCyborgCalibrationTests: XCTestCase {
	private var defaults: UserDefaults!
	private let suite = "AzeronCyborgCalibrationTests"

	override func setUp() {
		super.setUp()
		defaults = UserDefaults(suiteName: suite)
		defaults.removePersistentDomain(forName: suite)
	}

	override func tearDown() {
		defaults.removePersistentDomain(forName: suite)
		super.tearDown()
	}

	func testLayoutHasUniqueKeysWithAzeronTowerCounts() {
		let keys = AzeronCyborgLayout.keys
		XCTAssertEqual(Set(keys.map(\.id)).count, keys.count)
		XCTAssertEqual(AzeronCyborgLayout.keys(for: .index).count, 6)
		XCTAssertEqual(AzeronCyborgLayout.keys(for: .middle).count, 5)
		XCTAssertEqual(AzeronCyborgLayout.keys(for: .ring).count, 5)
		XCTAssertEqual(AzeronCyborgLayout.keys(for: .pinky).count, 6)
		let canvas = CGRect(origin: .zero, size: AzeronCyborgLayout.canvasSize)
		for key in keys {
			XCTAssertTrue(canvas.contains(key.center), key.id)
			XCTAssertTrue(canvas.contains(AzeronCyborgLayout.center(of: key, leftHanded: true)), key.id)
		}
	}

	func testAssigningAButtonMovesItOffItsPreviousKey() {
		let calibration = AzeronCyborgCalibration(defaults: defaults)
		let top = AzeronCyborgLayout.key(id: "index.top")!
		let pull = AzeronCyborgLayout.key(id: "index.pull")!

		calibration.assign(.hidButton12, to: top)
		XCTAssertEqual(calibration.button(for: top), .hidButton12)
		XCTAssertEqual(calibration.key(for: .hidButton12), top)

		calibration.assign(.hidButton12, to: pull)
		XCTAssertNil(calibration.button(for: top))
		XCTAssertEqual(calibration.button(for: pull), .hidButton12)

		calibration.assign(.a, to: top)
		XCTAssertNil(calibration.button(for: top), "only numbered buttons can be placed")
	}

	func testUnplacedButtonsAndPersistence() {
		let calibration = AzeronCyborgCalibration(defaults: defaults)
		calibration.assign(.hidButton1, to: AzeronCyborgLayout.key(id: "thumb.upper")!)
		calibration.assign(.hidButton3, to: AzeronCyborgLayout.key(id: "pinky.outer")!)
		calibration.isLeftHanded = true

		let reported = Array(ControllerButton.numberedHIDButtons.prefix(4))
		XCTAssertEqual(calibration.unplacedButtons(from: reported), [.hidButton2, .hidButton4])

		let reloaded = AzeronCyborgCalibration(defaults: defaults)
		XCTAssertEqual(reloaded.assignments, ["thumb.upper": 1, "pinky.outer": 3])
		XCTAssertTrue(reloaded.isLeftHanded)

		reloaded.clear(AzeronCyborgLayout.key(id: "thumb.upper")!)
		XCTAssertEqual(AzeronCyborgCalibration(defaults: defaults).assignments, ["pinky.outer": 3])
	}

	func testDraftOnlySavesWhenAdopted() {
		let calibration = AzeronCyborgCalibration(defaults: defaults)
		calibration.assign(.hidButton1, to: AzeronCyborgLayout.key(id: "thumb.upper")!)

		let draft = calibration.draft()
		XCTAssertEqual(draft.assignments, ["thumb.upper": 1])
		draft.replaceAll(with: [:])
		draft.assign(.hidButton2, to: AzeronCyborgLayout.key(id: "index.top")!)
		draft.isLeftHanded = true
		XCTAssertEqual(calibration.assignments, ["thumb.upper": 1])
		XCTAssertEqual(AzeronCyborgCalibration(defaults: defaults).assignments, ["thumb.upper": 1])
		XCTAssertFalse(AzeronCyborgCalibration(defaults: defaults).isLeftHanded)

		calibration.adopt(draft)
		let reloaded = AzeronCyborgCalibration(defaults: defaults)
		XCTAssertEqual(reloaded.assignments, ["index.top": 2])
		XCTAssertTrue(reloaded.isLeftHanded)
	}
}
