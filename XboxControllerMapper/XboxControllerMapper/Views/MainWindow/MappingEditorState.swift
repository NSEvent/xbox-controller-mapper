import Foundation
import CoreGraphics

/// Holds the editable state for a single action mapping variant (primary, long hold, or double tap).
/// Replaces the triplicated @State properties in ButtonMappingSheet.
struct MappingEditorState {
    // MARK: - Action type
    var mappingType: MappingType = .singleKey

    // MARK: - Key press fields
    var keyCode: CGKeyCode?
    var modifiers = ModifierFlags()
    var scrollActionSettings: ScrollActionSettings?

    // MARK: - Macro / Script
    var selectedMacroId: UUID?
    var selectedScriptId: UUID?

    // MARK: - MIDI Control Change
    var midiControlChange = MIDIControlChange()

    // MARK: - System command
    var systemCommandCategory: SystemCommandCategory = .shell
	var profileCommand = ProfileCommandSelection()
    var appBundleIdentifier: String = ""
    var appNewWindow: Bool = false
	var shortcutName: String = ""
    var shellCommandText: String = ""
    var shellRunInTerminal: Bool = true
    var linkURL: String = ""
	var ouraRingCommandOption: OuraRingSystemCommandOption = .centerRing

    // Webhook (primary-only, but kept here for uniformity)
    var webhookURL: String = ""
    var webhookMethod: HTTPMethod = .POST
    var webhookBody: String = ""
    var webhookHeaders: [String: String] = [:]
    var newWebhookHeaderKey: String = ""
    var newWebhookHeaderValue: String = ""

    // Webhook response handling
    var webhookShowNotification: Bool = false
    var webhookMaxRetries: Int = 0
    var webhookRetryDelay: Double = 1.0
    var webhookOnSuccessCommand: String = ""
    var webhookOnErrorCommand: String = ""
    var webhookTimeout: Double = 10

    // OBS WebSocket (primary-only, but kept here for uniformity)
    var obsWebSocketURL: String = "ws://127.0.0.1:4455"
    var obsWebSocketPassword: String = ""
    var obsRequestType: String = ""
    var obsRequestData: String = ""

    // MARK: - Hint
    var hint: String = ""

    // MARK: - Haptic feedback
    var hapticStyle: HapticStyle?

    // MARK: - UI state
    var showingKeyboard: Bool = false
    var showingMouse: Bool = false
    var showingAppPicker: Bool = false
    var showingBookmarkPicker: Bool = false
    var showingMacroCreation: Bool = false
    var showingScriptCreation: Bool = false

    /// The mapping type picker used in the original code
    enum MappingType: Int {
        case singleKey = 0
        case macro = 1
        case systemCommand = 2
        case script = 3
		case midiControlChange = 4
    }

    // MARK: - Display helpers

    var mappingDisplayString: String {
        var parts: [String] = []
        if modifiers.command { parts.append(ModifierFlags.label(for: modifiers.commandSide) + "\u{2318}") }
        if modifiers.option { parts.append(ModifierFlags.label(for: modifiers.optionSide) + "\u{2325}") }
        if modifiers.shift { parts.append(ModifierFlags.label(for: modifiers.shiftSide) + "\u{21E7}") }
        if modifiers.control { parts.append(ModifierFlags.label(for: modifiers.controlSide) + "\u{2303}") }
        if let keyCode = keyCode {
            parts.append(KeyCodeMapping.displayName(for: keyCode))
        }
        return parts.isEmpty ? "None" : parts.joined(separator: " + ")
    }

    var isScrollAction: Bool {
		guard let keyCode else { return false }
		return KeyCodeMapping.isScrollAction(keyCode)
    }

    var savedScrollActionSettings: ScrollActionSettings? {
		isScrollAction ? (scrollActionSettings ?? ScrollActionSettings()) : nil
    }

    mutating func syncScrollActionSettingsForKeyCode() {
		if isScrollAction {
			if scrollActionSettings == nil {
				scrollActionSettings = ScrollActionSettings()
			}
		} else {
			scrollActionSettings = nil
		}
    }

    // MARK: - System command builders

    /// Builds a SystemCommand from the current state, or nil if invalid.
    /// For webhook/OBS, only valid when called on the primary variant.
    func buildSystemCommand() -> SystemCommand? {
        switch systemCommandCategory {
		case .shortcut:
			return shortcutName.isEmpty ? nil : .runShortcut(name: shortcutName)
		case .profile:
			return profileCommand.systemCommand
        case .shell:
            guard !shellCommandText.isEmpty else { return nil }
            return .shellCommand(command: shellCommandText, inTerminal: shellRunInTerminal)
        case .app:
            guard !appBundleIdentifier.isEmpty else { return nil }
            return .launchApp(bundleIdentifier: appBundleIdentifier, newWindow: appNewWindow)
        case .link:
            guard !linkURL.isEmpty else { return nil }
            return .openLink(url: linkURL)
		case .ring:
			return ouraRingCommandOption.systemCommand
        case .webhook:
            guard !webhookURL.isEmpty else { return nil }
            let headers = webhookHeaders.isEmpty ? nil : webhookHeaders
            let body = webhookBody.isEmpty ? nil : webhookBody
            let rh = HTTPResponseHandling(
                showNotification: webhookShowNotification,
                maxRetries: webhookMaxRetries,
                retryDelay: webhookRetryDelay,
                onSuccessCommand: webhookOnSuccessCommand.isEmpty ? nil : webhookOnSuccessCommand,
                onErrorCommand: webhookOnErrorCommand.isEmpty ? nil : webhookOnErrorCommand,
                timeout: webhookTimeout
            )
            return .httpRequest(url: webhookURL, method: webhookMethod, headers: headers, body: body, responseHandling: rh.hasConfiguration ? rh : nil)
        case .obs:
            guard !obsWebSocketURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            guard !obsRequestType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let password = obsWebSocketPassword.trimmingCharacters(in: .whitespacesAndNewlines)
            let requestData = obsRequestData.trimmingCharacters(in: .whitespacesAndNewlines)
            return .obsWebSocket(
                url: obsWebSocketURL,
                password: password.isEmpty ? nil : password,
                requestType: obsRequestType,
                requestData: requestData.isEmpty ? nil : requestData
            )
        }
    }

    // MARK: - Load from existing data

    /// Populates state from a system command
    mutating func loadSystemCommand(_ command: SystemCommand) {
        systemCommandCategory = command.category
        switch command {
		case .runShortcut(let name): shortcutName = name
		case .switchProfile, .navigateProfile, .toggleLayer:
			profileCommand.load(command)
        case .launchApp(let bundleId, let newWindow):
            appBundleIdentifier = bundleId
            appNewWindow = newWindow
        case .shellCommand(let cmd, let terminal):
            shellCommandText = cmd
            shellRunInTerminal = terminal
        case .openLink(let url):
            linkURL = url
		case .centerOuraRing, .toggleOuraMotion:
			ouraRingCommandOption = OuraRingSystemCommandOption(command: command)
        case .httpRequest(let url, let method, let headers, let body, let responseHandling):
            webhookURL = url
            webhookMethod = method
            webhookHeaders = headers ?? [:]
            webhookBody = body ?? ""
            if let rh = responseHandling {
                webhookShowNotification = rh.showNotification
                webhookMaxRetries = rh.maxRetries
                webhookRetryDelay = rh.retryDelay
                webhookOnSuccessCommand = rh.onSuccessCommand ?? ""
                webhookOnErrorCommand = rh.onErrorCommand ?? ""
                webhookTimeout = rh.timeout
            }
        case .obsWebSocket(let url, let password, let requestType, let requestData):
            obsWebSocketURL = url
            obsWebSocketPassword = password ?? ""
            self.obsRequestType = requestType
            self.obsRequestData = requestData ?? ""
        }
    }
}
