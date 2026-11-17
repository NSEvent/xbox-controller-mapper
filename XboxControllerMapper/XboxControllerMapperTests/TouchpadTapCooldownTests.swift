import XCTest
@testable import ControllerKeys

/// A tap blocks movement for a touch that starts within the tap cooldown so a
/// double-tap doesn't drift the cursor. That block must not hold a real drag:
/// tap, then immediately touch and swipe, should move the cursor mid-touch.
@MainActor
final class TouchpadTapCooldownTests: XCTestCase {
	private var controllerService: ControllerService!
	private final class EventLog: @unchecked Sendable {
		private let lock = NSLock()
		private var events: [ControllerInputEvent] = []
		func append(_ event: ControllerInputEvent) { lock.withLock { events.append(event) } }
		var moveCount: Int {
			lock.withLock { events.filter { if case .touchpadMoved = $0 { return true }; return false }.count }
		}
	}
	private let events = EventLog()

	override func setUp() async throws {
		try await super.setUp()
		controllerService = ControllerService(enableHardwareMonitoring: false)
		let events = events
		controllerService.onInputEvent = { event in events.append(event) }
	}

	override func tearDown() async throws {
		controllerService?.onInputEvent = nil
		controllerService?.cleanup()
		controllerService = nil
		try await super.tearDown()
	}

	private func touch(_ x: Float, _ y: Float) {
		controllerService.updateTouchpad(x: x, y: y, isTouching: true)
	}

	private func lift() {
		controllerService.updateTouchpad(x: 0, y: 0, isTouching: false)
	}

	private var isBlocked: Bool {
		controllerService.storage.lock.withLock { controllerService.storage.touchpadMovementBlocked }
	}

	private func tapThenTouch() {
		touch(0, 0)
		touch(0, 0)
		lift()
		touch(0, 0)
		XCTAssertTrue(isBlocked, "a touch inside the tap cooldown starts blocked")
	}

	func testDragAfterTapReleasesCooldownBlock() {
		tapThenTouch()
		var x: Float = 0
		for _ in 0..<12 {
			x += 0.02
			touch(x, 0)
		}
		XCTAssertFalse(isBlocked, "an intentional drag must release the cooldown block")
		XCTAssertGreaterThan(events.moveCount, 0, "the drag must move the cursor before lift")
	}

	func testStationarySecondTapStaysBlocked() {
		tapThenTouch()
		for _ in 0..<6 {
			touch(0.01, 0.01)
		}
		XCTAssertTrue(isBlocked, "jitter on a second tap must stay suppressed")
		XCTAssertEqual(events.moveCount, 0)
	}
}
