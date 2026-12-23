import GameController
import XCTest
@testable import ControllerKeys

/// Permission polling is shared by the onboarding sheet and the "permission
/// revoked" banner (45b93884).
@MainActor
final class PermissionPollingTests: XCTestCase {
	func testPollingLastsUntilTheLastViewStops() {
		let manager = PermissionsManager.shared
		XCTAssertFalse(manager.isPolling, "precondition: nothing else is polling")
		manager.startPolling()
		manager.startPolling()
		manager.stopPolling()
		XCTAssertTrue(manager.isPolling, "the first view to close must not stop the other one")
		manager.stopPolling()
		XCTAssertFalse(manager.isPolling)

		// An extra stop must not cancel out the next start.
		manager.stopPolling()
		manager.startPolling()
		XCTAssertTrue(manager.isPolling)
		manager.stopPolling()
		XCTAssertFalse(manager.isPolling)
	}
}

/// The battery color used to be computed before LED settings existed, so the
/// light bar kept its profile color after a restart (506c3630).
final class BatteryLightBarOnConnectTests: MappingEngineTestCase {
	func testBatteryColorAppliesOnConnectForBothPlayStationPads() async throws {
		for type in [ControllerTypeState.dualSense, .dualShock] {
			var profile = Profile(name: "Battery")
			profile.dualSenseLEDSettings.lightBarColor = CodableColor(red: 0, green: 0, blue: 1)
			profile.dualSenseLEDSettings.batteryLightBar = true
			await MainActor.run {
				controllerService.isConnected = false
				controllerService.storage.lock.withLock {
					controllerService.storage.applyControllerTypeLocked(type)
					controllerService.storage.isBluetoothConnection = false
				}
				controllerService.batteryLevel = 1
				controllerService.batteryState = .discharging
				profileManager.installTestProfile(profile)
				// A restart: nothing has been sent to the pad yet.
				controllerService.storage.lock.withLock { controllerService.storage.currentLEDSettings = nil }
				controllerService.isConnected = true
			}
			let service = controllerService!
			let applied = await waitForCondition { service.threadSafeLEDSettings != nil }
			XCTAssertTrue(applied, "\(type)")
			let color = try XCTUnwrap(service.threadSafeLEDSettings?.lightBarColor)
			XCTAssertEqual(color.green, 1, accuracy: 0.02, "full battery is green on \(type)")
			XCTAssertEqual(color.blue, 0, accuracy: 0.02, "not the profile's blue on \(type)")
		}
	}
}
