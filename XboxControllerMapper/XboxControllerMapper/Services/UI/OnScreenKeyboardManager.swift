import SwiftUI
import AppKit
import Combine

/// Represents a highlighted item in the on-screen keyboard navigation
enum KeyboardNavigationItem: Hashable {
    /// Keyboard key identified by row and column (not key code, to handle duplicates like left/right shift)
    case keyPosition(row: Int, column: Int)
    case appBarItem(UUID)
    case websiteLink(UUID)
    case quickText(UUID)
}

/// Manages the floating on-screen keyboard window
@MainActor
class OnScreenKeyboardManager: ObservableObject {
    static let shared = OnScreenKeyboardManager()
    private static let cursorHiddenDefaultsKey = Config.onScreenKeyboardCursorHiddenDefaultsKey

    @Published private(set) var isVisible = false
    @Published private(set) var typingBuffer: String = ""

    // MARK: - D-Pad Navigation State
    @Published var navigationModeActive = false
    @Published var highlightedItem: KeyboardNavigationItem?
    @Published var controllerPressedItem: KeyboardNavigationItem?

    /// Last item hovered by mouse - used as starting position when entering D-pad navigation
    var lastMouseHoveredItem: KeyboardNavigationItem?

    /// Convenience accessor for highlighted key code (looks up from position)
    var highlightedKeyCode: CGKeyCode? {
        if case .keyPosition(let row, let column) = highlightedItem {
            // Check if this is a navigation column key (column >= 100)
            if column >= 100 {
                let navIndex = column - 100
                let navColumn = KeyboardNavigationMap.navigationColumn
                if navIndex >= 0 && navIndex < navColumn.count {
                    return navColumn[navIndex].keyCode
                }
                return nil
            }

            let keyboardRows = getKeyboardRows()
            if row >= 0 && row < keyboardRows.count {
                let keyRow = keyboardRows[row]
                if column >= 0 && column < keyRow.count {
                    return keyRow[column].keyCode
                }
            }
        }
        return nil
    }

    /// Get the highlighted keyboard position (row, column) if a keyboard key is highlighted
    var highlightedKeyPosition: (row: Int, column: Int)? {
        if case .keyPosition(let row, let column) = highlightedItem {
            return (row, column)
        }
        return nil
    }

    /// Convenience accessor for highlighted app bar item ID
    var highlightedAppBarItemId: UUID? {
        if case .appBarItem(let id) = highlightedItem {
            return id
        }
        return nil
    }

    /// Convenience accessor for highlighted website link ID
    var highlightedWebsiteLinkId: UUID? {
        if case .websiteLink(let id) = highlightedItem {
            return id
        }
        return nil
    }

    /// Convenience accessor for highlighted quick text ID
    var highlightedQuickTextId: UUID? {
        if case .quickText(let id) = highlightedItem {
            return id
        }
        return nil
    }

    /// Check if a specific keyboard row/column position is highlighted
    /// Used by the view for keys with duplicate key codes (e.g., left/right shift)
    func isKeyboardPositionHighlighted(keyboardRow: Int, column: Int) -> Bool {
        guard case .keyPosition(let row, let col) = highlightedItem else { return false }
        return row == keyboardRow && col == column
    }

    // MARK: - Mouse Hover Tracking

    /// Set the last mouse-hovered keyboard key by position
    func setMouseHoveredKeyPosition(row: Int, column: Int) {
        lastMouseHoveredItem = .keyPosition(row: row, column: column)
    }

    /// Set the last mouse-hovered keyboard key by key code (finds position in navigation map)
    func setMouseHoveredKey(_ keyCode: CGKeyCode?) {
        guard let keyCode = keyCode else {
            // Don't clear - keep last position for D-pad to start from
            return
        }
        // Find the position of this key code in the keyboard rows
        let keyboardRows = getKeyboardRows()
        for (rowIndex, row) in keyboardRows.enumerated() {
            for (colIndex, position) in row.enumerated() {
                if position.keyCode == keyCode {
                    lastMouseHoveredItem = .keyPosition(row: rowIndex, column: colIndex)
                    return
                }
            }
        }
    }

    /// Set the last mouse-hovered app bar item
    func setMouseHoveredAppBarItem(_ id: UUID?) {
        guard let id = id else { return }
        lastMouseHoveredItem = .appBarItem(id)
    }

    /// Set the last mouse-hovered website link
    func setMouseHoveredWebsiteLink(_ id: UUID?) {
        guard let id = id else { return }
        lastMouseHoveredItem = .websiteLink(id)
    }

    /// Set the last mouse-hovered quick text
    func setMouseHoveredQuickText(_ id: UUID?) {
        guard let id = id else { return }
        lastMouseHoveredItem = .quickText(id)
    }

    private var cursorHidden = false
    private var mouseMovementMonitor: Any?
    private var localMouseMovementMonitor: Any?

    // MARK: - Thread-Safe State Accessors
    /// Lock for thread-safe access to state from non-main threads
    private nonisolated(unsafe) let stateLock = NSLock()
    private nonisolated(unsafe) var _threadSafeIsVisible = false
    private nonisolated(unsafe) var _threadSafeNavigationModeActive = false
    private nonisolated(unsafe) var _threadSafeHighlightedItem: KeyboardNavigationItem?
    /// Keyboard overlay frame in SwiftUI window coords (y-down from window top)
    private nonisolated(unsafe) var _overlayFrameInWindow: CGRect = .zero
    /// Panel frame in Cocoa screen coords (y-up from screen bottom)
    private nonisolated(unsafe) var _panelFrame: CGRect = .zero
    /// Swipe prediction bar frame in SwiftUI window coords, or .zero while it is hidden
    private nonisolated(unsafe) var _predictionBarFrameInWindow: CGRect = .zero
    /// Cached result of threadSafeLetterAreaScreenRect computation
    private nonisolated(unsafe) var _cachedLetterAreaScreenRect: CGRect = .zero
    /// Whether the cached letter area rect needs recomputation
    private nonisolated(unsafe) var _letterAreaCacheDirty: Bool = true

    /// Thread-safe accessor for keyboard visibility (can be called from any thread)
    nonisolated var threadSafeIsVisible: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _threadSafeIsVisible
    }

    /// Thread-safe accessor for navigation mode (can be called from any thread)
    nonisolated var threadSafeNavigationModeActive: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _threadSafeNavigationModeActive
    }

    /// Thread-safe accessor for highlighted item (can be called from any thread)
    nonisolated var threadSafeHighlightedItem: KeyboardNavigationItem? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _threadSafeHighlightedItem
    }

    /// Single-lock snapshot of visibility and letter area rect (Cocoa screen coordinates).
    /// Use from the 120Hz polling loop instead of reading `threadSafeIsVisible` and
    /// `threadSafeLetterAreaScreenRect` separately to halve the lock acquisitions per tick.
    nonisolated func keyboardUISnapshot() -> (visible: Bool, letterArea: CGRect) {
        stateLock.lock()
        let visible = _threadSafeIsVisible
        if !_letterAreaCacheDirty {
            let cached = _cachedLetterAreaScreenRect
            stateLock.unlock()
            return (visible, cached)
        }
        let overlayFrame = _overlayFrameInWindow
        let panelFrame = _panelFrame
        stateLock.unlock()

        guard overlayFrame.width > 0, panelFrame.width > 0 else {
            return (visible, .zero)
        }

        let letterArea = Self.computeLetterAreaInOverlay(overlaySize: overlayFrame.size)
        let letterInWindowX = overlayFrame.origin.x + letterArea.origin.x
        let letterInWindowY = overlayFrame.origin.y + letterArea.origin.y

        let result = CGRect(
            x: panelFrame.origin.x + letterInWindowX,
            y: panelFrame.origin.y + panelFrame.height - letterInWindowY - letterArea.height,
            width: letterArea.width,
            height: letterArea.height
        )

        stateLock.lock()
        _cachedLetterAreaScreenRect = result
        _letterAreaCacheDirty = false
        stateLock.unlock()

        return (visible, result)
    }

    /// Thread-safe letter area rect in Cocoa screen coordinates (y-up from screen bottom).
    /// Returns .zero if not yet computed. Caches the result and only recomputes when
    /// the overlay frame or panel frame changes.
    nonisolated var threadSafeLetterAreaScreenRect: CGRect {
        stateLock.lock()
        if !_letterAreaCacheDirty {
            let cached = _cachedLetterAreaScreenRect
            stateLock.unlock()
            return cached
        }
        let overlayFrame = _overlayFrameInWindow
        let panelFrame = _panelFrame
        stateLock.unlock()

        guard overlayFrame.width > 0, panelFrame.width > 0 else { return .zero }

        let letterArea = Self.computeLetterAreaInOverlay(overlaySize: overlayFrame.size)

        // Letter area in SwiftUI window coords (y-down from window top)
        let letterInWindowX = overlayFrame.origin.x + letterArea.origin.x
        let letterInWindowY = overlayFrame.origin.y + letterArea.origin.y

        // Convert to Cocoa screen coords (y-up from screen bottom)
        let result = CGRect(
            x: panelFrame.origin.x + letterInWindowX,
            y: panelFrame.origin.y + panelFrame.height - letterInWindowY - letterArea.height,
            width: letterArea.width,
            height: letterArea.height
        )

        stateLock.lock()
        _cachedLetterAreaScreenRect = result
        _letterAreaCacheDirty = false
        stateLock.unlock()

        return result
    }

    /// Called from SwiftUI when the keyboard overlay HStack frame changes
    func updateKeyboardOverlayFrame(_ frameInWindow: CGRect) {
        stateLock.lock()
        _overlayFrameInWindow = frameInWindow
        _panelFrame = panel?.frame ?? .zero
        _letterAreaCacheDirty = true
        stateLock.unlock()
    }

    /// Called from SwiftUI when the swipe prediction bar appears, moves or disappears
    func updatePredictionBarFrame(_ frameInWindow: CGRect) {
        stateLock.lock()
        _predictionBarFrameInWindow = frameInWindow
        stateLock.unlock()
    }

    /// Whether a point in Cocoa screen coordinates is over the visible swipe prediction bar.
    /// Clicks there choose a word instead of starting a new swipe.
    nonisolated func isOverPredictionBar(_ point: CGPoint) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        let bar = _predictionBarFrameInWindow
        guard bar.width > 0, _panelFrame.width > 0 else { return false }
        return CGRect(
            x: _panelFrame.origin.x + bar.origin.x,
            y: _panelFrame.maxY - bar.maxY,
            width: bar.width,
            height: bar.height
        ).contains(point)
    }

    /// Compute the letter area rect within the keyboard overlay (same logic as SwipeTrailView)
    nonisolated private static func computeLetterAreaInOverlay(overlaySize size: CGSize) -> CGRect {
        let keyWidth: CGFloat = 68
        let keyHeight: CGFloat = 60
        let keySpacing: CGFloat = 8
        let keyStep: CGFloat = keyWidth + keySpacing  // 76
        let tabWidth: CGFloat = 95

        let rowStep = keyHeight + keySpacing
        let totalVStackHeight = 5 * keyHeight + 4 * keySpacing

        let letterTopPixel = rowStep
        let letterHeightPixel = 3 * keyHeight + 2 * keySpacing

        let qwertyLeading = tabWidth + keySpacing
        let minCenterX = qwertyLeading + keyWidth / 2.0
        let maxCenterX = qwertyLeading + 9 * keyStep + keyWidth / 2.0
        let letterLeftPixel = minCenterX - keyWidth / 2.0
        let letterRightPixel = maxCenterX + keyWidth / 2.0
        let letterWidthPixel = letterRightPixel - letterLeftPixel

        let mainKeyboardWidth = tabWidth + 10 * keyStep + keyStep + keyStep + tabWidth + keySpacing
        let navColumnWidth = keyWidth + keySpacing * 2
        let totalEstWidth = mainKeyboardWidth + navColumnWidth

        let scaleX = size.width / totalEstWidth
        let scaleY = size.height / totalVStackHeight

        return CGRect(
            x: letterLeftPixel * scaleX,
            y: letterTopPixel * scaleY,
            width: letterWidthPixel * scaleX,
            height: letterHeightPixel * scaleY
        )
    }

    /// Update thread-safe visibility state (call from main thread)
    private func updateThreadSafeState() {
        stateLock.lock()
        _threadSafeIsVisible = isVisible
        _threadSafeNavigationModeActive = navigationModeActive
        _threadSafeHighlightedItem = highlightedItem
        stateLock.unlock()
    }

    /// Synchronously update thread-safe highlighted item and trigger main thread update
    private func setHighlightedItemSync(_ item: KeyboardNavigationItem?) {
        stateLock.lock()
        _threadSafeHighlightedItem = item
        _threadSafeNavigationModeActive = true
        stateLock.unlock()

        // Update @Published on main thread for SwiftUI
        highlightedItem = item
        if !navigationModeActive {
            navigationModeActive = true
        }
    }

    private var panel: NSPanel?
    private var bufferPanel: NSPanel?
    private var bufferHostingView: NSHostingView<TypingBufferView>?
    private var panelMovedObserver: NSObjectProtocol?
    private var inputSimulator: InputSimulatorProtocol?
    private var usageStatsService: UsageStatsService?

    private var quickTexts: [QuickText] = []
    private var defaultTerminalApp: String = "Terminal"
    private var typingDelay: Double = 0.03
    private var appBarItems: [AppBarItem] = []
    private var websiteLinks: [WebsiteLink] = []
    private var showExtendedFunctionKeys: Bool = false
    /// Bottom row index in the keyboard grid (for arrow key special handling)
    private var bottomRowIndex: Int { showExtendedFunctionKeys ? 7 : 6 }
    private(set) var activateAllWindows: Bool = true
    private var hapticHandler: (() -> Void)?
    private var cancellables = Set<AnyCancellable>()
    private var swipeTypingCancellable: AnyCancellable?
    /// The word typed for the swipe whose predictions are showing, so an alternative can replace it
    private var insertedSwipeWord: (word: String, typedText: String, appPID: pid_t?)?

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var toggleShortcutKeyCode: UInt16?
    private var toggleShortcutModifiers: ModifierFlags = ModifierFlags()
    /// Saved keyboard positions per screen (session-only, keyed by display ID)
    private var savedPositions: [CGDirectDisplayID: NSPoint] = [:]
    /// Display ID the panel was last created/sized for
    private var panelCreatedForDisplayID: CGDirectDisplayID?

    // MARK: - Navigation Grid Cache
    /// Cached navigation grid to avoid rebuilding on every D-pad press
    private var cachedNavigationGrid: [[KeyboardNavigationItem]]?
    private var cachedKeyboardStartRow: Int = 0
    /// Cached keyboard rows from KeyboardNavigationMap
    private var cachedKeyboardRows: [[KeyboardNavigationMap.KeyPosition]]?
    /// Invalidate cache when content changes
    private var navigationGridNeedsRebuild = true
    /// Dedicated serial queue for character-by-character typing so Thread.sleep
    /// does not block shared GCD worker threads.
    private nonisolated(unsafe) let typingQueue = DispatchQueue(label: "com.controllerkeys.typing", qos: .userInitiated)

    private init() {
		repairPersistedCursorHideIfNeeded()
    }

    /// Sets the input simulator to use for sending key presses
    func setInputSimulator(_ simulator: InputSimulatorProtocol) {
        self.inputSimulator = simulator
    }

    /// Sets the usage stats service for recording actions
    func setUsageStatsService(_ service: UsageStatsService) {
        self.usageStatsService = service
    }

    /// Sets a haptic callback for on-screen keyboard actions
    func setHapticHandler(_ handler: (() -> Void)?) {
        self.hapticHandler = handler
    }

    /// Configures the global keyboard shortcut for toggling the on-screen keyboard
    func setToggleShortcut(keyCode: UInt16?, modifiers: ModifierFlags) {
        self.toggleShortcutKeyCode = keyCode
        self.toggleShortcutModifiers = modifiers
        updateGlobalMonitor()
    }

    private func updateGlobalMonitor() {
        // Remove existing monitors
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }

        // Only set up monitors if a shortcut is configured
        guard let shortcutKeyCode = toggleShortcutKeyCode else { return }
        guard AXIsProcessTrusted() else { return }

        let expectedMods = toggleShortcutModifiers

        // Global monitor for when other apps are focused
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == shortcutKeyCode else { return }
            let eventMods = ModifierFlags(
                command: event.modifierFlags.contains(.command),
                option: event.modifierFlags.contains(.option),
                shift: event.modifierFlags.contains(.shift),
                control: event.modifierFlags.contains(.control)
            )
            guard eventMods == expectedMods else { return }
            DispatchQueue.main.async {
                self?.toggle()
            }
        }

        // Local monitor for when this app is focused
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == shortcutKeyCode else { return event }
            let eventMods = ModifierFlags(
                command: event.modifierFlags.contains(.command),
                option: event.modifierFlags.contains(.option),
                shift: event.modifierFlags.contains(.shift),
                control: event.modifierFlags.contains(.control)
            )
            guard eventMods == expectedMods else { return event }
            DispatchQueue.main.async {
                self?.toggle()
            }
            return nil // Consume the event
        }
    }

    /// Updates the quick texts, app bar items, and website links to display on the keyboard
    func setQuickTexts(_ texts: [QuickText], defaultTerminal: String, typingDelay: Double = 0.03, appBarItems: [AppBarItem] = [], websiteLinks: [WebsiteLink] = [], showExtendedFunctionKeys: Bool = false, activateAllWindows: Bool = true) {
        let changed = self.quickTexts != texts || self.defaultTerminalApp != defaultTerminal || self.appBarItems != appBarItems || self.websiteLinks != websiteLinks || self.showExtendedFunctionKeys != showExtendedFunctionKeys
        self.activateAllWindows = activateAllWindows
        self.quickTexts = texts
        self.defaultTerminalApp = defaultTerminal
        self.typingDelay = typingDelay
        self.appBarItems = appBarItems
        self.websiteLinks = websiteLinks
        self.showExtendedFunctionKeys = showExtendedFunctionKeys

        // Invalidate navigation grid cache when content changes
        if changed {
            invalidateNavigationGridCache()
        }

        // Recreate panel if content changed
        if changed && panel != nil {
            let wasVisible = isVisible
            let oldFrame = panel?.frame
            panel?.orderOut(nil)
            panel = nil

            if wasVisible {
                createPanel()
                if let frame = oldFrame {
                    panel?.setFrameOrigin(frame.origin)
                }
                panel?.orderFrontRegardless()
                positionBufferPanel()
            }
        }
    }

    /// Shows the on-screen keyboard window on the screen where the mouse currently is
    func show() {
        // Check if we need to recreate the panel for a different screen size
        let mouseLocation = NSEvent.mouseLocation
        let currentScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.main
        let currentDisplayID = currentScreen?.displayID

        if panel != nil, let currentDisplayID = currentDisplayID,
           currentDisplayID != panelCreatedForDisplayID {
            // Screen changed - recreate panel to handle different resolutions
            panel?.orderOut(nil)
            panel = nil
        }

        if panel == nil {
            createPanel()
        }
        // Position on the screen where the mouse is
        if let panel = panel {
            if let screen = currentScreen {
                let displayID = screen.displayID
                if let savedPosition = savedPositions[displayID] {
                    // Restore saved position for this screen
                    panel.setFrameOrigin(savedPosition)
                } else {
                    // Default: center horizontally, near bottom
                    let screenFrame = screen.visibleFrame
                    let panelSize = panel.frame.size
                    let x = screenFrame.midX - panelSize.width / 2
                    let y = screenFrame.minY + max(100, 20) // Use 100 if it fits, 20 minimum
                    panel.setFrameOrigin(NSPoint(x: x, y: y))
                }
            }
        }
        panel?.orderFrontRegardless()
        isVisible = true
        updateThreadSafeState()
    }

    private func createPanel() {
        let keyboardView = OnScreenKeyboardView(
            onKeyPress: { [weak self] keyCode, modifiers in
                self?.handleKeyPress(keyCode: keyCode, modifiers: modifiers)
                self?.hapticHandler?()
            },
            onQuickText: { [weak self] quickText in
                self?.handleQuickText(quickText)
                self?.hapticHandler?()
            },
            onAppActivate: { [weak self] bundleIdentifier in
                self?.activateApp(bundleIdentifier: bundleIdentifier)
                self?.hapticHandler?()
            },
            onWebsiteLinkOpen: { [weak self] url in
                self?.openWebsiteLink(url: url)
                self?.hapticHandler?()
            },
            quickTexts: quickTexts,
            appBarItems: appBarItems,
            websiteLinks: websiteLinks,
            showExtendedFunctionKeys: showExtendedFunctionKeys
        )

        // Measure the natural size of the keyboard, then check if scaling is needed
        let mouseLocation = NSEvent.mouseLocation
        let currentScreen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) }) ?? NSScreen.main

        // First, measure natural size with an unscaled hosting view
        let measureView = NSHostingView(rootView: keyboardView)
        measureView.setFrameSize(measureView.fittingSize)
        let naturalSize = measureView.fittingSize

        let screenVisibleFrame = currentScreen?.visibleFrame ?? .zero
        let scale = Self.scaleToFit(keyboardSize: naturalSize, screenVisibleFrame: screenVisibleFrame)

        // Create the actual hosting view with SwiftUI scaleEffect applied
        let finalView: AnyView
        if scale < 1.0 {
            finalView = AnyView(
                keyboardView
                    .scaleEffect(scale)
                    .frame(width: naturalSize.width * scale, height: naturalSize.height * scale)
            )
        } else {
            finalView = AnyView(keyboardView)
        }

        let hostingView = NSHostingView(rootView: finalView)
        hostingView.setFrameSize(hostingView.fittingSize)
        let panelSize = hostingView.fittingSize

        // Use NSPanel with nonactivatingPanel to avoid stealing focus
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.contentView = hostingView
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false  // Keep visible when app loses focus
        panel.becomesKeyOnlyIfNeeded = true

        // Center panel on the screen where the mouse cursor currently is
        if let screen = currentScreen {
            let screenFrame = screen.visibleFrame
            let x = screenFrame.midX - panelSize.width / 2
            // Use smaller bottom offset when keyboard was scaled to fit
            let y = screenFrame.minY + (scale < 1.0 ? Self.screenMargin : 100)
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.orderFrontRegardless()
        self.panel = panel
        self.panelCreatedForDisplayID = currentScreen?.displayID

        SwipeTypingEngine.shared.onWordRecognized = { [weak self] word, needsSpace in
            self?.typeSwipedWord(word, needsSpace: needsSpace)
        }

        // Disable window dragging while swipe mode is active
        swipeTypingCancellable = SwipeTypingEngine.shared.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak panel] swipeState in
                panel?.isMovableByWindowBackground = (swipeState == .idle)
            }

        // Observe keyboard panel movement to reposition buffer panel
        if let observer = panelMovedObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        panelMovedObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            self?.positionBufferPanel()
            // Update cached panel frame for letter area screen rect calculation
            guard let self = self else { return }
            self.stateLock.lock()
            self._panelFrame = self.panel?.frame ?? .zero
            self._letterAreaCacheDirty = true
            self.stateLock.unlock()
        }
    }

    private func recreatePanel() {
        let wasVisible = isVisible
        let oldFrame = panel?.frame
        panel?.orderOut(nil)
        panel = nil

        if wasVisible {
            createPanel()
            if let frame = oldFrame {
                panel?.setFrameOrigin(frame.origin)
            }
            panel?.orderFrontRegardless()
            positionBufferPanel()
        }
    }

    /// Hides the on-screen keyboard window
    func hide() {
        // Exit navigation mode first
        exitNavigationMode()

        insertedSwipeWord = nil

        // Clear typing buffer
        typingBuffer = ""
        bufferPanel?.orderOut(nil)

        // Save position for the screen the panel is currently on
        if let panel = panel, let screen = panel.screen ?? NSScreen.main {
            let displayID = screen.displayID
            savedPositions[displayID] = panel.frame.origin
        }
        panel?.orderOut(nil)
        isVisible = false
        updateThreadSafeState()
    }

    // MARK: - D-Pad Navigation

    /// Number of items per row in app bar and website sections
    private let itemsPerRow = 12

    /// Handle D-pad navigation input
    func handleDPadNavigation(_ direction: ControllerButton) {
        // Enter navigation mode if not already active
        if !navigationModeActive {
            enterNavigationMode()
        }

        let previousItem = highlightedItem

        // Disable animations for faster highlight updates
        var transaction = Transaction()
        transaction.disablesAnimations = true

        withTransaction(transaction) {
            // Navigate based on current item type and direction
            switch direction {
            case .dpadUp:
                navigateUp()
            case .dpadDown:
                navigateDown()
            case .dpadLeft:
                navigateLeft()
            case .dpadRight:
                navigateRight()
            default:
                return
            }
        }

        // Update thread-safe state immediately
        updateThreadSafeState()

        // Play haptic feedback if item changed
        if highlightedItem != previousItem {
            hapticHandler?()
        }
    }

    /// Activate the currently highlighted item
    func activateHighlightedItem() {
        guard navigationModeActive, let item = highlightedItem else { return }

        // Visual press feedback (matches mouse click behavior)
        controllerPressedItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            if self?.controllerPressedItem == item {
                self?.controllerPressedItem = nil
            }
        }

        switch item {
        case .keyPosition(let row, let column):
            // Check if this is a navigation column key (column >= 100)
            if column >= 100 {
                let navIndex = column - 100
                let navColumn = KeyboardNavigationMap.navigationColumn
                if navIndex >= 0 && navIndex < navColumn.count {
                    let keyCode = navColumn[navIndex].keyCode
                    handleKeyPress(keyCode: keyCode, modifiers: ModifierFlags())
                }
            } else {
                // Look up the key code from the position
                let keyboardRows = getKeyboardRows()
                if row >= 0 && row < keyboardRows.count {
                    let keyRow = keyboardRows[row]
                    if column >= 0 && column < keyRow.count {
                        let keyCode = keyRow[column].keyCode
                        handleKeyPress(keyCode: keyCode, modifiers: ModifierFlags())
                    }
                }
            }
        case .appBarItem(let id):
            if let appItem = appBarItems.first(where: { $0.id == id }) {
                activateApp(bundleIdentifier: appItem.bundleIdentifier)
            }
        case .websiteLink(let id):
            if let link = websiteLinks.first(where: { $0.id == id }) {
                openWebsiteLink(url: link.url)
            }
        case .quickText(let id):
            if let quickText = quickTexts.first(where: { $0.id == id }) {
                handleQuickText(quickText)
            }
        }
        hapticHandler?()
    }

    /// Legacy method for backward compatibility
    func activateHighlightedKey() {
        activateHighlightedItem()
    }

    /// Enter navigation mode - hide cursor and start mouse monitor
    private func enterNavigationMode() {
        guard !navigationModeActive else { return }
        navigationModeActive = true
        updateThreadSafeState()

        // Set initial highlighted item - use last mouse hovered position if available
        if highlightedItem == nil {
            if let lastHovered = lastMouseHoveredItem {
                highlightedItem = lastHovered
            } else {
                highlightedItem = getDefaultItem()
            }
        }

        // Hide cursor
        if !cursorHidden {
            NSCursor.hide()
            cursorHidden = true
			UserDefaults.standard.set(true, forKey: Self.cursorHiddenDefaultsKey)
        }

        // Start monitoring mouse movement to exit navigation mode
        startMouseMovementMonitor()
    }

    /// Exit navigation mode - show cursor and clear highlight
    @discardableResult
    func exitNavigationMode() -> Bool {
		let wasNavigationModeActive = navigationModeActive
        navigationModeActive = false
        highlightedItem = nil
        updateThreadSafeState()

        // Show cursor if it was hidden
		var revealedCursor = false
        if cursorHidden {
            NSCursor.unhide()
            cursorHidden = false
			revealedCursor = true
			UserDefaults.standard.removeObject(forKey: Self.cursorHiddenDefaultsKey)
        }

        // Stop mouse movement monitor
		if wasNavigationModeActive {
			stopMouseMovementMonitor()
		}
		return revealedCursor
    }

    /// Remote mouse movement is synthetic, so it may not wake macOS' cursor after
    /// keyboard/controller-only idle. Make the real cursor visible before posting
    /// remote mouse events.
    func restoreCursorVisibilityForRemotePointer(repairPotentialStaleHide: Bool = true) {
		let revealedNavigationCursor = exitNavigationMode()
		NSCursor.setHiddenUntilMouseMoves(false)
		_ = CGDisplayShowCursor(CGMainDisplayID())
		let repairedPersistedHide = repairPersistedCursorHideIfNeeded()

		if !revealedNavigationCursor, !repairedPersistedHide, repairPotentialStaleHide {
			repairPotentiallyUnbalancedCursorHide()
		}
    }

    @discardableResult
    private func repairPersistedCursorHideIfNeeded() -> Bool {
		guard UserDefaults.standard.bool(forKey: Self.cursorHiddenDefaultsKey) else { return false }
		NSCursor.unhide()
		UserDefaults.standard.removeObject(forKey: Self.cursorHiddenDefaultsKey)
		cursorHidden = false
		return true
    }

    private func repairPotentiallyUnbalancedCursorHide() {
		NSCursor.unhide()
    }

    // MARK: - Navigation Helpers

    /// Invalidate the navigation grid cache (call when content changes)
    private func invalidateNavigationGridCache() {
        cachedNavigationGrid = nil
        cachedKeyboardRows = nil
        navigationGridNeedsRebuild = true
    }

    /// Get cached keyboard rows
    private func getKeyboardRows() -> [[KeyboardNavigationMap.KeyPosition]] {
        if let cached = cachedKeyboardRows, !navigationGridNeedsRebuild {
            return cached
        }
        let rows = KeyboardNavigationMap.allRows(includeExtendedFunctions: showExtendedFunctionKeys)
        cachedKeyboardRows = rows
        return rows
    }

    /// Get the navigation grid (uses cache if available)
    private func getNavigationGrid() -> (grid: [[KeyboardNavigationItem]], keyboardStartRow: Int) {
        if let cached = cachedNavigationGrid, !navigationGridNeedsRebuild {
            return (cached, cachedKeyboardStartRow)
        }

        let result = buildNavigationGridInternal()
        cachedNavigationGrid = result.grid
        cachedKeyboardStartRow = result.keyboardStartRow
        navigationGridNeedsRebuild = false
        return result
    }

    /// Build the navigation grid representing all rows in visual order
    /// Returns the grid and the starting row index for keyboard keys
    private func buildNavigationGridInternal() -> (grid: [[KeyboardNavigationItem]], keyboardStartRow: Int) {
        var grid: [[KeyboardNavigationItem]] = []

        // Website links rows (top)
        if !websiteLinks.isEmpty {
            let rows = websiteLinks.chunked(into: itemsPerRow)
            for row in rows {
                grid.append(row.map { .websiteLink($0.id) })
            }
        }

        // App bar rows
        if !appBarItems.isEmpty {
            let rows = appBarItems.chunked(into: itemsPerRow)
            for row in rows {
                grid.append(row.map { .appBarItem($0.id) })
            }
        }

        // Quick text rows (terminal commands first, then text snippets)
        let terminalCommands = quickTexts.filter { $0.isTerminalCommand }
        let textSnippets = quickTexts.filter { !$0.isTerminalCommand }

        if !terminalCommands.isEmpty {
            grid.append(terminalCommands.map { .quickText($0.id) })
        }
        if !textSnippets.isEmpty {
            grid.append(textSnippets.map { .quickText($0.id) })
        }

        // Track where keyboard rows start in the grid
        let keyboardStartRow = grid.count

        // Keyboard rows from KeyboardNavigationMap - use position-based items
        let keyboardRows = KeyboardNavigationMap.allRows(includeExtendedFunctions: showExtendedFunctionKeys)
        for (rowIndex, row) in keyboardRows.enumerated() {
            grid.append(row.enumerated().map { (colIndex, _) in
                .keyPosition(row: rowIndex, column: colIndex)
            })
        }

        // Add navigation column keys to the appropriate rows
        // Navigation column has 5 keys (Del, Home, End, PgUp, PgDn) that align with:
        // number row, qwerty row, asdf row, zxcv row, bottom row
        // These are the last 5 rows in the keyboard section
        let navColumn = KeyboardNavigationMap.navigationColumn
        let keyboardRowCount = keyboardRows.count
        for (navIndex, _) in navColumn.enumerated() {
            // Navigation keys align with the last 5 keyboard rows
            let targetKeyboardRow = keyboardRowCount - 5 + navIndex
            let targetGridRow = keyboardStartRow + targetKeyboardRow
            if targetGridRow >= 0 && targetGridRow < grid.count {
                // Use column 100 + navIndex to indicate navigation column
                grid[targetGridRow].append(.keyPosition(row: targetKeyboardRow, column: 100 + navIndex))
            }
        }

        return (grid, keyboardStartRow)
    }

    /// Find current position in the navigation grid
    private func findCurrentPosition(in grid: [[KeyboardNavigationItem]]) -> (row: Int, col: Int)? {
        guard let current = highlightedItem else { return nil }
        for (rowIndex, row) in grid.enumerated() {
            for (colIndex, item) in row.enumerated() {
                if item == current {
                    return (rowIndex, colIndex)
                }
            }
        }
        return nil
    }

    /// Get the default starting position (F key - between D and G)
    private func getDefaultItem() -> KeyboardNavigationItem {
        // F key is in the ASDF row
        // Row indices: media=0, extended(if enabled)=1, function=1/2, number=2/3, qwerty=3/4, asdf=4/5
        let asdfRowIndex = showExtendedFunctionKeys ? 5 : 4
        // F is at column 4 in the ASDF row (Caps=0, A=1, S=2, D=3, F=4)
        return .keyPosition(row: asdfRowIndex, column: 4)
    }

    private func navigateUp() {
        // Special case: Arrow key cluster - left/down/right arrow to up arrow
        if case .keyPosition(let keyRow, let keyCol) = highlightedItem,
           keyRow == bottomRowIndex && (keyCol == 7 || keyCol == 8 || keyCol == 9) {
            // On left/down/right arrow, go to up arrow
            highlightedItem = .keyPosition(row: bottomRowIndex, column: 6)
            return
        }

        let (grid, keyboardStartRow) = getNavigationGrid()
        guard !grid.isEmpty else { return }

        if let (row, col) = findCurrentPosition(in: grid) {
            if row > 0 {
                let targetRow = grid[row - 1]
                let currentRow = grid[row]

                // Check if current item is in navigation column (column >= 100)
                if case .keyPosition(_, let keyCol) = currentRow[col], keyCol >= 100 {
                    // Stay in navigation column - find nav item in target row
                    if let navItem = targetRow.first(where: {
                        if case .keyPosition(_, let c) = $0 { return c >= 100 }
                        return false
                    }) {
                        highlightedItem = navItem
                        return
                    }
                }

                // For keyboard rows, use xPosition-based matching
                if row >= keyboardStartRow && row - 1 >= keyboardStartRow {
                    if let closestItem = findClosestKeyByXPosition(in: targetRow, currentItem: currentRow[col]) {
                        highlightedItem = closestItem
                        return
                    }
                }

                // For all rows, use proportional position matching
                let closestCol = findClosestColumnByProportion(currentCol: col, currentRowCount: currentRow.count, targetRowCount: targetRow.count)
                highlightedItem = targetRow[closestCol]
            }
        } else {
            highlightedItem = getDefaultItem()
        }
    }

    private func navigateDown() {
        // Special case: Arrow key cluster - up arrow to down arrow
        if case .keyPosition(let keyRow, let keyCol) = highlightedItem,
           keyRow == bottomRowIndex && keyCol == 6 {
            // On up arrow, go to down arrow
            highlightedItem = .keyPosition(row: bottomRowIndex, column: 8)
            return
        }

        let (grid, keyboardStartRow) = getNavigationGrid()
        guard !grid.isEmpty else { return }

        if let (row, col) = findCurrentPosition(in: grid) {
            if row < grid.count - 1 {
                let targetRow = grid[row + 1]
                let currentRow = grid[row]

                // Check if current item is in navigation column (column >= 100)
                if case .keyPosition(_, let keyCol) = currentRow[col], keyCol >= 100 {
                    // Stay in navigation column - find nav item in target row
                    if let navItem = targetRow.first(where: {
                        if case .keyPosition(_, let c) = $0 { return c >= 100 }
                        return false
                    }) {
                        highlightedItem = navItem
                        return
                    }
                }

                // For keyboard rows, use xPosition-based matching
                if row >= keyboardStartRow && row + 1 >= keyboardStartRow {
                    if let closestItem = findClosestKeyByXPosition(in: targetRow, currentItem: currentRow[col]) {
                        highlightedItem = closestItem
                        return
                    }
                }

                // For all rows, use proportional position matching
                let closestCol = findClosestColumnByProportion(currentCol: col, currentRowCount: currentRow.count, targetRowCount: targetRow.count)
                highlightedItem = targetRow[closestCol]
            }
        } else {
            highlightedItem = getDefaultItem()
        }
    }

    /// Find the closest column in target row based on proportional position
    private func findClosestColumnByProportion(currentCol: Int, currentRowCount: Int, targetRowCount: Int) -> Int {
        guard currentRowCount > 0 && targetRowCount > 0 else { return 0 }

        // Calculate proportional position (0.0 to 1.0)
        let proportion = Double(currentCol) / Double(max(1, currentRowCount - 1))

        // Map to target row
        let targetCol = Int(round(proportion * Double(max(1, targetRowCount - 1))))
        return min(targetCol, targetRowCount - 1)
    }

    /// Find the closest keyboard key in the target row by xPosition
    private func findClosestKeyByXPosition(in targetRow: [KeyboardNavigationItem], currentItem: KeyboardNavigationItem) -> KeyboardNavigationItem? {
        // Get current item's xPosition
        guard case .keyPosition(let currentKeyRow, let currentKeyCol) = currentItem else {
            return nil
        }

        let keyboardRows = getKeyboardRows()
        let currentXPosition: Double

        if currentKeyCol >= 100 {
            // Navigation column - use xPosition 1.0
            currentXPosition = 1.0
        } else if currentKeyRow >= 0 && currentKeyRow < keyboardRows.count {
            let row = keyboardRows[currentKeyRow]
            if currentKeyCol >= 0 && currentKeyCol < row.count {
                currentXPosition = row[currentKeyCol].xPosition
            } else {
                return nil
            }
        } else {
            return nil
        }

        // Find closest item in target row by xPosition (only consider keyboard keys, not nav column)
        var closestItem: KeyboardNavigationItem?
        var closestDistance: Double = .infinity

        for item in targetRow {
            guard case .keyPosition(let targetKeyRow, let targetKeyCol) = item else {
                continue
            }
            // Skip navigation column items
            if targetKeyCol >= 100 {
                continue
            }
            guard targetKeyRow >= 0 && targetKeyRow < keyboardRows.count else {
                continue
            }
            let row = keyboardRows[targetKeyRow]
            guard targetKeyCol >= 0 && targetKeyCol < row.count else {
                continue
            }

            let targetXPosition = row[targetKeyCol].xPosition
            let distance = abs(targetXPosition - currentXPosition)
            if distance < closestDistance {
                closestDistance = distance
                closestItem = item
            }
        }

        return closestItem
    }

    private func navigateLeft() {
        // Special case: Arrow key cluster
        if case .keyPosition(let keyRow, let keyCol) = highlightedItem,
           keyRow == bottomRowIndex {
            if keyCol == 6 {
                // On up arrow, go to left arrow
                highlightedItem = .keyPosition(row: bottomRowIndex, column: 7)
                return
            } else if keyCol == 7 {
                // On left arrow, go to right option key (exit cluster)
                highlightedItem = .keyPosition(row: bottomRowIndex, column: 5)
                return
            }
        }

        let (grid, _) = getNavigationGrid()
        guard !grid.isEmpty else { return }

        if let (row, col) = findCurrentPosition(in: grid) {
            if col > 0 {
                highlightedItem = grid[row][col - 1]
            }
        } else {
            highlightedItem = getDefaultItem()
        }
    }

    private func navigateRight() {
        // Special case: Arrow key cluster
        if case .keyPosition(let keyRow, let keyCol) = highlightedItem,
           keyRow == bottomRowIndex {
            if keyCol == 5 {
                // On right option key, go to left arrow (skip up arrow)
                highlightedItem = .keyPosition(row: bottomRowIndex, column: 7)
                return
            } else if keyCol == 6 {
                // On up arrow, go to right arrow
                highlightedItem = .keyPosition(row: bottomRowIndex, column: 9)
                return
            }
        }

        let (grid, _) = getNavigationGrid()
        guard !grid.isEmpty else { return }

        if let (row, col) = findCurrentPosition(in: grid) {
            let currentRow = grid[row]
            if col < currentRow.count - 1 {
                highlightedItem = currentRow[col + 1]
            }
        } else {
            highlightedItem = getDefaultItem()
        }
    }

    private func startMouseMovementMonitor() {
        // Remove existing monitors if any
        stopMouseMovementMonitor()

        // Global monitor for mouse movement outside the app
        mouseMovementMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.exitNavigationMode()
            }
        }

        // Local monitor for mouse movement inside the app (over the keyboard panel)
        localMouseMovementMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] event in
            DispatchQueue.main.async {
                self?.exitNavigationMode()
            }
            return event
        }
    }

    private func stopMouseMovementMonitor() {
        if let monitor = mouseMovementMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMovementMonitor = nil
        }
        if let monitor = localMouseMovementMonitor {
            NSEvent.removeMonitor(monitor)
            localMouseMovementMonitor = nil
        }
    }

    /// Toggles the on-screen keyboard visibility
    func toggle() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    // MARK: - Typing Buffer

    /// Called from MappingExecutor when a controller-mapped key is pressed while the keyboard is visible.
    /// Thread-safe: can be called from any thread; dispatches buffer update to the main actor.
    nonisolated func notifyControllerKeyPress(keyCode: CGKeyCode, modifiers: CGEventFlags) {
        guard threadSafeIsVisible else { return }
        let mods = ModifierFlags(
            command: modifiers.contains(.maskCommand),
            option: modifiers.contains(.maskAlternate),
            shift: modifiers.contains(.maskShift),
            control: modifiers.contains(.maskControl)
        )
        DispatchQueue.main.async {
            // The keyboard may have hidden after the off-main check above.
            guard self.isVisible else { return }
            if !KeyCodeMapping.isMouseButton(keyCode) { self.acceptSwipedWord() }
            self.updateTypingBuffer(keyCode: keyCode, modifiers: mods)
        }
    }

    /// Updates the typing buffer based on key presses from the on-screen keyboard.
    /// Merges passed modifiers with controller-held modifiers so that holding a
    /// controller button mapped to shift produces uppercase in the buffer.
    private func updateTypingBuffer(keyCode: CGKeyCode, modifiers: ModifierFlags) {
        // Merge on-screen keyboard modifiers with controller-held modifiers
        let heldFlags = inputSimulator?.getHeldModifiers() ?? []
        let shiftActive = modifiers.shift || heldFlags.contains(.maskShift)

        if keyCode == KeyCodeMapping.delete || keyCode == KeyCodeMapping.forwardDelete {
            // Backspace or forward delete - remove last character
            // (buffer cursor is always at end, so both behave as backspace)
            if !typingBuffer.isEmpty {
                typingBuffer.removeLast()
            }
        } else if let char = KeyCodeMapping.typedCharacter(for: keyCode, shift: shiftActive) {
            typingBuffer.append(char)
        }
        // Everything else (modifiers, arrows, F-keys, etc.) is ignored

        updateBufferPanel()
    }

    private func createBufferPanel() {
        let view = TypingBufferView(text: "")
        let hostingView = NSHostingView(rootView: view)
        let fittingSize = hostingView.fittingSize
        hostingView.frame = NSRect(origin: .zero, size: fittingSize)

        let panel = NSPanel(
            contentRect: hostingView.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false

        panel.contentView = hostingView

        self.bufferPanel = panel
        self.bufferHostingView = hostingView
    }

    private func updateBufferPanel() {
        if typingBuffer.isEmpty {
            bufferPanel?.orderOut(nil)
            return
        }

        if bufferPanel == nil {
            createBufferPanel()
        }

        // Update content
        bufferHostingView?.rootView = TypingBufferView(text: typingBuffer)

        // Resize to fit new content
        if let hostingView = bufferHostingView {
            let size = hostingView.fittingSize
            bufferPanel?.setContentSize(size)
        }

        positionBufferPanel()
        bufferPanel?.orderFrontRegardless()
    }

    private func positionBufferPanel() {
        guard let keyboardPanel = panel, let bufferPanel = bufferPanel else { return }

        let kbFrame = keyboardPanel.frame
        let bufferSize = bufferPanel.frame.size
        let gap: CGFloat = 8

        let x = kbFrame.midX - bufferSize.width / 2
        let y = kbFrame.maxY + gap
        bufferPanel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func handleKeyPress(keyCode: CGKeyCode, modifiers: ModifierFlags) {
        if !KeyCodeMapping.isMouseButton(keyCode) { acceptSwipedWord() }
        updateTypingBuffer(keyCode: keyCode, modifiers: modifiers)

        guard let simulator = inputSimulator else {
            NSLog("[OnScreenKeyboard] No input simulator configured")
            return
        }

        // Convert ModifierFlags to CGEventFlags
        var eventFlags: CGEventFlags = []
        if modifiers.command { eventFlags.insert(.maskCommand) }
        if modifiers.option { eventFlags.insert(.maskAlternate) }
        if modifiers.shift { eventFlags.insert(.maskShift) }
        if modifiers.control { eventFlags.insert(.maskControl) }

        // Check if this is a mouse click
        if KeyCodeMapping.isMouseButton(keyCode) {
            // Create a temporary mapping for the mouse click
            let mapping = KeyMapping(keyCode: keyCode)
            simulator.executeMapping(mapping)
        } else {
            // Send the key press
            simulator.pressKey(keyCode, modifiers: eventFlags)
        }
    }

    private func handleQuickText(_ quickText: QuickText) {
        acceptSwipedWord()
        NSLog("[OnScreenKeyboard] handleQuickText: '\(quickText.text)', isTerminalCommand: \(quickText.isTerminalCommand)")

        // Expand variables like {date}, {time}, {clipboard}, etc.
        let expandedText = VariableExpander.expand(quickText.text)
        if expandedText != quickText.text {
            NSLog("[OnScreenKeyboard] Expanded to: '\(expandedText)'")
        }

        if quickText.isTerminalCommand {
            executeTerminalCommand(expandedText)
            usageStatsService?.recordTerminalCommand()
        } else {
            typeText(expandedText)
            usageStatsService?.recordTextSnippet()
        }
    }

    /// Activates or hides an app by its bundle identifier
    /// If the app is already focused, it will be hidden. Otherwise, it will be activated.
    private func activateApp(bundleIdentifier: String) {
        NSLog("[OnScreenKeyboard] activateApp called: \(bundleIdentifier)")

        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            NSLog("[OnScreenKeyboard] App not found: \(bundleIdentifier)")
            return
        }

        // Find running instances of the app
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        NSLog("[OnScreenKeyboard] Running instances: \(runningApps.count)")

        // Check if this app is currently the frontmost app
        if let frontmost = NSWorkspace.shared.frontmostApplication {
            NSLog("[OnScreenKeyboard] Frontmost app: \(frontmost.bundleIdentifier ?? "unknown")")
            if frontmost.bundleIdentifier == bundleIdentifier {
                // App is focused - hide it
                NSLog("[OnScreenKeyboard] App is frontmost, hiding: \(bundleIdentifier)")
                frontmost.hide()
                return
            }
        }

        // Use NSWorkspace.shared.openApplication which is reliable for activation
        NSLog("[OnScreenKeyboard] Opening/activating app: \(bundleIdentifier)")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.promptsUserIfNeeded = false

        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { [weak self] app, error in
            if let error = error {
                NSLog("[OnScreenKeyboard] Failed to open app: \(error.localizedDescription)")
            } else if let app = app {
                NSLog("[OnScreenKeyboard] Successfully opened: \(app.localizedName ?? bundleIdentifier)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    var options: NSApplication.ActivationOptions = [.activateIgnoringOtherApps]
                    if self?.activateAllWindows == true {
                        options.insert(.activateAllWindows)
                    }
                    app.activate(options: options)
                }
            }
        }
    }

    private func openWebsiteLink(url urlString: String) {
        NSLog("[OnScreenKeyboard] openWebsiteLink: \(urlString)")

        guard let url = URL(string: urlString) else {
            NSLog("[OnScreenKeyboard] Invalid URL: \(urlString)")
            return
        }

        // Security: Only allow http/https schemes
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            NSLog("[OnScreenKeyboard] Blocked non-HTTP URL scheme: \(urlString)")
            return
        }

        NSWorkspace.shared.open(url)
        usageStatsService?.recordLinkOpened()
    }

    /// Types a string of text (paste mode if delay is 0, otherwise character-by-character)
    private func typeText(_ text: String) {
        NSLog("[OnScreenKeyboard] typeText: '\(text)' with delay: \(typingDelay)")

        // If delay is 0, use paste mode (clipboard)
        if typingDelay == 0 {
            pasteText(text)
            return
        }

        let characters = Array(text)
        let delay = typingDelay

        // Type characters on a dedicated serial queue to avoid blocking shared GCD threads
        typingQueue.async {
            // Use nil source to avoid inheriting HID system modifier state
            // This ensures typed characters aren't affected by held controller buttons

            for (index, char) in characters.enumerated() {
                // Skip unsupported characters
                guard let keyInfo = KeyCodeMapping.keyInfo(for: char) else {
                    NSLog("[OnScreenKeyboard] Skipping unsupported character: '\(char)'")
                    continue
                }

                let keyCode = keyInfo.keyCode
                var flags: CGEventFlags = []
                if keyInfo.needsShift {
                    flags.insert(.maskShift)
                }

                // Create and send key down event (nil source = no inherited modifiers)
                if let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true) {
                    keyDown.flags = flags  // Always set flags explicitly (clears inherited state)
                    keyDown.post(tap: .cghidEventTap)
                }

                // Create and send key up event
                if let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) {
                    keyUp.flags = flags
                    keyUp.post(tap: .cghidEventTap)
                }

                // Delay between characters (skip delay after last character)
                if index < characters.count - 1 {
                    Thread.sleep(forTimeInterval: delay)
                }
            }

            NSLog("[OnScreenKeyboard] Finished typing \(characters.count) characters")
        }
    }

    /// Pastes text using clipboard (Cmd+V)
    private func pasteText(_ text: String) {
        NSLog("[OnScreenKeyboard] pasteText: '\(text)'")

        // Write the clipboard on the typing queue, right before its Cmd+V, so
        // typing or a paste still queued ahead can't paste this text or swap it out.
        typingQueue.async {
            ClipboardRestoreSession.shared.paste(text) {
                let source = CGEventSource(stateID: .hidSystemState)
                if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),  // 9 = V key
                   let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) {
                    keyDown.flags = .maskCommand
                    keyUp.flags = .maskCommand
                    keyDown.post(tap: .cghidEventTap)
                    keyUp.post(tap: .cghidEventTap)
                }
            }
        }
    }

    /// Executes a command in the terminal using AppleScript
    private func executeTerminalCommand(_ command: String) {
        NSLog("[OnScreenKeyboard] executeTerminalCommand: '\(command)', terminal: \(defaultTerminalApp)")

        guard let sanitizedTerminalApp = AppleScriptEscaping.sanitizeAppName(defaultTerminalApp) else {
            NSLog("[OnScreenKeyboard] Terminal app name rejected: %@", defaultTerminalApp)
            return
        }

        let escapedCommand = AppleScriptEscaping.escapeForString(command)

        var script: String

        switch sanitizedTerminalApp {
        case "iTerm":
            script = """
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
            script = """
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
            script = """
            tell application "\(sanitizedTerminalApp)"
                activate
                delay 0.5
                tell application "System Events"
                    tell process "\(sanitizedTerminalApp)"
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
            script = """
            tell application "Terminal"
                activate
                delay 0.2
                do script "\(escapedCommand)"
            end tell
            """
        }

        NSLog("[OnScreenKeyboard] Executing AppleScript:\n\(script)")

        // Run AppleScript on main thread (required for some AppleScript operations)
        DispatchQueue.main.async {
            var error: NSDictionary?
            if let scriptObject = NSAppleScript(source: script) {
                let result = scriptObject.executeAndReturnError(&error)
                if let error = error {
                    NSLog("[OnScreenKeyboard] AppleScript error: \(error)")
                } else {
                    NSLog("[OnScreenKeyboard] AppleScript executed successfully")
                }
            } else {
                NSLog("[OnScreenKeyboard] Failed to create AppleScript object")
            }
        }
    }

    // MARK: - Swipe Typing

    /// Types a swiped word, with a leading space when it follows another swiped word.
    func typeSwipedWord(_ word: String, needsSpace: Bool) {
        let text = needsSpace ? " \(word)" : word
        replaceTypedText("", with: text)
        // Only replaceable while its predictions are on screen.
        insertedSwipeWord = SwipeTypingEngine.shared.state == .showingPredictions
            ? (word, text, NSWorkspace.shared.frontmostApplication?.processIdentifier)
            : nil
    }

    /// Chooses a prediction (the highlighted one by default). If the top prediction was
    /// already typed, a different choice replaces it.
    func chooseSwipePrediction(at index: Int? = nil) {
        let engine = SwipeTypingEngine.shared
        if let index {
            guard engine.predictions.indices.contains(index) else { return }
            engine.selectedPredictionIndex = index
        }
        // Predictions from a tap belong to no typed word; an earlier one must stay as it is.
        let inserted = engine.currentWordCounted ? insertedSwipeWord : nil
        guard let word = engine.confirmSelection() else { return }
        insertedSwipeWord = nil

        guard let inserted else {
            typeSwipedWord(word, needsSpace: engine.confirmedWordCount > 1)
            return
        }
        guard word != inserted.word else { return }
        let prefix = inserted.typedText.hasPrefix(" ") ? " " : ""
        replaceTypedText(canDelete(inserted.appPID) ? inserted.typedText : "", with: prefix + word)
    }

    /// Removes the word typed for the visible predictions and hides them.
    func undoSwipedWord() {
        let inserted = SwipeTypingEngine.shared.currentWordCounted ? insertedSwipeWord : nil
        insertedSwipeWord = nil
        guard SwipeTypingEngine.shared.state == .showingPredictions else { return }
        SwipeTypingEngine.shared.discardCurrentWord()
        if let inserted, canDelete(inserted.appPID) {
            replaceTypedText(inserted.typedText, with: "")
        }
    }

    /// Keeps the typed word and hides its predictions. Called when other text input follows,
    /// after which backspacing over the word would delete the wrong characters.
    private func acceptSwipedWord() {
        insertedSwipeWord = nil
        guard SwipeTypingEngine.shared.state == .showingPredictions else { return }
        SwipeTypingEngine.shared.cancelPredictions()
    }

    /// Never backspace in an app other than the one the word was typed into.
    private func canDelete(_ appPID: pid_t?) -> Bool {
        appPID == NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    private func replaceTypedText(_ old: String, with new: String) {
        if isVisible {
            if typingBuffer.hasSuffix(old) { typingBuffer.removeLast(old.count) }
            typingBuffer.append(new)
            updateBufferPanel()
        }
        // Typing skips characters without a key code; pasting inserts all of them.
        let deleteCount = typingDelay == 0
            ? old.count
            : old.filter { KeyCodeMapping.keyInfo(for: $0) != nil }.count
        #if DEBUG
        if let swipeOutputForTesting {
            swipeOutputForTesting(deleteCount, new)
            return
        }
        #endif
        deleteBackward(deleteCount)
        if !new.isEmpty { typeText(new) }
    }

    /// Sends backspaces on the typing queue, so they land after any text still being typed.
    private func deleteBackward(_ count: Int) {
        guard count > 0 else { return }
        let delay = min(typingDelay, 0.01)
        typingQueue.async {
            for _ in 0..<count {
                for isDown in [true, false] {
                    let event = CGEvent(
                        keyboardEventSource: nil, virtualKey: KeyCodeMapping.delete, keyDown: isDown
                    )
                    event?.flags = []
                    event?.post(tap: .cghidEventTap)
                }
                Thread.sleep(forTimeInterval: max(delay, 0.002))
            }
        }
    }

    // MARK: - Test Support

    #if DEBUG
    /// Receives (backspaces, text) instead of posting keyboard events
    var swipeOutputForTesting: ((Int, String) -> Void)?

    func testSetPredictionBarFrame(_ bar: CGRect, panelFrame: CGRect) {
        stateLock.lock()
        _predictionBarFrameInWindow = bar
        _panelFrame = panelFrame
        stateLock.unlock()
    }

    var isBufferPanelVisibleForTesting: Bool { bufferPanel?.isVisible ?? false }

    /// Exposes handleKeyPress for unit tests (mirrors on-screen keyboard key press path)
    func testHandleKeyPress(keyCode: CGKeyCode, modifiers: ModifierFlags) {
        handleKeyPress(keyCode: keyCode, modifiers: modifiers)
    }

    /// Exposes computeLetterAreaInOverlay for benchmarks (simulates uncached computation path)
    nonisolated static func testComputeLetterAreaScreenRect(overlayFrame: CGRect, panelFrame: CGRect) -> CGRect {
        guard overlayFrame.width > 0, panelFrame.width > 0 else { return .zero }
        let letterArea = computeLetterAreaInOverlay(overlaySize: overlayFrame.size)
        let letterInWindowX = overlayFrame.origin.x + letterArea.origin.x
        let letterInWindowY = overlayFrame.origin.y + letterArea.origin.y
        return CGRect(
            x: panelFrame.origin.x + letterInWindowX,
            y: panelFrame.origin.y + panelFrame.height - letterInWindowY - letterArea.height,
            width: letterArea.width,
            height: letterArea.height
        )
    }

    /// Sets the overlay and panel frames for testing, with cache invalidation
    func testSetFrames(overlayFrame: CGRect, panelFrame: CGRect) {
        stateLock.lock()
        _overlayFrameInWindow = overlayFrame
        _panelFrame = panelFrame
        _letterAreaCacheDirty = true
        stateLock.unlock()
    }

    /// Returns whether the letter area cache is currently dirty
    nonisolated var testLetterAreaCacheDirty: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _letterAreaCacheDirty
    }
    #endif

    // MARK: - Screen Scaling (extracted for testability)

    /// Margin (in points) reserved on each edge when the keyboard must be scaled to fit
    static let screenMargin: CGFloat = 20

    /// Computes the uniform scale factor needed to fit the keyboard within the screen's visible area.
    /// Returns 1.0 when the keyboard fits without scaling.
    static func scaleToFit(keyboardSize: NSSize, screenVisibleFrame: NSRect) -> CGFloat {
        guard screenVisibleFrame.width > 0, screenVisibleFrame.height > 0 else { return 1.0 }

        let availableHeight = screenVisibleFrame.height - screenMargin * 2
        let availableWidth = screenVisibleFrame.width - screenMargin * 2

        guard keyboardSize.height > availableHeight || keyboardSize.width > availableWidth else {
            return 1.0
        }

        let scaleH = availableHeight / keyboardSize.height
        let scaleW = availableWidth / keyboardSize.width
        return min(scaleH, scaleW)
    }

    /// Computes the panel origin to center it horizontally and place it near the bottom of the screen.
    static func panelOrigin(panelSize: NSSize, screenVisibleFrame: NSRect, scaled: Bool) -> NSPoint {
        let x = screenVisibleFrame.midX - panelSize.width / 2
        let y = screenVisibleFrame.minY + (scaled ? screenMargin : 100)
        return NSPoint(x: x, y: y)
    }
}

// MARK: - NSScreen Display ID Helper

extension NSScreen {
    /// The CGDirectDisplayID for this screen
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? 0
    }
}

// MARK: - Array Chunking Extension

private extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
