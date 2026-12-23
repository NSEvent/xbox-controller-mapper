import XCTest
@testable import ControllerKeys

/// AppleScript injection was fixed at 5 call sites, one at a time (#197, #205,
/// #215 and earlier). These check the finished scripts, not just the escaper.
/// Nothing here sends events to another app: only string literals are run.
final class AppleScriptInjectionTests: XCTestCase {
	private let hostile = [
		#"" & (do shell script "id") & ""#,
		#"\" & (do shell script "id") & ""#,
		#"trailing backslash \"#,
		"line1\nend tell\ndo shell script \"id\"",
		"carriage\rreturn",
		"tab\there",
		#"cd '/tmp/it'\''s "quoted"'"#,
		"emoji 🎮 and ünïcode"
	]

	/// Ask the real AppleScript parser what the escaped text means.
	@MainActor
	func testAppleScriptReadsEveryEscapedStringBackUnchanged() throws {
		for text in hostile {
			let script = try XCTUnwrap(NSAppleScript(source: "return \"\(AppleScriptEscaping.escapeForString(text))\""))
			var error: NSDictionary?
			let result = script.executeAndReturnError(&error)
			XCTAssertNil(error, "\(text): \(String(describing: error))")
			XCTAssertEqual(result.stringValue, text)
		}
	}

	func testTerminalScriptsKeepTheCommandInsideOneString() {
		for app in ["Terminal", "iTerm", "Warp", "Alacritty", "Kitty", "Hyper", "Unknown"] {
			let benign = structure(TerminalAppleScript.source(command: "x", sanitizedAppName: app))
			for command in hostile {
				let script = TerminalAppleScript.source(command: command, sanitizedAppName: app)
				XCTAssertEqual(structure(script), benign, "\(app): \(command)")
				XCTAssertTrue(script.contains("\"\(AppleScriptEscaping.escapeForString(command))\""))
			}
		}
	}

	func testUnknownTerminalFallsBackToTerminalApp() {
		XCTAssertTrue(TerminalAppleScript.source(command: "ls", sanitizedAppName: "Rio")
			.hasPrefix("tell application \"Terminal\""))
	}

	func testSafariPrivateWindowKeepsTheURLInsideOneString() {
		let benign = structure(CommandWheelManager.safariPrivateWindowScript(url: "https://example.com"))
		for text in hostile {
			XCTAssertEqual(structure(CommandWheelManager.safariPrivateWindowScript(url: "https://example.com/" + text)), benign)
		}
	}

	/// The script with each string literal's contents removed. Injected code
	/// would land outside a literal and change this.
	private func structure(_ script: String) -> String {
		var output = "", inString = false, escaped = false
		for character in script {
			if inString {
				if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" {
					inString = false
					output.append(character)
				}
			} else {
				if character == "\"" { inString = true }
				output.append(character)
			}
		}
		XCTAssertFalse(inString, "unterminated string: \(script)")
		return output
	}
}
