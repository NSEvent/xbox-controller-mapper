import XCTest
@testable import ControllerKeys

@MainActor
final class SecondDayReminderTests: XCTestCase {
	private final class Center {
		var pending: [String: (title: String, date: Date)] = [:]
		var schedules = 0
	}

	private var calendar: Calendar = {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
		return calendar
	}()
	/// Second ID is unchanged (A), first is in the change group (B); see the vector below.
	private let inChange = "00000000-0000-0000-0000-000000000000"
	private let unchanged = "00000000-0000-0000-0000-000000000001"

	private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
		calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
	}

	private func make(_ center: Center, daysLeft: Int = 14, profile: @escaping () -> String? = { "Anki" }) -> SecondDayReminder {
		let reminder = SecondDayReminder(scheduler: .init(
			schedule: { id, title, _, date in center.schedules += 1; center.pending[id] = (title, date) },
			cancel: { $0.forEach { center.pending[$0] = nil } }
		))
		reminder.configure(trialDaysRemaining: { daysLeft }, profileName: profile)
		return reminder
	}

	/// Must equal the vector in controllerkeys-analytics/tests/test_growth_brief.py.
	func testGroupsMatchTheGradingScript() {
		let groups = (0..<8).map {
			TrialExperiment.getsChange("second-day-cue-v1", installID: "00000000-0000-0000-0000-00000000000\($0)") ? "B" : "A"
		}
		XCTAssertEqual(groups.joined(), "BAABBBBA")
	}

	func testSameTimeNextDayAndThreeDaysLater() {
		XCTAssertEqual(SecondDayReminderPlan.dates(lastUse: date(4, 15, 30), trialDaysRemaining: 14, calendar: calendar),
					   [date(5, 15, 30), date(8, 15, 30)])
	}

	func testNeverAtNight() {
		XCTAssertEqual(SecondDayReminderPlan.dates(lastUse: date(4, 23, 10), trialDaysRemaining: 14, calendar: calendar),
					   [date(5, 20), date(8, 20)])
		XCTAssertEqual(SecondDayReminderPlan.dates(lastUse: date(4, 1, 10), trialDaysRemaining: 14, calendar: calendar),
					   [date(5, 9), date(8, 9)])
	}

	func testNothingAfterTheTrialEnds() {
		XCTAssertEqual(SecondDayReminderPlan.dates(lastUse: date(4, 15), trialDaysRemaining: 3, calendar: calendar).count, 1)
		XCTAssertTrue(SecondDayReminderPlan.dates(lastUse: date(4, 15), trialDaysRemaining: 1, calendar: calendar).isEmpty)
	}

	func testOnlyTheChangeGroupIsRemindedAndNeverMoreThanTwice() {
		let center = Center()
		let reminder = make(center)
		reminder.handle(.firstDay(installID: unchanged, date: date(4, 15)))
		XCTAssertTrue(center.pending.isEmpty)
		for minute in stride(from: 0, to: 60, by: 1) {
			reminder.handle(.firstDay(installID: inChange, date: date(4, 15, minute)))
		}
		XCTAssertEqual(Set(center.pending.keys), Set(SecondDayReminderPlan.identifiers))
		XCTAssertEqual(center.schedules, 24, "Rescheduled every 5 minutes, not on every press")
	}

	func testReturningOrOptingOutWithdrawsReminders() {
		for end in [TelemetryService.ReturnVisit.returned, .optedOut] {
			let center = Center()
			let reminder = make(center)
			reminder.handle(.firstDay(installID: inChange, date: date(4, 15)))
			XCTAssertEqual(center.pending.count, 2)
			reminder.handle(end)
			XCTAssertTrue(center.pending.isEmpty)
		}
	}

	func testLicensedOrExpiredUsersAreNeverReminded() {
		let center = Center()
		make(center, daysLeft: 0).handle(.firstDay(installID: inChange, date: date(4, 15)))
		XCTAssertTrue(center.pending.isEmpty)
	}

	func testSwitchingProfileUpdatesTheMessage() {
		let center = Center()
		var profile: String?
		let reminder = make(center, profile: { profile })
		reminder.handle(.firstDay(installID: inChange, date: date(4, 15)))
		XCTAssertEqual(center.pending[SecondDayReminderPlan.identifiers[0]]?.title, "Your controller setup is ready")
		profile = "Anki"
		reminder.handle(.firstDay(installID: inChange, date: date(4, 15, 1)))
		XCTAssertEqual(center.pending[SecondDayReminderPlan.identifiers[0]]?.title, "Your Anki profile is ready")
	}

	func testLateEveningPastMidnightIsNotAReturn() {
		XCTAssertFalse(TelemetryService.isReturn(firstUse: date(4, 22), now: date(5, 1), calendar: calendar))
		XCTAssertFalse(TelemetryService.isReturn(firstUse: date(4, 8), now: date(4, 20), calendar: calendar))
		XCTAssertTrue(TelemetryService.isReturn(firstUse: date(4, 22), now: date(5, 9), calendar: calendar))
	}
}
