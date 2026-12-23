import AppKit
import XCTest
@testable import ControllerKeys

/// Macro steps queue text and keys back to back. Each must finish before the
/// next goes out. Runs the real InputSimulator with recorded events and a
/// private clipboard, so nothing is typed.
final class TypedTextOrderTests: XCTestCase {
	private var pasteboard: NSPasteboard!
	private var recorder: KeyboardRecorder!
	private var simulator: InputSimulator!

	override func setUp() {
		super.setUp()
		pasteboard = NSPasteboard.withUniqueName()
		pasteboard.clearContents()
		pasteboard.setString("user clipboard", forType: .string)
		recorder = KeyboardRecorder(pasteboard: pasteboard)
		simulator = InputSimulator(
			keyboardEventPoster: recorder,
			clipboard: ClipboardRestoreSession(pasteboard: pasteboard),
			isAccessibilityTrusted: true
		)
	}

	override func tearDown() {
		simulator = nil
		pasteboard.releaseGlobally()
		super.tearDown()
	}

	func testReturnAfterAPasteFollowsThePaste() {
		simulator.typeText("snippet", speed: 0, pressEnter: false)
		simulator.pressKey(36, modifiers: CGEventFlags())
		XCTAssertEqual(presses(2), ["paste snippet", "key 36"])
	}

	func testPressReturnComesBeforeTheNextKey() {
		simulator.typeText("snippet", speed: 0, pressEnter: true)
		simulator.pressKey(48, modifiers: CGEventFlags())
		simulator.typeText("ab", speed: 60_000, pressEnter: true)
		simulator.pressKey(48, modifiers: CGEventFlags())
		XCTAssertEqual(presses(7), ["paste snippet", "key 36", "key 48", "a", "b", "key 36", "key 48"])
	}

	func testPastesInARowEachPasteTheirOwnText() {
		simulator.typeText("one", speed: 0, pressEnter: false)
		simulator.typeText("two", speed: 0, pressEnter: false)
		XCTAssertEqual(presses(2), ["paste one", "paste two"])
		let restored = expectation(description: "clipboard restored")
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { restored.fulfill() }
		wait(for: [restored], timeout: 3)
		XCTAssertEqual(pasteboard.string(forType: .string), "user clipboard")
	}

	/// The first `count` presses, then a pause to catch any extra.
	private func presses(_ count: Int) -> [String] {
		let deadline = Date().addingTimeInterval(5)
		while recorder.presses.count < count, Date() < deadline { usleep(5_000) }
		usleep(150_000)
		return recorder.presses
	}
}

private nonisolated final class KeyboardRecorder: KeyboardEventPosting, @unchecked Sendable {
	private let lock = NSLock()
	private let pasteboard: NSPasteboard
	private var recorded: [String] = []

	init(pasteboard: NSPasteboard) { self.pasteboard = pasteboard }

	var presses: [String] { lock.withLock { recorded } }

	func postKeyboardEvent(_ event: CGEvent) {
		guard event.type == .keyDown else { return }  // a modifier is flagsChanged
		let key = event.getIntegerValueField(.keyboardEventKeycode)
		let press: String
		if key == 0 {
			var length = 0, characters = [UniChar](repeating: 0, count: 8)
			event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &characters)
			press = String(utf16CodeUnits: characters, count: length)
		} else if key == 9, event.flags.contains(.maskCommand) {
			press = "paste \(pasteboard.string(forType: .string) ?? "nothing")"
		} else if key == 55 {
			return
		} else {
			press = "key \(key)"
		}
		lock.withLock { recorded.append(press) }
	}
}
