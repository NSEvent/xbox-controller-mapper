import XCTest
@testable import ControllerKeys

/// Replay DS4 v2 extended Bluetooth reports without activating a window or
/// generating any GameController axis or button changes.
@MainActor
final class DualShockTouchpadReconnectTests: XCTestCase {
	private var service: ControllerService!

	override func setUp() async throws {
		try await super.setUp()
		service = ControllerService(enableHardwareMonitoring: false)
		service.storage.lock.withLock {
			service.storage.applyControllerTypeLocked(.dualShock)
			service.storage.isBluetoothConnection = true
			service.storage.touchpadInputMode = .quadrants
		}
	}

	override func tearDown() async throws {
		service.cleanup()
		service = nil
		try await super.tearDown()
	}

	private func send(_ position: (Int, Int)? = nil, click: Bool = false,
					secondary: Bool = false, count: UInt8 = 1, length: Int = 78, touchpadOnly: Bool = false) {
		var bytes = [UInt8](repeating: 0, count: 78)
		bytes[0] = 0x11
		bytes[9] = (click ? 0x02 : 0) | (touchpadOnly ? 0x01 : 0)
		bytes[35] = count
		bytes[37] = 0x81
		bytes[41] = secondary ? 0x02 : 0x82
		if let (x, y) = position {
			bytes[37] = 0x01
			bytes[38] = UInt8(x & 255)
			bytes[39] = UInt8((x >> 8) | ((y & 15) << 4))
			bytes[40] = UInt8(y >> 4)
		}
		bytes.withUnsafeMutableBufferPointer {
			service.handleHIDReport(reportID: 0x11, report: $0.baseAddress!, length: length, touchpadOnly: touchpadOnly)
		}
	}

	func testGenericRouteOwnsOrdinaryButtonsWhileTouchpadUsesExtendedReport() {
		var taps = [TouchpadRegion]()
		service.onInputEvent = { if case .touchpadRegionTap(let region) = $0 { taps.append(region) } }
		send((200, 120), touchpadOnly: true)
		send(touchpadOnly: true)
		XCTAssertEqual(taps, [.topLeft])
		// The PS bit was set on both reports. Its owner is the generic
		// input-value callback while waiting for GameController.
		XCTAssertFalse(service.storage.lastPSButtonState)
		send((1550, 900), click: true, touchpadOnly: true)
		XCTAssertEqual(service.storage.activeTouchpadClickButton, .touchpadRegionBottomRightClick)
		send(touchpadOnly: true)
		XCTAssertNil(service.storage.activeTouchpadClickButton)
		XCTAssertEqual(taps, [.topLeft])
	}

	func testBasicBluetoothStreamRequestsExtendedModeAndStopsOnIdleFullReport() {
		let recovery = DS4BluetoothInputRecovery()
		var requests = 0
		recovery.observe(reportID: 0x01, length: 10, firstByte: 0x01)
		recovery.observe(reportID: 0x11, length: 77, firstByte: 0x11)
		recovery.attempt(quadrantsEnabled: true) {
			requests += 1
			recovery.attempt(quadrantsEnabled: true) { XCTFail("Concurrent feature request") }
		}
		XCTAssertEqual(requests, 1)
		recovery.observe(reportID: 0x11, length: 78, firstByte: 0x11)
		recovery.attempt(quadrantsEnabled: true) { XCTFail("Stream already active") }
		send(count: 0)
		XCTAssertNil(service.storage.ds4TouchReportTime)
		send((100, 720), click: true)
		XCTAssertEqual(service.storage.activeTouchpadClickButton, .touchpadRegionBottomLeftClick)
		send()
	}

	func testSupportSummaryDistinguishesIdleAndSampleReportsAndResetsOnReconnect() {
		let recovery = DS4BluetoothInputRecovery()
		recovery.observe(reportID: 1, length: 10, firstByte: 1)
		recovery.attempt(quadrantsEnabled: true) {}
		recovery.observe(reportID: 0x11, length: 78, firstByte: 0x11)
		XCTAssertEqual(recovery.reportStatus["basicReportsReceived"] as? Bool, true)
		XCTAssertEqual(recovery.reportStatus["extendedReportsReceived"] as? Bool, true)
		XCTAssertEqual(recovery.reportStatus["touchSamplesReceived"] as? Bool, false)
		recovery.observe(reportID: 0x11, length: 78, firstByte: 0x11, sampleCount: 1)
		XCTAssertEqual(recovery.reportStatus["touchSamplesReceived"] as? Bool, true)
		XCTAssertEqual(recovery.reportStatus["extendedModeRequests"] as? Int, 1)
		XCTAssertTrue(JSONSerialization.isValidJSONObject(recovery.reportStatus))
		XCTAssertEqual(DS4BluetoothInputRecovery().reportStatus["extendedReportsReceived"] as? Bool, false)
	}

	func testExtendedModeRetriesBoundToRegistrationAndProfile() {
		let first = DS4BluetoothInputRecovery()
		first.attempt(quadrantsEnabled: false) { XCTFail("Whole pad must not request feature data") }
		first.cancel()
		first.attempt(quadrantsEnabled: true) { XCTFail("Disconnected") }

		let second = DS4BluetoothInputRecovery()
		var requests = 0
		for _ in 0..<5 {
			second.attempt(quadrantsEnabled: true) { requests += 1 }
		}
		XCTAssertEqual(requests, 2)
	}

	func testOnlyBluetoothDS4DevicesUseRecoveryAndSizeFromDescriptor() {
		for product in [0x05C4, 0x09CC] {
			XCTAssertTrue(DS4BluetoothInputRecovery.matches(vendorID: 0x054C, productID: product, transport: "Bluetooth"))
			XCTAssertFalse(DS4BluetoothInputRecovery.matches(vendorID: 0x054C, productID: product, transport: "USB"))
			XCTAssertFalse(DS4BluetoothInputRecovery.matches(vendorID: 0x2DC8, productID: product, transport: "Bluetooth"))
		}
		XCTAssertFalse(DS4BluetoothInputRecovery.matches(vendorID: 0x054C, productID: 0x0CE6, transport: "Bluetooth"))
		XCTAssertEqual(ControllerService.playStationReportCapacity(advertised: 547), 547)
		XCTAssertEqual(ControllerService.playStationReportCapacity(advertised: nil), 100)
		XCTAssertEqual(ControllerService.playStationReportCapacity(advertised: .max), 4096)
	}

	func testStationaryFirstTapAfterEveryReconnect() {
		var taps = [TouchpadRegion]()
		service.onInputEvent = { if case .touchpadRegionTap(let region) = $0 { taps.append(region) } }
		for point in [(240, 120), (1640, 90), (480, 720), (1460, 900)] {
			service.storage.lock.withLock { service.resetTouchpadStateLocked() }
			XCTAssertNil(service.storage.ds4TouchReportTime)
			send(point)
			send(count: 0) // No new touch samples is not a lift.
			XCTAssertTrue(service.threadSafeIsTouchpadTouching)
			send()
			send()
		}
		XCTAssertEqual(taps, [.topLeft, .topRight, .bottomLeft, .bottomRight])
	}

	func testClickUsesInitialRegionAndReleasesAfterModeSwitchWithoutTap() {
		var tapped = false
		service.onInputEvent = { if case .touchpadRegionTap = $0 { tapped = true } }
		send((1540, 850), click: true)
		XCTAssertEqual(service.storage.activeTouchpadClickButton, .touchpadRegionBottomRightClick)
		send((100, 100), click: true)
		XCTAssertEqual(service.storage.activeTouchpadClickButton, .touchpadRegionBottomRightClick)
		send(click: true)
		XCTAssertFalse(tapped)
		service.touchpadInputMode = .wholePad
		send(count: 0)
		XCTAssertNil(service.storage.activeTouchpadClickButton)
		XCTAssertFalse(service.storage.ds4TouchClickHeld)
	}

	func testMechanicalClickWithoutFreshPositionUsesStationaryContact() {
		send((60, 130))
		send(click: true, count: 0)
		XCTAssertEqual(service.storage.activeTouchpadClickButton, .touchpadRegionTopLeftClick)
		send(count: 0)
		XCTAssertNil(service.storage.activeTouchpadClickButton)
		send()
	}

	func testTwoFingerClickDoesNotFireAQuadrant() {
		send((250, 100), click: true, secondary: true)
		XCTAssertTrue(service.storage.touchpadTwoFingerClickArmed)
		XCTAssertNil(service.storage.activeTouchpadClickButton)
		send()
		XCTAssertFalse(service.storage.touchpadTwoFingerClickArmed)
	}

	func testOnlyFullBluetoothQuadrantReportsCanClaimTouchInput() {
		send((550, 80), length: 77)
		send((550, 80), count: 5)
		send((550, 80), count: 0)
		service.touchpadInputMode = .wholePad
		send((550, 80))
		service.touchpadInputMode = .quadrants
		service.storage.lock.withLock { service.storage.isBluetoothConnection = false }
		send((550, 80))
		XCTAssertNil(service.storage.ds4TouchReportTime)
		XCTAssertFalse(service.threadSafeIsTouchpadTouching)
	}

	func testFrameworkEchoIsSuppressedOnlyWhileRawInputIsFresh() throws {
		send((50, 50))
		send()
		let time = try XCTUnwrap(service.storage.ds4TouchReportTime)
		XCTAssertTrue(service.usesRawDS4Touchpad(now: time + 0.01))
		XCTAssertFalse(service.usesRawDS4Touchpad(now: time + 1))
		XCTAssertNil(service.storage.ds4TouchReportTime)
	}
}
