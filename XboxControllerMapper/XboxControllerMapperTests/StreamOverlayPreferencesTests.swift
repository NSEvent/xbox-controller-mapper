import XCTest
@testable import ControllerKeys

final class StreamOverlayPreferencesTests: XCTestCase {
	func testCommandFeedbackHidesArgumentsUnlessHinted() {
		let commands: [SystemCommand] = [
			.shellCommand(command: "echo private", inTerminal: false),
			.openLink(url: "https://private.example"),
			.httpRequest(url: "https://private.example", body: "private"),
			.obsWebSocket(url: "ws://private", password: "private", requestType: "private")
		]
		for command in commands {
			var mapping = KeyMapping(systemCommand: command)
			XCTAssertFalse(mapping.feedbackString.contains("private"))
			XCTAssertFalse(mapping.feedbackString.isEmpty)
			mapping.hint = "Start show"
			XCTAssertEqual(mapping.feedbackString, "Start show")
		}
	}

	func testDefaultsAndSavedValues() throws {
		let suite = "StreamOverlayTests-\(UUID().uuidString)"
		let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
		defer { defaults.removePersistentDomain(forName: suite) }
		let original = StreamOverlayPreferences(defaults: defaults)
		XCTAssertTrue(original.alwaysOnTop)
		XCTAssertFalse(original.textOnly)
		XCTAssertEqual(original.size, CGSize(width: 220, height: 200))
		XCTAssertEqual(original.opacity, 1)
		defaults.set(1.5, forKey: StreamOverlayPreferences.scaleKey)
		defaults.set(0.6, forKey: StreamOverlayPreferences.opacityKey)
		defaults.set(false, forKey: StreamOverlayPreferences.pinKey)
		defaults.set(true, forKey: StreamOverlayPreferences.textKey)
		let saved = StreamOverlayPreferences(defaults: defaults)
		XCTAssertEqual(saved.size, CGSize(width: 330, height: 54))
		XCTAssertFalse(saved.alwaysOnTop)
		XCTAssertTrue(saved.textOnly)
		XCTAssertEqual(saved.opacity, 0.6, accuracy: 0.001)
	}

	func testLimitsAndNonFinitePreferences() {
		let large = StreamOverlayPreferences(scale: 20, opacity: -1)
		XCTAssertEqual(large.size, CGSize(width: 440, height: 400))
		XCTAssertEqual(large.opacity, 0.25)
		let small = StreamOverlayPreferences(scale: 0, opacity: 5)
		XCTAssertEqual(small.size, CGSize(width: 110, height: 100))
		XCTAssertEqual(small.opacity, 1)
		XCTAssertEqual(StreamOverlayPreferences(scale: .nan, opacity: .infinity), StreamOverlayPreferences())
	}

	func testResizedOrRestoredFrameStaysOnScreen() {
		let screen = CGRect(x: -1280, y: -100, width: 1280, height: 800)
		let settings = StreamOverlayPreferences(scale: 2)
		let target = settings.frame(topLeft: CGPoint(x: -10, y: -999), on: screen)
		XCTAssertEqual(target, CGRect(x: -440, y: -100, width: 440, height: 400))
		let clipped = settings.frame(topLeft: CGPoint(x: -5000, y: 5000), on: screen)
		XCTAssertEqual(clipped, CGRect(x: -1280, y: 300, width: 440, height: 400))
		let tiny = CGRect(x: 100, y: 20, width: 220, height: 240)
		XCTAssertTrue(tiny.contains(settings.frame(topLeft: .zero, on: tiny)))
	}
}
