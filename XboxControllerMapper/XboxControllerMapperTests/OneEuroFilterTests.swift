import XCTest
@testable import ControllerKeys

/// The smoothing behind gyro aiming. Uses the settings the mapping engine uses.
@MainActor
final class OneEuroFilterTests: XCTestCase {
	private let dt = 1.0 / 120
	private var filter = OneEuroFilter(fcmin: 1.0, beta: 0.007, dcutoff: 1.0)

	func testFirstSamplePassesThroughAndSteadyInputStaysPut() {
		for _ in 0..<50 {
			XCTAssertEqual(filter.filter(3.5, dt: dt), 3.5, accuracy: 1e-9)
		}
	}

	func testStepSettlesOnTheNewValueWithoutOvershooting() {
		_ = filter.filter(0, dt: dt)
		var last = 0.0
		for _ in 0..<600 {
			let value = filter.filter(10, dt: dt)
			XCTAssertGreaterThanOrEqual(value, last)
			XCTAssertLessThanOrEqual(value, 10)
			last = value
		}
		XCTAssertEqual(last, 10, accuracy: 0.01)
	}

	func testHandTremorShrinksToUnderATenth() {
		var peak = 0.0
		for i in 0..<240 {
			let value = filter.filter(5 + (i.isMultiple(of: 2) ? 0.1 : -0.1), dt: dt)
			if i >= 120 { peak = max(peak, abs(value - 5)) }
		}
		XCTAssertLessThan(peak, 0.01)
	}

	/// The point of this filter over a plain low-pass: fast motion is smoothed less.
	func testFastMotionLagsProportionallyLessThanSlowMotion() {
		func relativeLag(speed: Double) -> Double {
			var filter = OneEuroFilter(fcmin: 1.0, beta: 0.007, dcutoff: 1.0)
			var input = 0.0, output = 0.0
			for i in 0..<240 {
				input = speed * Double(i) * dt
				output = filter.filter(input, dt: dt)
			}
			return (input - output) / speed // Seconds behind.
		}
		let slow = relativeLag(speed: 1)
		let fast = relativeLag(speed: 1000)
		XCTAssertGreaterThan(fast, 0)
		XCTAssertLessThan(fast, slow / 4)
	}

	/// Two half-length steps must smooth about as much as one full step, so aim
	/// feels the same at different controller report rates.
	func testSmoothingFollowsElapsedTimeNotSampleCount() {
		func value(after seconds: Double, rate: Double) -> Double {
			var filter = OneEuroFilter(fcmin: 1.0, beta: 0, dcutoff: 1.0)
			var output = filter.filter(0, dt: 1 / rate)
			for _ in 0..<Int((seconds * rate).rounded()) { output = filter.filter(1, dt: 1 / rate) }
			return output
		}
		XCTAssertEqual(value(after: 0.1, rate: 100), value(after: 0.1, rate: 200), accuracy: 0.02)
	}

	/// Re-entering gyro aiming must not drag in the previous motion.
	func testResetForgetsEarlierMotion() {
		for i in 0..<60 { _ = filter.filter(Double(i) * 50, dt: dt) }
		filter.reset()
		var fresh = OneEuroFilter(fcmin: 1.0, beta: 0.007, dcutoff: 1.0)
		for x in [2.0, 4, 1, 7] {
			XCTAssertEqual(filter.filter(x, dt: dt), fresh.filter(x, dt: dt), accuracy: 1e-9)
		}
	}

	/// Two reports can carry the same timestamp. That must neither divide by zero
	/// nor change what the next real sample produces.
	func testZeroOrNegativeElapsedTimePassesThroughWithoutChangingState() {
		var reference = filter
		_ = filter.filter(1, dt: dt)
		_ = reference.filter(1, dt: dt)
		XCTAssertEqual(filter.filter(9, dt: 0), 9)
		XCTAssertEqual(filter.filter(-9, dt: -dt), -9)
		let next = filter.filter(2, dt: dt)
		XCTAssertTrue(next.isFinite)
		XCTAssertEqual(next, reference.filter(2, dt: dt), accuracy: 1e-9)
	}
}
