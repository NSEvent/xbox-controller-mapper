import Foundation

/// Builds the AppleScript that runs a command in the user's terminal app.
///
/// Every feature that opens a terminal goes through here, so escaping can't be
/// fixed in one place and missed in another.
enum TerminalAppleScript {
	/// - Parameter sanitizedAppName: A name accepted by `AppleScriptEscaping.sanitizeAppName`.
	static func source(command: String, sanitizedAppName: String) -> String {
		let escapedCommand = AppleScriptEscaping.escapeForString(command)
		switch sanitizedAppName {
		case "iTerm":
			return """
			tell application "iTerm"
			    activate
			    create window with default profile
			    delay 0.3
			    tell current session of current window
			        write text "\(escapedCommand)"
			    end tell
			end tell
			"""
		case "Warp":
			return """
			tell application "Warp"
			    activate
			    delay 0.5
			    tell application "System Events"
			        tell process "Warp"
			            keystroke "t" using command down
			            delay 0.3
			            keystroke "\(escapedCommand)"
			            delay 0.1
			            keystroke return
			        end tell
			    end tell
			end tell
			"""
		case "Alacritty", "Kitty", "Hyper":
			return """
			tell application "\(sanitizedAppName)"
			    activate
			    delay 0.5
			    tell application "System Events"
			        tell process "\(sanitizedAppName)"
			            keystroke "n" using command down
			            delay 0.3
			            keystroke "\(escapedCommand)"
			            delay 0.1
			            keystroke return
			        end tell
			    end tell
			end tell
			"""
		default: // Terminal.app
			return """
			tell application "Terminal"
			    activate
			    delay 0.2
			    do script "\(escapedCommand)"
			end tell
			"""
		}
	}
}
