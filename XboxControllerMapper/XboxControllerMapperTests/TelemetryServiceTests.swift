import XCTest
@testable import ControllerKeys

final class TelemetryServiceTests: XCTestCase {
    private final class TransportRecorder: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var requests: [URLRequest] = []
        private var completions: [(Int?) -> Void] = []

        func send(_ request: URLRequest, completion: @escaping (Int?) -> Void) {
            lock.lock()
            requests.append(request)
            completions.append(completion)
            lock.unlock()
        }

        func respondNext(_ status: Int?) {
            lock.lock()
            let completion = completions.isEmpty ? nil : completions.removeFirst()
            lock.unlock()
            completion?(status)
        }

        func requestBodies() -> [[String: Any]] {
            lock.lock()
            let snapshot = requests
            lock.unlock()
            return snapshot.compactMap { request in
                guard let data = request.httpBody else { return nil }
                return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            }
        }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date: Date

        init(_ date: Date) { self.date = date }

        func now() -> Date {
            lock.lock()
            defer { lock.unlock() }
            return date
        }

        func set(_ newDate: Date) {
            lock.lock()
            date = newDate
            lock.unlock()
        }
    }

    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "TelemetryServiceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testLaunchQueuesVersionedIdempotentFunnelBatchAndRemovesItOnlyAfterSuccess() throws {
        let recorder = TransportRecorder()
        let service = makeService(recorder: recorder)

        service.appLaunched(status: "trial")
        service.synchronizeForTesting()

        XCTAssertEqual(service.pendingEventCountForTesting(), 4)
        let events = try eventPayloads(in: recorder.requestBodies()).first ?? []
        XCTAssertEqual(Set(events.compactMap { $0["event"] as? String }), [
            "install", "trial_started", "app_version_first_seen", "launch",
        ])
        for event in events {
			XCTAssertEqual(event["schema_version"] as? Int, 4)
            XCTAssertNotNil(event["event_id"] as? String)
            XCTAssertNotNil(event["occurred_at"] as? String)
            XCTAssertNil(event["key_code"])
            XCTAssertNil(event["profile_name"])
            XCTAssertNil(event["controller_name"])
        }

        recorder.respondNext(200)
        service.synchronizeForTesting()
        XCTAssertEqual(service.pendingEventCountForTesting(), 0)

        service.appLaunched(status: "trial")
        service.synchronizeForTesting()
        XCTAssertEqual(service.pendingEventCountForTesting(), 0)
        XCTAssertEqual(recorder.requestBodies().count, 1, "Acknowledged markers must suppress duplicates")
    }

    func testRejectedMilestonesCanBeQueuedAgain() {
        let recorder = TransportRecorder()
        let service = makeService(recorder: recorder)

        service.appLaunched(status: "trial")
        service.synchronizeForTesting()
        recorder.respondNext(400)
        service.synchronizeForTesting()
        XCTAssertEqual(service.pendingEventCountForTesting(), 0)

        service.appLaunched(status: "trial")
        service.synchronizeForTesting()
        XCTAssertEqual(service.pendingEventCountForTesting(), 4)
        XCTAssertEqual(recorder.requestBodies().count, 2)
    }

    func testFailedDeliverySurvivesServiceRecreationAndRetriesWithSameEventIDs() throws {
        let firstRecorder = TransportRecorder()
        let firstService = makeService(recorder: firstRecorder)
        firstService.appLaunched(status: "trial")
        firstService.synchronizeForTesting()
        let originalIDs = try eventIDs(in: firstRecorder.requestBodies())

        firstRecorder.respondNext(503)
        firstService.synchronizeForTesting()
        XCTAssertEqual(firstService.pendingEventCountForTesting(), 4)

        defaults.set(0, forKey: "telemetryRetryAfter")
        let retryRecorder = TransportRecorder()
        let retryService = makeService(recorder: retryRecorder)
        retryService.appLaunched(status: "trial")
        retryService.synchronizeForTesting()
        XCTAssertEqual(try eventIDs(in: retryRecorder.requestBodies()), originalIDs)

        retryRecorder.respondNext(200)
        retryService.synchronizeForTesting()
        XCTAssertEqual(retryService.pendingEventCountForTesting(), 0)
    }

    func testDailyUseUploadsOnlyBucketsAndCoarseCategories() throws {
        let recorder = TransportRecorder()
        let clock = Clock(ISO8601DateFormatter().date(from: "2026-09-01T12:00:00Z")!)
        let service = makeService(recorder: recorder, clock: clock)
        service.appLaunched(status: "trial")
        service.synchronizeForTesting()
        recorder.respondNext(200)
        service.synchronizeForTesting()

        service.recordSuccessfulAction(category: .macro, isComplex: true)
        service.synchronizeForTesting()
        recorder.respondNext(200)
        service.synchronizeForTesting()
        for _ in 0..<5 {
            service.recordSuccessfulAction(category: .keyboard, isComplex: false)
        }

        clock.set(ISO8601DateFormatter().date(from: "2026-09-02T12:00:00Z")!)
        service.appLaunched(status: "trial")
        service.synchronizeForTesting()

        let events = try eventPayloads(in: recorder.requestBodies()).flatMap { $0 }
        let usefulDay = try XCTUnwrap(events.first { ($0["event"] as? String) == "useful_day" })
        XCTAssertEqual(usefulDay["client_day"] as? String, "2026-09-01")
        XCTAssertEqual(usefulDay["action_count_bucket"] as? String, "6-25")
        XCTAssertEqual(usefulDay["feature_categories"] as? [String], ["keyboard", "macro"])
        XCTAssertEqual(usefulDay["complex_action_used"] as? Bool, true)
    }

	func testContinuousPointerOnlyUseActivatesAndSurvivesDayRolloverWithoutFrameCounting() throws {
		let recorder = TransportRecorder()
		let clock = Clock(ISO8601DateFormatter().date(from: "2026-09-01T23:59:59Z")!)
		let service = makeService(recorder: recorder, clock: clock)
		for _ in 0..<1_200 { service.recordContinuousPointerActivity() }
		service.synchronizeForTesting()
		recorder.respondNext(200)
		service.synchronizeForTesting()

		clock.set(ISO8601DateFormatter().date(from: "2026-09-02T00:00:00Z")!)
		service.recordContinuousPointerActivity()
		service.synchronizeForTesting()
		let events = try eventPayloads(in: recorder.requestBodies()).flatMap { $0 }
		XCTAssertEqual(events.filter { ($0["event"] as? String) == "first_action_succeeded" }.count, 1)
		let day = try XCTUnwrap(events.first { ($0["event"] as? String) == "useful_day" })
		XCTAssertEqual(day["client_day"] as? String, "2026-09-01")
		XCTAssertEqual(day["action_count_bucket"] as? String, "1-5")
		XCTAssertEqual(day["feature_categories"] as? [String], ["pointer"])
		XCTAssertEqual(day["funnel_version"] as? String, "trial-v4-2026-09")
		XCTAssertEqual(day["complex_action_used"] as? Bool, false)
	}

	func testReturnVisitIsReportedOnceAndRightAway() throws {
		let recorder = TransportRecorder()
		let clock = Clock(ISO8601DateFormatter().date(from: "2026-09-01T12:00:00Z")!)
		let service = makeService(recorder: recorder, clock: clock)
		var seen: [TelemetryService.ReturnVisit] = []
		service.observeReturnVisit { seen.append($0) }
		func use(_ time: String) {
			clock.set(ISO8601DateFormatter().date(from: time)!)
			service.recordSuccessfulAction(category: .keyboard, isComplex: false)
			service.synchronizeForTesting()
			recorder.respondNext(200)
			service.synchronizeForTesting()
		}
		use("2026-09-01T12:00:00Z")
		use("2026-09-01T12:01:00Z")
		XCTAssertEqual(seen.count, 2)
		XCTAssertFalse(seen.contains(.returned))
		use("2026-09-02T12:30:00Z")
		use("2026-09-03T12:30:00Z")
		XCTAssertEqual(seen.filter { $0 == .returned }.count, 1)
		XCTAssertEqual(seen.count, 3, "Nothing is tracked after the return")
		let events = try eventPayloads(in: recorder.requestBodies()).flatMap { $0 }
		let returns = events.filter { ($0["event"] as? String) == "second_day_used" }
		XCTAssertEqual(returns.count, 1)
		XCTAssertTrue((returns[0]["occurred_at"] as? String ?? "").hasPrefix("2026-09-02"))
	}

	func testInstallsFromBeforeReturnTrackingAreLeftOut() throws {
		defaults.set(true, forKey: TelemetryService.Key.didReportFirstAction)
		let recorder = TransportRecorder()
		let clock = Clock(ISO8601DateFormatter().date(from: "2026-09-01T12:00:00Z")!)
		let service = makeService(recorder: recorder, clock: clock)
		var seen: [TelemetryService.ReturnVisit] = []
		service.observeReturnVisit { seen.append($0) }
		for day in 1...3 {
			clock.set(ISO8601DateFormatter().date(from: "2026-09-0\(day)T12:00:00Z")!)
			service.recordSuccessfulAction(category: .keyboard, isComplex: false)
			service.synchronizeForTesting()
		}
		XCTAssertTrue(seen.isEmpty)
	}

	func testPointerActivityHonorsOptOutAndCanResumeInSameSecond() throws {
		let recorder = TransportRecorder()
		let service = makeService(recorder: recorder)
		defaults.set(false, forKey: "telemetryEnabled")
		service.recordContinuousPointerActivity()
		service.synchronizeForTesting()
		XCTAssertTrue(recorder.requestBodies().isEmpty)

		defaults.set(true, forKey: "telemetryEnabled")
		service.recordContinuousPointerActivity()
		service.synchronizeForTesting()
		XCTAssertEqual(service.pendingEventCountForTesting(), 1)
		defaults.set(false, forKey: "telemetryEnabled")
		service.preferenceChanged(enabled: false)
		service.synchronizeForTesting()
		defaults.set(true, forKey: "telemetryEnabled")
		service.recordContinuousPointerActivity()
		service.synchronizeForTesting()
		XCTAssertEqual(service.pendingEventCountForTesting(), 1)
	}

	func testPointerActivityIsDisabledInTestAndScreenshotRuntimes() {
		let recorder = TransportRecorder()
		let service = TelemetryService(defaults: defaults, transport: recorder.send,
									   runtimeAllowsTelemetry: { false }, schedulesRetries: false)
		service.recordContinuousPointerActivity()
		service.synchronizeForTesting()
		XCTAssertTrue(recorder.requestBodies().isEmpty)
		XCTAssertEqual(service.pendingEventCountForTesting(), 0)
	}

    func testOnboardingUsesOnlyCoarseOptionalDimensions() throws {
        let recorder = TransportRecorder()
        let service = makeService(recorder: recorder)

        service.onboardingStepReached(
            .inputMonitoring,
            accessibilityGranted: false,
            inputMonitoringGranted: false
        )
        service.onboardingCompleted(
            elapsedSeconds: 75,
            accessibilityGranted: true,
            inputMonitoringGranted: false,
            useCase: .couchControl
        )
        service.synchronizeForTesting()
        recorder.respondNext(200)
        service.synchronizeForTesting()

        let events = try eventPayloads(in: recorder.requestBodies()).flatMap { $0 }
        let step = try XCTUnwrap(events.first { ($0["event"] as? String) == "onboarding_step_reached" })
        XCTAssertEqual(step["onboarding_stage"] as? String, "input_monitoring")
        XCTAssertEqual(step["permission_state"] as? String, "accessibility_missing")

        let completed = try XCTUnwrap(events.first { ($0["event"] as? String) == "onboarding_completed" })
        XCTAssertEqual(completed["elapsed_time_bucket"] as? String, "1_to_2m")
        XCTAssertEqual(completed["permission_state"] as? String, "accessibility_only")
        XCTAssertEqual(completed["use_case"] as? String, "couch_control")
    }

	func testPurposeRecordsIntentBeforeCompletionAndDeduplicatesChoices() throws {
		let recorder = TransportRecorder()
		let service = makeService(recorder: recorder)
		service.onboardingPurposeSelected(.photoVideo)
		service.synchronizeForTesting()
		recorder.respondNext(200)
		service.synchronizeForTesting()
		service.onboardingPurposeSelected(.photoVideo)
		service.onboardingPurposeSelected(nil)
		service.synchronizeForTesting()
		recorder.respondNext(200)
		service.synchronizeForTesting()
		service.onboardingPurposeSelected(nil)
		service.synchronizeForTesting()
		let events = try eventPayloads(in: recorder.requestBodies()).flatMap { $0 }
		let selected = events.filter { ($0["event"] as? String) == "onboarding_purpose_selected" }
		XCTAssertEqual(selected.count, 1)
		XCTAssertEqual(selected.first?["use_case"] as? String, "photo_video")
		XCTAssertEqual(selected.first?["onboarding_stage"] as? String, "welcome")
		let skipped = events.filter { ($0["event"] as? String) == "onboarding_purpose_skipped" }
		XCTAssertEqual(skipped.count, 1)
		XCTAssertNil(skipped.first?["use_case"])
		XCTAssertFalse(events.contains { ($0["event"] as? String) == "onboarding_completed" })
	}

	func testPurposeHonorsTelemetryOptOut() {
		let recorder = TransportRecorder()
		let service = makeService(recorder: recorder)
		defaults.set(false, forKey: "telemetryEnabled")
		service.onboardingPurposeSelected(.coding)
		service.onboardingPurposeSelected(nil)
		service.synchronizeForTesting()
		XCTAssertTrue(recorder.requestBodies().isEmpty)
		XCTAssertEqual(service.pendingEventCountForTesting(), 0)
	}

    func testOptOutDeletesPendingEvents() {
        let recorder = TransportRecorder()
        let service = makeService(recorder: recorder)
        service.appLaunched(status: "trial")
        service.synchronizeForTesting()
        XCTAssertGreaterThan(service.pendingEventCountForTesting(), 0)

        defaults.set(false, forKey: "telemetryEnabled")
        service.preferenceChanged(enabled: false)
        service.synchronizeForTesting()
        XCTAssertEqual(service.pendingEventCountForTesting(), 0)
    }

    func testSendFromBeforeOptOutDoesNotUnlockASecondConcurrentSend() throws {
        let recorder = TransportRecorder()
        let service = makeService(recorder: recorder)
        service.appLaunched(status: "trial")
        service.synchronizeForTesting()
        XCTAssertEqual(recorder.requestBodies().count, 1)

        // Opt out and back in while the first send is still in flight.
        defaults.set(false, forKey: "telemetryEnabled")
        service.preferenceChanged(enabled: false)
        defaults.set(true, forKey: "telemetryEnabled")
        service.preferenceChanged(enabled: true)
        service.appLaunched(status: "trial")
        service.synchronizeForTesting()
        XCTAssertEqual(recorder.requestBodies().count, 2)

        // The pre-opt-out send finishes; the newer send is still in flight.
        recorder.respondNext(200)
        service.synchronizeForTesting()
        XCTAssertEqual(recorder.requestBodies().count, 2, "a stale completion must not start a duplicate send")

        recorder.respondNext(200)
        service.synchronizeForTesting()
        XCTAssertEqual(service.pendingEventCountForTesting(), 0)
    }

    private func makeService(
        recorder: TransportRecorder,
        clock: Clock = Clock(ISO8601DateFormatter().date(from: "2026-09-02T12:00:00Z")!)
    ) -> TelemetryService {
        TelemetryService(
            defaults: defaults,
            now: clock.now,
            transport: recorder.send,
            runtimeAllowsTelemetry: { true },
            schedulesRetries: false
        )
    }

    private func eventPayloads(in bodies: [[String: Any]]) throws -> [[[String: Any]]] {
        try bodies.map { body in
            try XCTUnwrap(body["events"] as? [[String: Any]])
        }
    }

    private func eventIDs(in bodies: [[String: Any]]) throws -> [String] {
        try eventPayloads(in: bodies)
            .flatMap { $0 }
            .compactMap { $0["event_id"] as? String }
    }
}
