import Combine
import CryptoKit
import Foundation
import UserNotifications

/// Which half of new trials gets a change. Computed from the install ID that
/// analytics already uses, so no new data is collected. `growth-brief.py` in the
/// analytics repo repeats this exact rule to grade the test; keep them in step.
enum TrialExperiment {
	static let secondDayReminder = "second-day-cue-v1"

	/// First byte of sha256("<experiment>:<install ID>"): even = unchanged, odd = the change.
	static func getsChange(_ experiment: String, installID: String) -> Bool {
		let digest = Array(SHA256.hash(data: Data("\(experiment):\(installID)".utf8)))
		return digest[0] % 2 == 1
	}
}

/// When the reminders arrive and what they say. Pure, for tests.
enum SecondDayReminderPlan {
	static let identifiers = ["controllerkeys-second-day-1", "controllerkeys-second-day-2"]
	static let identifierPrefix = "controllerkeys-second-day-"
	static let hours = 9...20

	/// The day after the last first-day use, then 3 days later, at the same time of
	/// day but never at night. Nothing is planned past the end of the trial.
	static func dates(lastUse: Date, trialDaysRemaining: Int, calendar: Calendar = .current) -> [Date] {
		[1, 4].filter { $0 < trialDaysRemaining }.compactMap { offset in
			guard let day = calendar.date(byAdding: .day, value: offset, to: lastUse) else { return nil }
			let hour = calendar.component(.hour, from: day)
			guard !hours.contains(hour) else { return day }
			return calendar.date(bySettingHour: hour < hours.lowerBound ? hours.lowerBound : hours.upperBound,
								 minute: 0, second: 0, of: day)
		}
	}

	/// `profileName` is nil for the built-in default profile, whose name means nothing to a new user.
	static func text(profileName: String?) -> (title: String, body: String) {
		let name = profileName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		return (
			name.isEmpty
				? String(localized: "Your controller setup is ready")
				: String(format: String(localized: "Your %@ profile is ready"), name),
			String(localized: "Click to open ControllerKeys, then pick up your controller.")
		)
	}
}

/// Reminds a new trial user to come back on a second day, at most twice.
///
/// Most trials that set up a mapping never open the app again, and once it is quit
/// the controller does nothing until they do. So this uses notifications macOS
/// delivers even while ControllerKeys is closed, scheduled during the first day and
/// withdrawn as soon as the user returns, buys, or opts out of analytics.
/// It never asks for notification permission; without it, nothing is scheduled.
@MainActor
final class SecondDayReminder {
	static let shared = SecondDayReminder()

	struct Scheduler {
		var schedule: (_ identifier: String, _ title: String, _ body: String, _ date: Date) -> Void
		var cancel: (_ identifiers: [String]) -> Void
	}

	private let scheduler: Scheduler
	private var profileName: () -> String? = { nil }
	private var trialDaysRemaining: () -> Int = { 0 }
	private var lastPlanned: (date: Date, profile: String?)?
	private var cancellable: AnyCancellable?

	init(scheduler: Scheduler? = nil) {
		self.scheduler = scheduler ?? Scheduler(
			schedule: { UserNotificationHub.shared.schedule(identifier: $0, title: $1, body: $2, at: $3) },
			cancel: { UserNotificationHub.shared.cancelScheduled(identifiers: $0) }
		)
	}

	func start(license: LicenseManager, telemetry: TelemetryService, profileName: @escaping () -> String?) {
		configure(trialDaysRemaining: { license.trialDaysRemaining }, profileName: profileName)
		UserNotificationHub.shared.onClick(identifierPrefix: SecondDayReminderPlan.identifierPrefix) { _ in
			MainWindowOpener.shared.open()
		}
		telemetry.observeReturnVisit { [weak self] progress in
			Task { @MainActor in self?.handle(progress) }
		}
		cancellable = license.$status.sink { [weak self] status in
			if case .trial = status { return }
			self?.cancel()
		}
	}

	func configure(trialDaysRemaining: @escaping () -> Int, profileName: @escaping () -> String?) {
		self.trialDaysRemaining = trialDaysRemaining
		self.profileName = profileName
	}

	func handle(_ progress: TelemetryService.ReturnVisit) {
		switch progress {
		case .firstDay(let installID, let date):
			guard trialDaysRemaining() > 0,
				  TrialExperiment.getsChange(TrialExperiment.secondDayReminder, installID: installID) else { return }
			let profile = profileName()
			// Follow the latest use and profile, without rescheduling on every press.
			if let lastPlanned, lastPlanned.profile == profile, date.timeIntervalSince(lastPlanned.date) < 300 { return }
			lastPlanned = (date, profile)
			let text = SecondDayReminderPlan.text(profileName: profile)
			for (identifier, fireDate) in zip(
				SecondDayReminderPlan.identifiers,
				SecondDayReminderPlan.dates(lastUse: date, trialDaysRemaining: trialDaysRemaining())
			) {
				scheduler.schedule(identifier, text.title, text.body, fireDate)
			}
		case .returned, .optedOut:
			cancel()
		}
	}

	private func cancel() {
		lastPlanned = nil
		scheduler.cancel(SecondDayReminderPlan.identifiers)
	}
}
