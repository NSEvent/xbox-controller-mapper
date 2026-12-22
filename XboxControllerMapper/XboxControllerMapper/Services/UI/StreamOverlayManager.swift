import SwiftUI
import AppKit

/// Background style for the stream overlay (for OBS chroma keying)
enum StreamOverlayBackground: String, CaseIterable {
    case semiTransparent = "Semi-Transparent"
    case chromaGreen = "Chroma Green"
    case chromaMagenta = "Chroma Magenta"
    case solid = "Solid Dark"

    var color: Color {
        switch self {
        case .semiTransparent: return .clear
        case .chromaGreen: return Color(red: 0, green: 1, blue: 0)
        case .chromaMagenta: return Color(red: 1, green: 0, blue: 1)
        case .solid: return Color(white: 0.1)
        }
    }
}

/// Manages the floating stream overlay NSPanel
@MainActor
class StreamOverlayManager {
    static let shared = StreamOverlayManager()

    /// Whether the stream overlay is enabled (stored in UserDefaults, defaults to false)
    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "streamOverlayEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "streamOverlayEnabled") }
    }

    /// Background style for OBS capture
    static var backgroundStyle: StreamOverlayBackground {
        get {
            let raw = UserDefaults.standard.string(forKey: "streamOverlayBackground") ?? ""
            return StreamOverlayBackground(rawValue: raw) ?? .semiTransparent
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "streamOverlayBackground") }
    }

    private var panel: NSPanel?
    private var hostingView: NSHostingView<StreamOverlayView>?

    /// Saved window positions per display (keyed by CGDirectDisplayID)
    private var savedPositions: [UInt32: NSPoint] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "streamOverlayPositions"),
                  let dict = try? JSONDecoder().decode([UInt32: [CGFloat]].self, from: data) else {
                return [:]
            }
			return dict.compactMapValues {
				guard $0.count == 2, $0[0].isFinite, $0[1].isFinite else { return nil }
				return NSPoint(x: $0[0], y: $0[1])
			}
        }
        set {
            let dict = newValue.mapValues { [$0.x, $0.y] }
            if let data = try? JSONEncoder().encode(dict) {
                UserDefaults.standard.set(data, forKey: "streamOverlayPositions")
            }
        }
    }

    private init() {}

	func show(controllerService: ControllerService, inputLogService: InputLogService, profileManager: ProfileManager) {
        if panel != nil { return } // Already showing

		if AppRuntime.screenshotVariant == nil { Self.isEnabled = true }
		let preferences = AppRuntime.screenshotVariant == nil
			? StreamOverlayPreferences(defaults: .standard) : StreamOverlayPreferences()

        let overlayView = StreamOverlayView(
			profileManager: profileManager,
            controllerService: controllerService,
			inputLogService: inputLogService,
			preferences: preferences
        )
        let hosting = NSHostingView(rootView: overlayView)
		hosting.sizingOptions = []
		let contentSize = preferences.size
        hosting.frame = NSRect(origin: .zero, size: contentSize)

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
		panel.level = preferences.alwaysOnTop ? .floating : .normal
		panel.alphaValue = preferences.opacity
        panel.ignoresMouseEvents = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.title = "ControllerKeys Overlay"
        panel.contentView = hosting

        if AppRuntime.screenshotVariant != nil {
            // Fixed, script-known position for captures (over the main
            // window's sidebar), independent of saved state and the
            // Accessibility API.
            let topLeft = AppRuntime.screenshotOverlayOrigin
            let frame = AppRuntime.appKitFrame(topLeftRect: CGRect(
                x: topLeft.x, y: topLeft.y,
                width: contentSize.width, height: contentSize.height
            ))
            panel.setFrameOrigin(frame.origin)
        } else if let screen = NSScreen.main {
            // Restore saved position for current display, or default top-right
            let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 ?? 0
			let screenFrame = screen.visibleFrame
			let defaultOrigin = CGPoint(x: screenFrame.maxX - contentSize.width - 20,
										y: screenFrame.maxY - contentSize.height - 20)
			let origin = savedPositions[displayID] ?? defaultOrigin
			let topLeft = CGPoint(x: origin.x, y: origin.y + contentSize.height)
			let target = preferences.frame(topLeft: topLeft, on: screenFrame)
			hosting.rootView.fit = target.width / contentSize.width
			panel.setFrame(target, display: false)
        }

        panel.orderFrontRegardless()

        self.panel = panel
        self.hostingView = hosting

        // Observe window moves to save position
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidMove(_:)),
            name: NSWindow.didMoveNotification,
            object: panel
        )
		NotificationCenter.default.addObserver(self, selector: #selector(screenChanged(_:)),
			name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

	@objc private func screenChanged(_ notification: Notification) {
		apply(StreamOverlayPreferences(defaults: .standard))
	}

	func apply(_ preferences: StreamOverlayPreferences) {
		guard AppRuntime.screenshotVariant == nil, let panel, let hostingView,
			  let screen = panel.screen ?? NSScreen.main else { return }
		let topLeft = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
		let target = preferences.frame(topLeft: topLeft, on: screen.visibleFrame)
		panel.level = preferences.alwaysOnTop ? .floating : .normal
		panel.alphaValue = preferences.opacity
		var content = hostingView.rootView
		content.preferences = preferences
		content.fit = target.width / preferences.size.width
		hostingView.rootView = content
		panel.setFrame(target, display: true)
		saveCurrentPosition()
	}

    func hide() {
		if AppRuntime.screenshotVariant == nil { Self.isEnabled = false }
		NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        saveCurrentPosition()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didMoveNotification, object: panel)
        panel?.orderOut(nil)
        panel = nil
        hostingView = nil
    }

	func toggle(controllerService: ControllerService, inputLogService: InputLogService, profileManager: ProfileManager) {
        if panel != nil {
            hide()
        } else {
			show(controllerService: controllerService, inputLogService: inputLogService, profileManager: profileManager)
        }
    }

    @objc private func windowDidMove(_ notification: Notification) {
        saveCurrentPosition()
    }

    private func saveCurrentPosition() {
        // Don't let the scripted placement clobber the user's saved spot
        guard AppRuntime.screenshotVariant == nil else { return }
        guard let panel = panel, let screen = panel.screen ?? NSScreen.main else { return }
        let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 ?? 0
        var positions = savedPositions
		let frame = panel.frame
		positions[displayID] = CGPoint(
			x: min(screen.visibleFrame.maxX - frame.width, max(screen.visibleFrame.minX, frame.minX)),
			y: min(screen.visibleFrame.maxY - frame.height, max(screen.visibleFrame.minY, frame.minY))
		)
        savedPositions = positions
    }
}
