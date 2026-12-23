import Foundation

/// Notices the first time a new trial user comes back on a later day.
///
/// `useful_day` can't show this: it is sent only on a still later day, so someone
/// who returned exactly once is never counted.
extension TelemetryService {
	nonisolated enum ReturnVisit: Equatable {
		case firstDay(installID: String, date: Date)
		case returned
		case optedOut
	}

	static let returnVisitEvent = "second_day_used"
	static let returnVisitMarker = "telemetryDidReportSecondDay"
	static let firstUseDateKey = "telemetryFirstUseDate"
	static let returnVisitDoneKey = "telemetryReturnVisitDone"

	/// A late evening that runs past midnight is still the first day.
	static func isReturn(firstUse: Date, now: Date, calendar: Calendar = .current) -> Bool {
		now.timeIntervalSince(firstUse) >= 8 * 3600 && !calendar.isDate(firstUse, inSameDayAs: now)
	}

	func observeReturnVisit(_ observer: @escaping (ReturnVisit) -> Void) {
		stateQueue.async { self.returnVisitObserver = observer }
	}

	/// Runs on `stateQueue`, after a successful action. Installs whose first action
	/// predates this version have no first-use date and are left out.
	func trackReturnVisitLocked(at date: Date, isFirstAction: Bool) {
		guard !defaults.bool(forKey: Self.returnVisitDoneKey) else { return }
		let stored = defaults.double(forKey: Self.firstUseDateKey)
		if stored == 0 {
			guard isFirstAction else {
				defaults.set(true, forKey: Self.returnVisitDoneKey)
				return
			}
			defaults.set(date.timeIntervalSince1970, forKey: Self.firstUseDateKey)
		} else if Self.isReturn(firstUse: Date(timeIntervalSince1970: stored), now: date) {
			_ = enqueueMilestone(event: Self.returnVisitEvent, marker: Self.returnVisitMarker)
			defaults.set(true, forKey: Self.returnVisitDoneKey)
			returnVisitObserver?(.returned)
			return
		}
		returnVisitObserver?(.firstDay(installID: installID, date: date))
	}
}
