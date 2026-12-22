import Foundation
import AppKit

/// HTTP methods supported for webhook/HTTP request actions
enum HTTPMethod: String, Codable, CaseIterable, Identifiable {
    case GET
    case POST
    case PUT
    case DELETE
    case PATCH

    var id: String { rawValue }
}

/// Configuration for how HTTP response should be handled
struct HTTPResponseHandling: Codable, Equatable {
    /// Whether to show a macOS notification with the result
    var showNotification: Bool = false

    /// Maximum number of retries on failure (0 = no retries)
    var maxRetries: Int = 0

    /// Base delay in seconds for exponential backoff between retries
    var retryDelay: Double = 1.0

    /// Optional shell command to run on success (2xx response)
    var onSuccessCommand: String?

    /// Optional shell command to run on error (non-2xx or network error)
    var onErrorCommand: String?

    /// Request timeout in seconds
    var timeout: TimeInterval = Self.defaultTimeout

    /// Default timeout for HTTP requests (seconds)
    static let defaultTimeout: TimeInterval = 10

    /// Default instance with no response handling configured
    static let `default` = HTTPResponseHandling()

    /// Whether any response handling is configured beyond defaults
    var hasConfiguration: Bool {
        showNotification || maxRetries > 0 || onSuccessCommand != nil || onErrorCommand != nil || timeout != Self.defaultTimeout
    }

    // MARK: - Codable

    private enum CodingKeys: String, CodingKey {
        case showNotification, maxRetries, retryDelay
        case onSuccessCommand, onErrorCommand, timeout
    }

    init(
        showNotification: Bool = false,
        maxRetries: Int = 0,
        retryDelay: Double = 1.0,
        onSuccessCommand: String? = nil,
        onErrorCommand: String? = nil,
        timeout: TimeInterval = Self.defaultTimeout
    ) {
        self.showNotification = showNotification
        self.maxRetries = maxRetries
        self.retryDelay = retryDelay
        self.onSuccessCommand = onSuccessCommand
        self.onErrorCommand = onErrorCommand
        self.timeout = timeout
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showNotification = try container.decode(.showNotification, default: false)
        maxRetries = try container.decode(.maxRetries, default: 0)
        retryDelay = try container.decode(.retryDelay, default: 1.0)
        onSuccessCommand = try container.decodeIfPresent(String.self, forKey: .onSuccessCommand)
        onErrorCommand = try container.decodeIfPresent(String.self, forKey: .onErrorCommand)
        timeout = try container.decode(.timeout, default: Self.defaultTimeout)
    }
}

/// Categories for grouping system commands in the UI
enum SystemCommandCategory: String, CaseIterable, Identifiable {
	case profile = "Switch Profile"
    case shell = "Shell Command"
	case shortcut = "Run Shortcut"
    case app = "Launch App"
    case link = "Open Link"
	case ring = "Ring Control"
    case webhook = "Webhook"
    case obs = "OBS WebSocket"

    var id: String { rawValue }

	var displayName: String {
		switch self {
		case .profile: return String(localized: "Switch Profile")
		default: return rawValue
		}
	}

    /// Short label for use in segmented pickers where space is limited
    var shortLabel: String {
        switch self {
		case .profile: return String(localized: "Profile")
        case .shell: return "Shell"
		case .shortcut: return "Shortcut"
        case .app: return "App"
        case .link: return "Link"
		case .ring: return "Ring"
        case .webhook: return "Webhook"
        case .obs: return "OBS"
        }
    }
}

enum OuraRingSystemCommandOption: String, CaseIterable, Identifiable {
	case centerRing
	case toggleMouseControl

	var id: String { rawValue }

	var displayName: String {
		switch self {
		case .centerRing:
			return "Center Ring"
		case .toggleMouseControl:
			return "Toggle Ring Mouse Control"
		}
	}

	var helpText: String {
		switch self {
		case .centerRing:
			return "Recalibrates ring motion at the current finger angle."
		case .toggleMouseControl:
			return "Starts or stops Oura Ring motion output."
		}
	}

	var systemCommand: SystemCommand {
		switch self {
		case .centerRing:
			return .centerOuraRing
		case .toggleMouseControl:
			return .toggleOuraMotion
		}
	}

	init(command: SystemCommand) {
		switch command {
		case .toggleOuraMotion:
			self = .toggleMouseControl
		default:
			self = .centerRing
		}
	}
}

/// Relative profile destinations that do not depend on a stored profile UUID.
enum ProfileNavigationAction: String, Codable, CaseIterable, Identifiable {
	case lastUsed
	case next
	case previous

	/// A reserved, non-v4 UUID written alongside `profileNavigation`. Releases
	/// predating profile navigation preserve this ID when they decode and re-save
	/// the command, allowing newer releases to recover the original action.
	var legacyRoundTripProfileId: UUID {
		switch self {
		case .lastUsed:
			return UUID(uuidString: "434B4E41-5600-5000-8000-000000000001")!
		case .next:
			return UUID(uuidString: "434B4E41-5600-5000-8000-000000000002")!
		case .previous:
			return UUID(uuidString: "434B4E41-5600-5000-8000-000000000003")!
		}
	}

	init?(legacyRoundTripProfileId: UUID) {
		guard let action = Self.allCases.first(where: { $0.legacyRoundTripProfileId == legacyRoundTripProfileId }) else {
			return nil
		}
		self = action
	}

	var id: String { rawValue }

	var displayName: String {
		switch self {
		case .lastUsed: return String(localized: "Last Used Profile")
		case .next: return String(localized: "Next Profile")
		case .previous: return String(localized: "Previous Profile")
		}
	}

	var helpText: String {
		switch self {
		case .lastUsed:
			return String(localized: "Switches to the profile used immediately before this one. Assign it in both profiles to toggle between them.")
		case .next:
			return String(localized: "Switches to the next profile in sidebar order, wrapping at the end. Assign it in every profile to keep cycling.")
		case .previous:
			return String(localized: "Switches to the previous profile in sidebar order, wrapping at the beginning. Assign it in every profile to keep cycling.")
		}
	}
}

/// Represents a system-level command that can be triggered by a button or chord mapping
enum SystemCommand: Equatable {
	// Profile switching
	case switchProfile(profileId: UUID, profileName: String? = nil)
	case navigateProfile(ProfileNavigationAction)
	case toggleLayer(layerId: UUID, layerName: String? = nil)

	// Use a reserved missing-profile destination for older readers. They
	// must not reject the entire profile or switch to a layer UUID.
	private static let toggleLayerPlaceholder = UUID(uuidString: "434B4C41-5900-5000-8000-000000000001")!

    // App launching
    case launchApp(bundleIdentifier: String, newWindow: Bool = false)

    // Shell command execution
    case shellCommand(command: String, inTerminal: Bool)
	case runShortcut(name: String)

    // Open URL in default browser
    case openLink(url: String)

    // HTTP request / webhook
    case httpRequest(url: String, method: HTTPMethod = .POST, headers: [String: String]? = nil, body: String? = nil, responseHandling: HTTPResponseHandling? = nil)

    // OBS WebSocket request (generic requestType + optional requestData JSON)
    case obsWebSocket(url: String, password: String? = nil, requestType: String, requestData: String? = nil)

	// Oura Ring control commands
	case centerOuraRing
	case toggleOuraMotion

	/// Safe default for feedback that may stay visible in a shared window.
	/// The editor still uses displayName to distinguish configured actions.
	var redactedFeedback: String? {
		switch self {
		case .shellCommand: return String(localized: "Shell Command")
		case .httpRequest: return String(localized: "HTTP Request")
		case .openLink: return String(localized: "Open Link")
		case .obsWebSocket: return String(localized: "OBS Command")
		default: return nil
		}
	}

    /// Human-readable display name for the UI
    var displayName: String {
        switch self {
		case .runShortcut(let name): return "Run Shortcut: \(name)"
		case .switchProfile(_, let profileName):
			if let profileName, !profileName.isEmpty {
				return "Switch to \(profileName)"
			}
			return "Switch Profile"
		case .navigateProfile(let action):
			return action.displayName
		case .toggleLayer(_, let layerName):
			guard let layerName, !layerName.isEmpty else { return String(localized: "Toggle Layer") }
			return String(localized: "Toggle Layer") + " · " + layerName
        case .launchApp(let bundleId, let newWindow):
            let name: String
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                name = url.deletingPathExtension().lastPathComponent
            } else {
                name = bundleId
            }
            return newWindow ? "\(name) (New Window)" : name
        case .shellCommand(let command, _):
            if command.count > 30 {
                return String(command.prefix(30)) + "..."
            }
            return command
        case .openLink(let url):
            if url.count > 30 {
                return String(url.prefix(30)) + "..."
            }
            return url
        case .httpRequest(let url, let method, _, _, _):
            let display = "\(method.rawValue) \(url)"
            if display.count > 30 {
                return String(display.prefix(30)) + "..."
            }
            return display
        case .obsWebSocket(_, _, let requestType, _):
            let display = "OBS \(requestType)"
            if display.count > 30 {
                return String(display.prefix(30)) + "..."
            }
            return display
		case .centerOuraRing:
			return "Center Ring"
		case .toggleOuraMotion:
			return "Toggle Ring Mouse Control"
        }
    }

    /// Category for UI grouping
    var category: SystemCommandCategory {
        switch self {
		case .switchProfile, .navigateProfile, .toggleLayer: return .profile
        case .launchApp: return .app
        case .shellCommand: return .shell
		case .runShortcut: return .shortcut
        case .openLink: return .link
		case .centerOuraRing, .toggleOuraMotion: return .ring
        case .httpRequest: return .webhook
        case .obsWebSocket: return .obs
        }
    }
}

// MARK: - Codable

extension SystemCommand: Codable {
    private enum CommandType: String, Codable {
		case runShortcut
		case switchProfile, launchApp, shellCommand, openLink, httpRequest, obsWebSocket
		case centerOuraRing, toggleOuraMotion
    }

    private enum CodingKeys: String, CodingKey {
		case shortcutName
		case layerId, layerName
		case type, profileId, profileName, profileNavigation, bundleIdentifier, command, inTerminal, url, newWindow
        case method, headers, body, password, requestType, requestData
        case responseHandling
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(CommandType.self, forKey: .type)

        switch type {
		case .runShortcut:
			self = .runShortcut(name: try container.decode(String.self, forKey: .shortcutName))
		case .switchProfile:
			if let navigation: ProfileNavigationAction = try container.decodeLenient(.profileNavigation) {
				self = .navigateProfile(navigation)
				return
			}
			let profileId: UUID = try container.decode(.profileId, default: UUID())
			if profileId == Self.toggleLayerPlaceholder,
			   let id = try container.decodeIfPresent(UUID.self, forKey: .layerId) {
				self = .toggleLayer(layerId: id, layerName: try container.decodeIfPresent(String.self, forKey: .layerName))
				return
			}
			if let navigation = ProfileNavigationAction(legacyRoundTripProfileId: profileId) {
				self = .navigateProfile(navigation)
				return
			}
			let profileName = try container.decodeIfPresent(String.self, forKey: .profileName)
			self = .switchProfile(profileId: profileId, profileName: profileName)
        case .launchApp:
            let bundleId: String = try container.decode(.bundleIdentifier, default: "")
            let newWindow: Bool = try container.decode(.newWindow, default: false)
            self = .launchApp(bundleIdentifier: bundleId, newWindow: newWindow)
        case .shellCommand:
            let command: String = try container.decode(.command, default: "")
            let inTerminal: Bool = try container.decode(.inTerminal, default: false)
            self = .shellCommand(command: command, inTerminal: inTerminal)
        case .openLink:
            let url: String = try container.decode(.url, default: "")
            self = .openLink(url: url)
        case .httpRequest:
            let url: String = try container.decode(.url, default: "")
            let method: HTTPMethod = try container.decode(.method, default: .POST)
            let headers = try container.decodeIfPresent([String: String].self, forKey: .headers)
            let body = try container.decodeIfPresent(String.self, forKey: .body)
            let responseHandling = try container.decodeIfPresent(HTTPResponseHandling.self, forKey: .responseHandling)
            self = .httpRequest(url: url, method: method, headers: headers, body: body, responseHandling: responseHandling)
        case .obsWebSocket:
            let url: String = try container.decode(.url, default: "")
            let storedPassword = try container.decodeIfPresent(String.self, forKey: .password)
            // Resolve password: if it's a Keychain reference (UUID), fetch from Keychain.
            // If plaintext (legacy), use as-is — it will migrate to Keychain on next save.
            let password: String?
            if let stored = storedPassword, KeychainService.isKeychainReference(stored) {
                password = KeychainService.retrievePassword(key: stored)
            } else {
                password = storedPassword
            }
            let requestType: String = try container.decode(.requestType, default: "")
            let requestData = try container.decodeIfPresent(String.self, forKey: .requestData)
            self = .obsWebSocket(url: url, password: password, requestType: requestType, requestData: requestData)
		case .centerOuraRing:
			self = .centerOuraRing
		case .toggleOuraMotion:
			self = .toggleOuraMotion
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
		case .runShortcut(let name):
			try container.encode(CommandType.runShortcut, forKey: .type)
			try container.encode(name, forKey: .shortcutName)
		case .switchProfile(let profileId, let profileName):
			try container.encode(CommandType.switchProfile, forKey: .type)
			try container.encode(profileId, forKey: .profileId)
			try container.encodeIfPresent(profileName, forKey: .profileName)
		case .navigateProfile(let action):
			// Keep the existing discriminator and a reserved profile ID. Older
			// releases treat this as a harmless missing-profile switch and preserve
			// the ID if they re-save, so a newer release can recover the action.
			try container.encode(CommandType.switchProfile, forKey: .type)
			try container.encode(action.legacyRoundTripProfileId, forKey: .profileId)
			try container.encode(action, forKey: .profileNavigation)
		case .toggleLayer(let id, let name):
			try container.encode(CommandType.switchProfile, forKey: .type)
			try container.encode(Self.toggleLayerPlaceholder, forKey: .profileId)
			try container.encode(id, forKey: .layerId)
			try container.encodeIfPresent(name, forKey: .layerName)
        case .launchApp(let bundleId, let newWindow):
            try container.encode(CommandType.launchApp, forKey: .type)
            try container.encode(bundleId, forKey: .bundleIdentifier)
            try container.encode(newWindow, forKey: .newWindow)
        case .shellCommand(let command, let inTerminal):
            try container.encode(CommandType.shellCommand, forKey: .type)
            try container.encode(command, forKey: .command)
            try container.encode(inTerminal, forKey: .inTerminal)
        case .openLink(let url):
            try container.encode(CommandType.openLink, forKey: .type)
            try container.encode(url, forKey: .url)
        case .httpRequest(let url, let method, let headers, let body, let responseHandling):
            try container.encode(CommandType.httpRequest, forKey: .type)
            try container.encode(url, forKey: .url)
            try container.encode(method, forKey: .method)
            try container.encodeIfPresent(headers, forKey: .headers)
            try container.encodeIfPresent(body, forKey: .body)
            // Only persist responseHandling if it has non-default config
            if let rh = responseHandling, rh.hasConfiguration {
                try container.encode(rh, forKey: .responseHandling)
            }
        case .obsWebSocket(let url, let password, let requestType, let requestData):
            try container.encode(CommandType.obsWebSocket, forKey: .type)
            try container.encode(url, forKey: .url)
            // Store password in Keychain, write stable key reference to JSON
			if encoder.userInfo[.omitPrivateCredentials] as? Bool != true, let password = password, !password.isEmpty {
                let key = KeychainService.stableKey(for: "obs-websocket:\(url)")
                if KeychainService.storePassword(password, key: key) != nil {
                    try container.encode(key, forKey: .password)
                } else {
                    // Keychain store failed — fail securely, do not write plaintext to disk
                    NSLog("[SystemCommand] Keychain store failed, discarding OBS password for security")
                }
            }
            try container.encode(requestType, forKey: .requestType)
            try container.encodeIfPresent(requestData, forKey: .requestData)
		case .centerOuraRing:
			try container.encode(CommandType.centerOuraRing, forKey: .type)
		case .toggleOuraMotion:
			try container.encode(CommandType.toggleOuraMotion, forKey: .type)
        }
    }
}
