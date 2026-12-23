import ServiceManagement
import XCTest
@testable import ControllerKeys

@MainActor
final class LaunchAtLoginTests: XCTestCase {
	private final class FakeItem {
		var status: SMAppService.Status
		var registerResult: SMAppService.Status = .enabled
		var registerThrows = false
		var registers = 0
		var settingsOpened = 0
		init(_ status: SMAppService.Status) { self.status = status }

		var item: LaunchAtLogin.Item {
			.init(
				status: { self.status },
				register: {
					self.registers += 1
					self.status = self.registerResult
					if self.registerThrows { throw CocoaError(.featureUnsupported) }
				},
				unregister: { self.status = .notRegistered },
				openSystemSettings: { self.settingsOpened += 1 }
			)
		}
	}

	private var defaults: UserDefaults!
	private var suite = ""

	override func setUp() async throws {
		suite = "LaunchAtLoginTests.\(UUID().uuidString)"
		defaults = UserDefaults(suiteName: suite)
	}

	override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

	func testSwitchRegistersAndUnregistersWithMacOS() {
		let fake = FakeItem(.notRegistered)
		let login = LaunchAtLogin(item: fake.item, defaults: defaults)
		login.set(true)
		XCTAssertEqual(fake.status, .enabled)
		XCTAssertTrue(login.isOn)
		login.set(false)
		XCTAssertEqual(fake.status, .notRegistered)
		XCTAssertFalse(login.isOn)
	}

	func testApprovalNeededOpensSystemSettingsAndIsNotAFailure() {
		let fake = FakeItem(.notRegistered)
		fake.registerResult = .requiresApproval
		fake.registerThrows = true
		let login = LaunchAtLogin(item: fake.item, defaults: defaults)
		login.set(true)
		XCTAssertTrue(login.needsApproval)
		XCTAssertFalse(login.failed)
		XCTAssertEqual(fake.settingsOpened, 1)
	}

	func testFailureIsShownInsteadOfPretendingToBeOn() {
		let fake = FakeItem(.notRegistered)
		fake.registerResult = .notRegistered
		fake.registerThrows = true
		let login = LaunchAtLogin(item: fake.item, defaults: defaults)
		login.set(true)
		XCTAssertFalse(login.isOn)
		XCTAssertTrue(login.failed)
	}

	func testSavedPreferenceIsAppliedOnceAndNeverOverridesSystemSettings() {
		defaults.set(true, forKey: LaunchAtLogin.legacyPreferenceKey)
		let fake = FakeItem(.notRegistered)
		let login = LaunchAtLogin(item: fake.item, defaults: defaults)
		login.applySavedPreference()
		XCTAssertEqual(fake.registers, 1)
		XCTAssertTrue(login.isOn)
		fake.status = .notRegistered // Turned off in System Settings.
		login.applySavedPreference()
		XCTAssertEqual(fake.registers, 1)
	}

	func testNobodyIsRegisteredWithoutHavingAsked() {
		let fake = FakeItem(.notRegistered)
		LaunchAtLogin(item: fake.item, defaults: defaults).applySavedPreference()
		XCTAssertEqual(fake.registers, 0)
	}

	func testFailedSavedPreferenceIsRetriedNextLaunch() {
		defaults.set(true, forKey: LaunchAtLogin.legacyPreferenceKey)
		let fake = FakeItem(.notRegistered)
		fake.registerResult = .notRegistered
		fake.registerThrows = true
		LaunchAtLogin(item: fake.item, defaults: defaults).applySavedPreference()
		XCTAssertTrue(defaults.bool(forKey: LaunchAtLogin.legacyPreferenceKey))
	}
}
