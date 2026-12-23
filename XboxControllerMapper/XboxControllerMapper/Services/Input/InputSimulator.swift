import Foundation
import CoreGraphics
import AppKit
import IOKit.hidsystem
import ApplicationServices.HIServices

struct ScrollEvent: Sendable, Equatable {
    var dx: CGFloat
    var dy: CGFloat
    var phase: CGScrollPhase? = nil
    var momentumPhase: CGMomentumScrollPhase? = nil
    var isContinuous: Bool = false
    var flags: CGEventFlags = []
}

protocol MediaKeyEventPosting: Sendable {
	func postMediaKey(_ keyCode: CGKeyCode, keyDown: Bool)
}

/// Where key presses and typed text go, so tests can record instead of type.
protocol KeyboardEventPosting: Sendable {
	func postKeyboardEvent(_ event: CGEvent)
}

struct SystemKeyboardEventPoster: KeyboardEventPosting {
	func postKeyboardEvent(_ event: CGEvent) { event.post(tap: .cghidEventTap) }
}

struct SystemMediaKeyEventPoster: MediaKeyEventPosting {
	/// NX key type constants for media keys.
	private enum NXKeyType: UInt32 {
		case soundUp = 0
		case soundDown = 1
		case brightnessUp = 2
		case brightnessDown = 3
		case mute = 7
		case play = 16
		case next = 17
		case previous = 18
		case fast = 19
		case rewind = 20
	}

	func postMediaKey(_ keyCode: CGKeyCode, keyDown: Bool) {
		guard let keyType = mediaKeyToNXType(keyCode) else {
			NSLog("[InputSimulator] Unknown media key code: %d", keyCode)
			return
		}

		// NX media key events use NSEvent with subtype 8 (NX_SUBTYPE_AUX_CONTROL_BUTTONS).
		// data1 format: (keyCode << 16) | (flags << 8) | repeat.
		// flags: 0x0A = key down, 0x0B = key up.
		// modifierFlags must carry the matching 0xA00/0xB00 state for Now Playing routing.
		let flags = keyDown ? 0x0A : 0x0B
		let data1 = (Int(keyType.rawValue) << 16) | (flags << 8)
		let modifierFlags = NSEvent.ModifierFlags(rawValue: UInt(keyDown ? 0xA00 : 0xB00))

		guard let event = NSEvent.otherEvent(
			with: .systemDefined,
			location: .zero,
			modifierFlags: modifierFlags,
			timestamp: 0,
			windowNumber: 0,
			context: nil,
			subtype: 8,
			data1: data1,
			data2: -1
		) else {
			NSLog("[InputSimulator] Failed to create media key event for keyType %d", keyType.rawValue)
			return
		}

		if let cgEvent = event.cgEvent {
			cgEvent.setIntegerValueField(.eventSourceUserData, value: Config.controllerKeysSyntheticMediaEventUserData)
			cgEvent.post(tap: .cghidEventTap)
		}
	}

	private func mediaKeyToNXType(_ keyCode: CGKeyCode) -> NXKeyType? {
		switch keyCode {
		case KeyCodeMapping.mediaPlayPause: return .play
		case KeyCodeMapping.mediaNext: return .next
		case KeyCodeMapping.mediaPrevious: return .previous
		case KeyCodeMapping.mediaFastForward: return .fast
		case KeyCodeMapping.mediaRewind: return .rewind
		case KeyCodeMapping.volumeUp: return .soundUp
		case KeyCodeMapping.volumeDown: return .soundDown
		case KeyCodeMapping.volumeMute: return .mute
		case KeyCodeMapping.brightnessUp: return .brightnessUp
		case KeyCodeMapping.brightnessDown: return .brightnessDown
		default: return nil
		}
	}
}

protocol InputSimulatorProtocol: Sendable {
    func pressKey(_ keyCode: CGKeyCode, modifiers: CGEventFlags)
    /// Side-aware variant of `pressKey` — the simulator picks the Left/Right
    /// modifier virtualKey based on `ModifierFlags.{command,option,shift,control}Side`.
    /// Default implementation falls back to the flag-only path.
    func pressKey(_ keyCode: CGKeyCode, modifiers: ModifierFlags)
    func keyDown(_ keyCode: CGKeyCode, modifiers: CGEventFlags)
    func keyUp(_ keyCode: CGKeyCode)
    func holdModifier(_ modifier: CGEventFlags)
    func releaseModifier(_ modifier: CGEventFlags)
    func holdModifierKey(_ keyCode: CGKeyCode)
    func releaseModifierKey(_ keyCode: CGKeyCode)
    func releaseAllModifiers()
    func isHoldingModifiers(_ modifier: CGEventFlags) -> Bool
    func getHeldModifiers() -> CGEventFlags
    func moveMouse(dx: CGFloat, dy: CGFloat)
    func moveMouseNative(dx: Int, dy: Int)
    /// Configures pointer-lock (FPS) relative mouse mode. Default implementation
    /// is a no-op for conformers that don't post real mouse events.
    func setPointerLockMouseMode(_ mode: PointerLockMouseMode)
    func warpMouseTo(point: CGPoint)
    var isLeftMouseButtonHeld: Bool { get }
    func scroll(event: ScrollEvent)
    func executeMapping(_ mapping: KeyMapping)
    func startHoldMapping(_ mapping: KeyMapping)
    func stopHoldMapping(_ mapping: KeyMapping)
    func typeText(_ text: String, speed: Int, pressEnter: Bool)
}

extension InputSimulatorProtocol {
    func setPointerLockMouseMode(_ mode: PointerLockMouseMode) {}

    func scroll(dx: CGFloat, dy: CGFloat) {
        scroll(event: ScrollEvent(dx: dx, dy: dy))
    }

    /// Default implementation — conformers that don't care about L/R side fall back
    /// to the flag-only path. `InputSimulator` overrides this with a side-aware impl.
    func pressKey(_ keyCode: CGKeyCode, modifiers: ModifierFlags) {
        pressKey(keyCode, modifiers: modifiers.cgEventFlags)
    }

    func holdModifierKey(_ keyCode: CGKeyCode) {
		holdModifier(KeyCodeMapping.modifierFlag(for: keyCode))
    }

    func releaseModifierKey(_ keyCode: CGKeyCode) {
		releaseModifier(KeyCodeMapping.modifierFlag(for: keyCode))
    }

    func holdModifiers(_ modifiers: ModifierFlags) {
		for mask in ModifierKeyEmissionPolicy.modifierPressOrder where modifiers.cgEventFlags.contains(mask) {
			if let keyCode = modifiers.virtualKey(forMask: mask) {
				holdModifierKey(keyCode)
			}
		}
    }

    func releaseModifiers(_ modifiers: ModifierFlags) {
		for mask in ModifierKeyEmissionPolicy.modifierReleaseOrder where modifiers.cgEventFlags.contains(mask) {
			if let keyCode = modifiers.virtualKey(forMask: mask) {
				releaseModifierKey(keyCode)
			}
		}
    }
}

/// Service for simulating keyboard and mouse input via CGEvent and IOHIDPostEvent.
class InputSimulator: InputSimulatorProtocol, @unchecked Sendable {
    /// Returns the tracked cursor position if available and Accessibility Zoom is active,
    /// otherwise returns nil (caller should fall back to NSEvent.mouseLocation)
    static func getTrackedCursorPosition() -> CGPoint? {
        InputSimulatorCursorState.trackedPositionIfZoomEnabled()
    }

    /// Returns true if cursor was moved very recently by the controller
    /// (movement within last 50ms). Used by ActionFeedbackIndicator to briefly
    /// pause position updates right after movement when Accessibility Zoom is active.
    /// The short 50ms window skips the immediate unreliable reading but allows
    /// frequent updates to follow the cursor during long drags.
    static func isCursorBeingMoved() -> Bool {
        InputSimulatorCursorState.isCursorBeingMoved()
    }

    /// Consumes and returns the accumulated movement delta since last call.
    /// Used by ActionFeedbackIndicator to apply relative movement during zoom.
    /// Delta is in screen points (positive X = right, positive Y = down in CG coords).
    static func consumeMovementDelta() -> CGPoint {
        InputSimulatorCursorState.consumeMovementDelta()
    }

    /// Resets the accumulated movement delta without consuming it.
    /// Called when resyncing hint position to absolute coordinates.
    static func resetMovementDelta() {
        InputSimulatorCursorState.resetMovementDelta()
    }

    /// Returns the current Accessibility Zoom level (1.0 = no zoom, 2.0 = 2x zoom, etc.)
    static func getZoomLevel() -> CGFloat {
        InputSimulatorCursorState.zoomLevel()
    }

    /// Returns whether Accessibility Zoom is currently active by checking UserDefaults directly.
    /// More reliable than `UAZoomEnabled()` which may return stale results on some macOS versions.
    /// Result is cached for 0.5s to avoid expensive inter-process UserDefaults reads at 120Hz.
    static func isZoomCurrentlyActive() -> Bool {
        InputSimulatorCursorState.isZoomCurrentlyActive()
    }

    /// Returns the last tracked cursor position regardless of zoom state.
    /// Unlike `getTrackedCursorPosition()`, this does not gate on `UAZoomEnabled()`.
    /// Used by overlay indicators that manage their own zoom detection via UserDefaults.
    static func getLastTrackedPosition() -> CGPoint? {
        InputSimulatorCursorState.lastTrackedPosition()
    }

    static func getLastTrackedPositionSnapshot() -> (position: CGPoint?, lastMoveTime: CFAbsoluteTime) {
        InputSimulatorCursorState.lastTrackedPositionSnapshot()
    }

    /// Updates the shared tracked position (called from moveMouse)
    private static func updateSharedTrackedPosition(_ point: CGPoint?, delta: CGPoint = .zero) {
        InputSimulatorCursorState.updateTrackedPosition(point, delta: delta)
    }
    private let eventSource: CGEventSource?
	private let codexMicroOutput: any CodexMicroOutputProtocol
	private let mediaKeyEventPoster: any MediaKeyEventPosting
	private let keyboardEventPoster: any KeyboardEventPosting
	private let clipboard: ClipboardRestoreSession
	private var heldModifierPointerEventBridge: HeldModifierPointerEventBridge?

    /// Currently held modifier flags (for hold-type mappings)
    private var heldModifiers: CGEventFlags = []

    /// Reference counts for each modifier key to support overlapping mappings
    private var modifierCounts: [UInt64: Int] = [
        CGEventFlags.maskCommand.rawValue: 0,
        CGEventFlags.maskAlternate.rawValue: 0,
        CGEventFlags.maskShift.rawValue: 0,
        CGEventFlags.maskControl.rawValue: 0
    ]

    /// The exact physical modifier key currently posted for each mask.
    /// Counts stay mask-based for overlap semantics, but key-up must mirror
    /// the original left/right virtual key or side-aware remappers can see
    /// an unmatched key-down.
    private var modifierHeldKeyCodes: [UInt64: CGKeyCode] = [:]

    /// Whether each held key and modifier went to this Mac or the Universal
    /// Control peer. Releases follow the press route; guarded by stateLock.
    private var heldOutputRoutes = HeldOutputRoutes()

    /// Track if we've warned about accessibility
    private var hasWarnedAboutAccessibility = false

    /// dedicated high-priority queue for key simulation (avoids blocking main thread with usleep)
    private let keyboardQueue = DispatchQueue(label: "com.xboxmapper.keyboard", qos: .userInteractive)
    
    /// Dedicated high-priority queue for mouse movement (avoids blocking by keyboard sleeps)
    private let mouseQueue = DispatchQueue(label: "com.xboxmapper.mouse", qos: .userInteractive)

    /// IOHIDSystem connection for posting mouse events without cursor repositioning during zoom.
    /// IOHIDPostEvent with options=0 (no kIOHIDSetCursorPosition) avoids the zoom compositor
    /// briefly flashing the cursor at its virtual/absolute position.
    private var hidSystemConnection: io_connect_t = 0
    private var hidSystemConnectionAttempted = false
    private var screenChangeObserver: NSObjectProtocol?

    /// Lock for protecting shared state
    private let stateLock = NSLock()

    /// A key press queued on keyboardQueue that identical presses may join
    /// until it starts. (stateLock)
    private final class PendingKeyPress {
        let keyCode: CGKeyCode
        let modifiers: CGEventFlags
        let modifierSides: ModifierFlags?
        let ticket: UInt64
        var count = 1
        var started = false

        init(keyCode: CGKeyCode, modifiers: CGEventFlags, modifierSides: ModifierFlags?, ticket: UInt64) {
            self.keyCode = keyCode
            self.modifiers = modifiers
            self.modifierSides = modifierSides
            self.ticket = ticket
        }
    }
    private var pendingKeyPress: PendingKeyPress?
    /// Bumped by every keyboardQueue enqueue, so a press only joins one that
    /// is still last in line and never jumps other queued work. (stateLock)
    private var keyboardTicket: UInt64 = 0

    private func noteKeyboardWork() {
        stateLock.withLock { keyboardTicket &+= 1 }
    }

    // MARK: - Pointer-Lock (FPS) Relative Mouse Mode

    /// Configured mode; pushed in by MappingEngine on profile/settings changes. (stateLock)
    private var pointerLockMouseMode: PointerLockMouseMode = .auto
    /// Throttled cursor-visibility poll state. (stateLock)
    private var lastCursorVisibilityPollTime: CFAbsoluteTime?
    private var cachedCursorVisible: Bool?
    private var cachedAppInitiatedCursorHide = false

    /// Last logged (decision, cursorVisible) for state-change diagnostics. (stateLock)
    private var lastLoggedRelativeModeState: (decision: Bool, cursorVisible: Bool?)?
    /// Throttle for the liveness trace line. (stateLock)
    private var lastRelativeModeTraceTime: CFAbsoluteTime = 0

    /// Opt-in support diagnostics: `defaults write KevinTang.XboxControllerMapper
    /// pointerLockTraceLogging -bool true` then relaunch. NSLog from the release app
    /// doesn't reach the unified log reliably, so pointer-lock diagnostics append to
    /// /tmp/controllerkeys-pointerlock-trace.log instead.
    private static let pointerLockTraceEnabled = UserDefaults.standard.bool(forKey: "pointerLockTraceLogging")

    private static func pointerLockTrace(_ message: String) {
        guard pointerLockTraceEnabled else { return }
        let line = "\(Date()) \(message)\n"
        if let data = line.data(using: .utf8),
           let handle = FileHandle(forWritingAtPath: "/tmp/controllerkeys-pointerlock-trace.log") {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            FileManager.default.createFile(
                atPath: "/tmp/controllerkeys-pointerlock-trace.log",
                contents: line.data(using: .utf8)
            )
        }
    }

    func setPointerLockMouseMode(_ mode: PointerLockMouseMode) {
        stateLock.lock()
        pointerLockMouseMode = mode
        // Force a fresh visibility poll on the next move so mode changes apply immediately.
        lastCursorVisibilityPollTime = nil
        stateLock.unlock()
        Self.pointerLockTrace("mode set: \(mode.rawValue)")
    }

    /// Decides whether the current move should post relative deltas instead of the
    /// absolute tracked/clamped path. Caller must hold `stateLock`.
    private func shouldUseRelativeMouseMovementLocked(now: CFAbsoluteTime, zoomActive: Bool) -> Bool {
        let mode = pointerLockMouseMode
        guard mode != .off else { return false }
        if PointerLockMousePolicy.shouldRefreshCursorVisibility(now: now, lastPoll: lastCursorVisibilityPollTime) {
            lastCursorVisibilityPollTime = now
            cachedCursorVisible = CursorVisibility.isCursorVisible()
            cachedAppInitiatedCursorHide = UserDefaults.standard.bool(
                forKey: Config.onScreenKeyboardCursorHiddenDefaultsKey
            )
        }
        let decision = PointerLockMousePolicy.shouldUseRelativeMovement(
            mode: mode,
            cursorVisible: cachedCursorVisible,
            zoomActive: zoomActive,
            universalControlRelayActive: universalControlRelayActive,
            appInitiatedCursorHide: cachedAppInitiatedCursorHide
        )
        let stateChanged = lastLoggedRelativeModeState?.decision != decision
            || lastLoggedRelativeModeState?.cursorVisible != cachedCursorVisible
        if stateChanged || now - lastRelativeModeTraceTime > 1.0 {
            lastLoggedRelativeModeState = (decision, cachedCursorVisible)
            lastRelativeModeTraceTime = now
            Self.pointerLockTrace(
                "decision: mode=\(mode.rawValue)"
                + " cursorVisible=\(cachedCursorVisible.map { $0 ? "yes" : "no" } ?? "unknown")"
                + " appHide=\(cachedAppInitiatedCursorHide)"
                + " relay=\(universalControlRelayActive)"
                + " zoom=\(zoomActive)"
                + " -> relative=\(decision)\(stateChanged ? " [CHANGED]" : "")"
            )
        }
        return decision
    }

    /// Posts a delta-only mouse event at the current cursor position. Under pointer
    /// lock the app receives movementX/Y 1:1, the cursor stays pinned, and the lock
    /// stays engaged (verified against Chrome's Pointer Lock API 2026-07-02).
    private func postRelativeMouseMove(dx: Int, dy: Int, heldButtons: Set<CGMouseButton>, eventNumber: Int64) {
        let eventType: CGEventType
        let mouseButton: CGMouseButton
        if heldButtons.contains(.left) {
            eventType = .leftMouseDragged
            mouseButton = .left
        } else if heldButtons.contains(.right) {
            eventType = .rightMouseDragged
            mouseButton = .right
        } else if heldButtons.contains(.center) {
            eventType = .otherMouseDragged
            mouseButton = .center
        } else {
            eventType = .mouseMoved
            mouseButton = .left
        }

        let cursorPos: CGPoint
        if let locEvent = CGEvent(source: nil) {
            cursorPos = locEvent.location
        } else {
            let ns = NSEvent.mouseLocation
            let screenH = NSScreen.main?.frame.height ?? 1080
            cursorPos = CGPoint(x: ns.x, y: screenH - ns.y)
        }

        guard let event = CGEvent(
            mouseEventSource: eventSource,
            mouseType: eventType,
            mouseCursorPosition: cursorPos,
            mouseButton: mouseButton
        ) else {
            NSLog("[InputSimulator] Failed to create relative mouse move event - check Accessibility permissions")
            return
        }
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy))
        if eventType != .mouseMoved {
            event.setIntegerValueField(.mouseEventNumber, value: eventNumber)
            event.setDoubleValueField(.mouseEventPressure, value: 1.0)
        }
        event.post(tap: .cghidEventTap)
		TelemetryService.shared.recordContinuousPointerActivity()
    }

    // MARK: - Keyboard Simulation

    /// Simulates a key press with optional modifiers
    func pressKey(_ keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
        pressKeyInternal(keyCode, modifiers: modifiers, modifierSides: nil)
    }

    /// Side-aware variant — picks Left/Right modifier virtualKeys per `ModifierFlags`.
    func pressKey(_ keyCode: CGKeyCode, modifiers: ModifierFlags) {
        pressKeyInternal(keyCode, modifiers: modifiers.cgEventFlags, modifierSides: modifiers)
    }

    /// Picks the modifier pre-press keycode for a given mask. Honors `modifierSides`
    /// when supplied; otherwise defaults to the Left variant (existing behavior).
    private static func modifierVirtualKey(for mask: CGEventFlags, sides: ModifierFlags?) -> CGKeyCode {
		ModifierKeyEmissionPolicy.keyCode(for: mask, sides: sides) ?? 0
    }

    private func pressKeyInternal(_ keyCode: CGKeyCode, modifiers: CGEventFlags, modifierSides: ModifierFlags?) {
        LatencyDiagnostics.mark("input.pressKey \(keyCode)")
		if let jump = PointerJump(rawValue: keyCode) {
			guard !shouldRelayUniversalControlAction() else { return }
			DispatchQueue.main.async { [weak self] in
				if let self { PointerJumpService.request(jump, simulator: self) }
			}
			return
		}
		if let control = CodexMicroControl(keyCode: keyCode) {
			codexMicroOutput.tap(control)
			return
		}
        // Special-action markers (gyro, laser, OSK, lock, navigator, wheel) are
        // app-level actions handled by MappingEngine intercepts — never post them
        // as raw key events, and never relay them to a remote Mac (checked BEFORE
        // the relay, mirroring the CodexMicroControl intercept above).
        if KeyCodeMapping.isSpecialAction(keyCode) { return }
        if shouldRelayUniversalControlAction(),
		   sendUniversalControlKeyPress(keyCode, modifiers: modifiers, modifierSides: modifierSides) {
            return
        }

        // Handle mouse button "key codes"
        if KeyCodeMapping.isMouseButton(keyCode) {
            pressMouseButton(keyCode, modifiers: modifiers)
            return
        }

        // Handle scroll action "key codes"
        if KeyCodeMapping.isScrollAction(keyCode) {
            performScrollAction(keyCode, modifiers: modifiers)
            return
        }

        // Handle media key "key codes"
        if KeyCodeMapping.isMediaKey(keyCode) {
            pressMediaKey(keyCode)
            return
        }

        guard checkAccessibility() else { return }

        // An identical press still waiting at the back of the queue absorbs
        // this one, so a fast Dial turn of ⌘= steps shares one modifier hold
        // instead of queueing ~130 ms apiece.
        stateLock.lock()
        if let pending = pendingKeyPress, !pending.started, pending.ticket == keyboardTicket,
           pending.keyCode == keyCode, pending.modifiers == modifiers, pending.modifierSides == modifierSides {
            pending.count += 1
            stateLock.unlock()
            return
        }
        keyboardTicket &+= 1
        let press = PendingKeyPress(keyCode: keyCode, modifiers: modifiers, modifierSides: modifierSides, ticket: keyboardTicket)
        pendingKeyPress = press
        stateLock.unlock()

        // Run key simulation on dedicated queue
        keyboardQueue.async { [weak self] in
            guard let self = self else { return }

            self.stateLock.lock()
            press.started = true
            let repeats = press.count
            if self.pendingKeyPress === press { self.pendingKeyPress = nil }
            self.stateLock.unlock()

            self.postKeyPress(keyCode, modifiers: modifiers, modifierSides: modifierSides, repeats: repeats)
        }
    }

    /// One whole key press, on keyboardQueue. Work already running there calls
    /// this directly: pressKey would put the press behind everything waiting.
    private func postKeyPress(_ keyCode: CGKeyCode, modifiers: CGEventFlags, modifierSides: ModifierFlags? = nil, repeats: Int = 1) {
        // Read held modifiers at execution time (not dispatch time) to avoid
        // a race where holdModifier/releaseModifier changes heldModifiers between
        // the dispatch and actual execution.
        self.stateLock.lock()
        let currentHeldModifiers = self.heldModifiers
        self.stateLock.unlock()

        let modifiersToPress = modifiers.subtracting(currentHeldModifiers)
        let startingFlags = currentHeldModifiers

        #if DEBUG
        print("🎮 Pressing key: \(keyCode) with modifiers: \(modifiers.rawValue) (Simulating: \(modifiersToPress.rawValue))")
        print("   Current held modifiers: \(currentHeldModifiers.rawValue)")
        #endif

        var currentFlags = startingFlags

        // Helper to press modifier (side-aware via modifierSides)
        func pressMod(flag: CGEventFlags) {
            let key = InputSimulator.modifierVirtualKey(for: flag, sides: modifierSides)
            currentFlags.insert(flag)
			self.postKeyEvent(keyCode: key, keyDown: true, flags: currentFlags)
            usleep(Config.modifierPressDelay)
        }

        // Press modifier keys first (Command -> Shift -> Option -> Control)
        if modifiersToPress.contains(.maskCommand) { pressMod(flag: .maskCommand) }
        if modifiersToPress.contains(.maskShift)   { pressMod(flag: .maskShift) }
        if modifiersToPress.contains(.maskAlternate){ pressMod(flag: .maskAlternate) }
        if modifiersToPress.contains(.maskControl) { pressMod(flag: .maskControl) }

        // Small delay after modifiers
        if !modifiersToPress.isEmpty {
            usleep(Config.postModifierDelay)
        }

        // Press the main key with all flags active (repeated presses
        // that queued up meanwhile go out as quick taps)
        for index in 0..<repeats {
            if index > 0 { usleep(Config.burstKeyGap) }
            self.postKeyEvent(keyCode: keyCode, keyDown: true, flags: currentFlags)
            usleep(repeats > 1 ? Config.burstKeyPressDuration : Config.keyPressDuration)
            self.postKeyEvent(keyCode: keyCode, keyDown: false, flags: currentFlags)
        }

        // Small delay before releasing modifiers
        if !modifiersToPress.isEmpty {
            usleep(Config.preReleaseDelay)
        }

        // Helper to release modifier (side-aware — must match what we pressed)
        func releaseMod(flag: CGEventFlags) {
            let key = InputSimulator.modifierVirtualKey(for: flag, sides: modifierSides)
            currentFlags.remove(flag)
			self.postKeyEvent(keyCode: key, keyDown: false, flags: currentFlags)
            usleep(Config.modifierPressDelay)
        }

        // Release modifier keys (Control -> Option -> Shift -> Command)
        if modifiersToPress.contains(.maskControl) { releaseMod(flag: .maskControl) }
        if modifiersToPress.contains(.maskAlternate){ releaseMod(flag: .maskAlternate) }
        if modifiersToPress.contains(.maskShift)   { releaseMod(flag: .maskShift) }
        if modifiersToPress.contains(.maskCommand) { releaseMod(flag: .maskCommand) }

        #if DEBUG
        print("  ✅ Key sequence completed")
        #endif
    }

    private func sendUniversalControlKeyPress(
		_ keyCode: CGKeyCode,
		modifiers: CGEventFlags,
		modifierSides: ModifierFlags?
    ) -> Bool {
		if let modifierSides {
			return UniversalControlMouseRelay.shared.sendKeyPress(keyCode, modifiers: modifierSides)
		}
		return UniversalControlMouseRelay.shared.sendKeyPress(keyCode, modifiers: modifiers)
    }

    /// Posts a single key event
    private func postKeyEvent(keyCode: CGKeyCode, keyDown: Bool, flags: CGEventFlags = []) {
        // Use the configured source
        guard let event = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: keyDown) else {
            NSLog("[InputSimulator] Failed to create keyboard event for keyCode %d (keyDown=%d) - check Accessibility permissions", keyCode, keyDown ? 1 : 0)
            return
        }

        // Add special flags for arrow keys, function keys, etc.
        // These flags (Fn, NumPad) are required for apps like Rectangle to recognize shortcuts
        let specialFlags = specialKeyFlags(for: keyCode)
        var combinedFlags = flags.union(specialFlags)

        // When posting a modifier key itself (left/right Command, Option, Shift, Control),
        // the key-down event must carry its own modifier flag for macOS to register the key.
        // Posting kVK_Command without .maskCommand causes the OS to drop the modifier state.
        if keyDown {
            let ownFlag = KeyCodeMapping.modifierFlag(for: keyCode)
            if !ownFlag.isEmpty {
                combinedFlags.insert(ownFlag)
            }
        }

        // Always set flags explicitly to override any inherited state from the event source
        // (e.g., prevents Fn/Globe key from being inherited from HID system state)
        event.flags = combinedFlags

        // Post to HID tap
        keyboardEventPoster.postKeyboardEvent(event)
    }

    /// Holds a key down (for continuous actions)
    func keyDown(_ keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
        LatencyDiagnostics.mark("input.keyDown \(keyCode)")
		if let jump = PointerJump(rawValue: keyCode) {
			guard !shouldRelayUniversalControlAction() else { return }
			DispatchQueue.main.async { [weak self] in
				if let self { PointerJumpService.request(jump, simulator: self) }
			}
			return
		}
		if let control = CodexMicroControl(keyCode: keyCode) {
			codexMicroOutput.press(control)
			return
		}
        // Special-action markers never post or relay as key events (see pressKeyInternal).
        if KeyCodeMapping.isSpecialAction(keyCode) { return }
        if shouldRelayUniversalControlAction(),
           UniversalControlMouseRelay.shared.sendKeyDown(keyCode, modifiers: modifiers) {
            stateLock.withLock { heldOutputRoutes.keyPressed(keyCode, route: .remote) }
            return
        }
        stateLock.withLock { heldOutputRoutes.keyPressed(keyCode, route: .local) }

        if KeyCodeMapping.isMouseButton(keyCode) {
            mouseButtonDown(keyCode, modifiers: modifiers)
            return
        }

        if KeyCodeMapping.isScrollAction(keyCode) {
            performScrollAction(keyCode, modifiers: modifiers)
            return
        }

		if KeyCodeMapping.isMediaKey(keyCode) {
			mediaKeyEventPoster.postMediaKey(keyCode, keyDown: true)
			return
		}

        guard checkAccessibility() else { return }
        guard let source = eventSource else { return }
        
        stateLock.lock()
        let currentHeld = heldModifiers
        stateLock.unlock()

        // Combine modifiers with special key flags (Fn, NumPad for arrows, etc.)
        let specialFlags = specialKeyFlags(for: keyCode)
        let combinedModifiers = modifiers.union(currentHeld).union(specialFlags)

        if let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true) {
            event.flags = combinedModifiers
            event.post(tap: .cghidEventTap)
        } else {
            NSLog("[InputSimulator] Failed to create key-down event for keyCode %d - check Accessibility permissions", keyCode)
        }
    }

    /// Releases a held key
    func keyUp(_ keyCode: CGKeyCode) {
        LatencyDiagnostics.mark("input.keyUp \(keyCode)")
		if PointerJump(rawValue: keyCode) != nil { return }
		if let control = CodexMicroControl(keyCode: keyCode) {
			codexMicroOutput.release(control)
			return
		}
        // Special-action markers never post or relay as key events (see pressKeyInternal).
        if KeyCodeMapping.isSpecialAction(keyCode) { return }
        switch stateLock.withLock({ heldOutputRoutes.keyReleased(keyCode) }) {
        case .remote:
            // Never post a local key-up for a key this Mac never saw go down.
            _ = UniversalControlMouseRelay.shared.sendKeyUp(keyCode)
            return
        case .releasedOnPeer:
            return
        case .local:
            break
        case nil:
            if shouldRelayUniversalControlAction(),
               UniversalControlMouseRelay.shared.sendKeyUp(keyCode) {
                return
            }
        }

        if KeyCodeMapping.isMouseButton(keyCode) {
            mouseButtonUp(keyCode)
            return
        }

        // Scroll actions are fire-and-forget, nothing to release
        if KeyCodeMapping.isScrollAction(keyCode) {
            return
        }

		if KeyCodeMapping.isMediaKey(keyCode) {
			mediaKeyEventPoster.postMediaKey(keyCode, keyDown: false)
			return
		}

        guard checkAccessibility() else { return }
        guard let source = eventSource else { return }

        stateLock.lock()
        let currentHeld = heldModifiers
        stateLock.unlock()

        // Include special key flags on release as well
        let specialFlags = specialKeyFlags(for: keyCode)
        let combinedFlags = currentHeld.union(specialFlags)

        if let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) {
            event.flags = combinedFlags
            event.post(tap: .cghidEventTap)
        } else {
            NSLog("[InputSimulator] Failed to create key-up event for keyCode %d - check Accessibility permissions", keyCode)
        }
    }

    // MARK: - Modifier Management

    /// Starts holding a modifier (for bumper/trigger modifier mappings)
    func holdModifier(_ modifier: CGEventFlags) {
        if shouldRelayUniversalControlAction(),
           UniversalControlMouseRelay.shared.sendHoldModifier(modifier) {
            recordHeldModifier(modifier)
            return
        }

        guard checkAccessibility() else { return }
        guard let source = eventSource else { return }
		heldModifierPointerEventBridge?.startIfNeeded()

        stateLock.lock()
        defer { stateLock.unlock() }

		for mask in ModifierKeyEmissionPolicy.modifierMasks where modifier.contains(mask) {
            let key = mask.rawValue
            let count = modifierCounts[key] ?? 0
            modifierCounts[key] = count + 1

            if count == 0 {
				// First time this modifier is being held
				heldModifiers.insert(mask)
				if let vKey = ModifierKeyEmissionPolicy.defaultKeyCode(forRawMask: key) {
					modifierHeldKeyCodes[key] = vKey
					if let event = ModifierKeyEmissionPolicy.makeEvent(
						source: source,
						keyCode: vKey,
						keyDown: true,
						flags: heldModifiers
					) {
                        event.post(tap: .cghidEventTap)
                    } else {
                        NSLog("[InputSimulator] Failed to create modifier key-down event for mask 0x%llx - check Accessibility permissions", key)
                    }
                }
            }
        }
    }

    /// Stops holding a modifier
    func releaseModifier(_ modifier: CGEventFlags) {
        let routes = splitModifierRelease(modifier)
        if !routes.remote.isEmpty {
            _ = UniversalControlMouseRelay.shared.sendReleaseModifier(routes.remote)
            recordReleasedModifier(routes.remote)
        }
        let modifier = routes.local
        guard !modifier.isEmpty else { return }

        guard checkAccessibility() else { return }
        guard let source = eventSource else { return }

        stateLock.lock()
        defer { stateLock.unlock() }

		for mask in ModifierKeyEmissionPolicy.modifierMasks where modifier.contains(mask) {
            let key = mask.rawValue
            let count = modifierCounts[key] ?? 0
            guard count > 0 else {
                // Underflow protection: ignore release when count is already 0.
                // Also verify heldModifiers is consistent -- if the modifier is in
                // heldModifiers but count is 0, force-remove it to prevent stuck modifiers.
                if heldModifiers.contains(mask) {
                    NSLog("[InputSimulator] WARNING: modifier 0x%llx in heldModifiers but count is 0 — force-removing to prevent stuck modifier", key)
                    heldModifiers.remove(mask)
					let releaseKeyCode = modifierHeldKeyCodes[key] ?? ModifierKeyEmissionPolicy.defaultKeyCode(forRawMask: key)
					modifierHeldKeyCodes[key] = nil
					if let releaseKeyCode {
						if let event = ModifierKeyEmissionPolicy.makeEvent(
							source: source,
							keyCode: releaseKeyCode,
							keyDown: false,
							flags: heldModifiers
						) {
                            event.post(tap: .cghidEventTap)
                        }
                    }
                }
                continue
            }
            modifierCounts[key] = count - 1

            if count == 1 {
                // Last button holding this modifier released
                heldModifiers.remove(mask)
				let releaseKeyCode = modifierHeldKeyCodes[key] ?? ModifierKeyEmissionPolicy.defaultKeyCode(forRawMask: key)
				modifierHeldKeyCodes[key] = nil
				if let releaseKeyCode {
					if let event = ModifierKeyEmissionPolicy.makeEvent(
						source: source,
						keyCode: releaseKeyCode,
						keyDown: false,
						flags: heldModifiers
					) {
                        event.post(tap: .cghidEventTap)
                    } else {
                        NSLog("[InputSimulator] Failed to create modifier key-up event for mask 0x%llx - check Accessibility permissions", key)
                    }
                }
            }
        }
    }

    /// Holds a specific modifier key, preserving left/right side identity.
    ///
    /// Unlike `holdModifier(_:)` which takes a mask (so Left and Right Command collapse
    /// to `.maskCommand`), this posts the exact virtualKey passed in — so a button mapped
    /// to Right Command will actually emit kVK_RightCommand events to the OS.
    ///
    /// The internal reference count is keyed by mask, so holding Left Cmd then Right Cmd
    /// only emits one key-down. The first physical keycode is remembered and released
    /// when the final reference ends.
    func holdModifierKey(_ keyCode: CGKeyCode) {
        let mask = KeyCodeMapping.modifierFlag(for: keyCode)
        guard !mask.isEmpty else { return }

        if shouldRelayUniversalControlAction(),
           UniversalControlMouseRelay.shared.sendKeyDown(keyCode, modifiers: []) {
            // Remote side runs the same key-down path and will add the modifier flag
            // in postKeyEvent. Track locally so getHeldModifiers stays consistent.
			recordHeldModifierKey(keyCode)
            return
        }

        guard checkAccessibility() else { return }
        guard let source = eventSource else { return }
		heldModifierPointerEventBridge?.startIfNeeded()

        stateLock.lock()
        defer { stateLock.unlock() }

        let key = mask.rawValue
        let count = modifierCounts[key] ?? 0
        modifierCounts[key] = count + 1

        if count == 0 {
            heldModifiers.insert(mask)
			modifierHeldKeyCodes[key] = keyCode
			if let event = ModifierKeyEmissionPolicy.makeEvent(
				source: source,
				keyCode: keyCode,
				keyDown: true,
				flags: heldModifiers
			) {
                event.post(tap: .cghidEventTap)
            } else {
                NSLog("[InputSimulator] Failed to create modifier key-down event for keyCode %d - check Accessibility permissions", keyCode)
            }
        }
    }

    /// Releases a previously held specific modifier key, preserving left/right side identity.
    func releaseModifierKey(_ keyCode: CGKeyCode) {
        let mask = KeyCodeMapping.modifierFlag(for: keyCode)
        guard !mask.isEmpty else { return }

        let routes = splitModifierRelease(mask)
        if !routes.remote.isEmpty {
            _ = UniversalControlMouseRelay.shared.sendKeyUp(keyCode)
            recordReleasedModifier(mask)
            return
        }
        guard !routes.local.isEmpty else { return }

        guard checkAccessibility() else { return }
        guard let source = eventSource else { return }

        stateLock.lock()
        defer { stateLock.unlock() }

        let key = mask.rawValue
        let count = modifierCounts[key] ?? 0
        guard count > 0 else {
            // Underflow protection — mirrors releaseModifier behavior
            if heldModifiers.contains(mask) {
                NSLog("[InputSimulator] WARNING: modifier 0x%llx in heldModifiers but count is 0 — force-removing to prevent stuck modifier", key)
				heldModifiers.remove(mask)
				let releaseKeyCode = modifierHeldKeyCodes[key] ?? keyCode
				modifierHeldKeyCodes[key] = nil
				if let event = ModifierKeyEmissionPolicy.makeEvent(
					source: source,
					keyCode: releaseKeyCode,
					keyDown: false,
					flags: heldModifiers
				) {
                    event.post(tap: .cghidEventTap)
                }
            }
            return
        }
        modifierCounts[key] = count - 1

        if count == 1 {
            heldModifiers.remove(mask)
			let releaseKeyCode = modifierHeldKeyCodes[key] ?? keyCode
			modifierHeldKeyCodes[key] = nil
			if let event = ModifierKeyEmissionPolicy.makeEvent(
				source: source,
				keyCode: releaseKeyCode,
				keyDown: false,
				flags: heldModifiers
			) {
                event.post(tap: .cghidEventTap)
            } else {
                NSLog("[InputSimulator] Failed to create modifier key-up event for keyCode %d - check Accessibility permissions", keyCode)
            }
        }
    }

    /// Checks if we are currently holding the specified modifiers via controller
    func isHoldingModifiers(_ modifier: CGEventFlags) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return !modifier.isEmpty && heldModifiers.contains(modifier)
    }

    /// Returns the currently held modifier flags
    func getHeldModifiers() -> CGEventFlags {
        stateLock.lock()
        defer { stateLock.unlock() }
        return heldModifiers
    }

    /// Releases all held modifiers.
    /// Performs all state mutation and event posting under a single lock acquisition
    /// to prevent races between reading state and resetting counts.
    func releaseAllModifiers() {
        if shouldRelayUniversalControlAction() {
            _ = UniversalControlMouseRelay.shared.sendReleaseAllModifiers()
        }
        // Peer holds are released (or the session that owned them is gone);
        // holds made on this Mac before a handoff still need local key-ups below.
        stateLock.withLock { forgetRemoteModifierHoldsLocked(heldOutputRoutes.clearRemoteModifiers()) }

        guard let source = eventSource else { return }

        stateLock.lock()
        defer { stateLock.unlock() }

        // Post key-up events for each modifier that is currently held
		for mask in ModifierKeyEmissionPolicy.modifierMasks where heldModifiers.contains(mask) {
            let key = mask.rawValue
            heldModifiers.remove(mask)
			let releaseKeyCode = modifierHeldKeyCodes[key] ?? ModifierKeyEmissionPolicy.defaultKeyCode(forRawMask: key)
			modifierHeldKeyCodes[key] = nil
			if let releaseKeyCode {
				if let event = ModifierKeyEmissionPolicy.makeEvent(
					source: source,
					keyCode: releaseKeyCode,
					keyDown: false,
					flags: heldModifiers
				) {
                    event.post(tap: .cghidEventTap)
                } else {
                    NSLog("[InputSimulator] Failed to create modifier key-up event for mask 0x%llx during releaseAll", key)
                }
            }
        }

        // Reset all counts to zero
        for key in modifierCounts.keys {
            modifierCounts[key] = 0
        }
		modifierHeldKeyCodes.removeAll()
        heldModifiers = []
    }

    private func recordHeldModifier(_ modifier: CGEventFlags) {
        stateLock.lock()
        defer { stateLock.unlock() }

		for mask in ModifierKeyEmissionPolicy.modifierMasks where modifier.contains(mask) {
            let key = mask.rawValue
			heldOutputRoutes.modifierPressedRemotely(mask: key)
			let count = modifierCounts[key] ?? 0
			modifierCounts[key] = count + 1
			if count == 0, let vKey = ModifierKeyEmissionPolicy.defaultKeyCode(forRawMask: key) {
				modifierHeldKeyCodes[key] = vKey
			}
			heldModifiers.insert(mask)
		}
    }

    private func recordHeldModifierKey(_ keyCode: CGKeyCode) {
		let modifier = KeyCodeMapping.modifierFlag(for: keyCode)
		stateLock.lock()
		defer { stateLock.unlock() }

		for mask in ModifierKeyEmissionPolicy.modifierMasks where modifier.contains(mask) {
			let key = mask.rawValue
			heldOutputRoutes.modifierPressedRemotely(mask: key)
			let count = modifierCounts[key] ?? 0
			modifierCounts[key] = count + 1
			if count == 0 {
				modifierHeldKeyCodes[key] = keyCode
			}
            heldModifiers.insert(mask)
        }
    }

    private func recordReleasedModifier(_ modifier: CGEventFlags) {
        stateLock.lock()
        defer { stateLock.unlock() }

		for mask in ModifierKeyEmissionPolicy.modifierMasks where modifier.contains(mask) {
            let key = mask.rawValue
            let count = modifierCounts[key] ?? 0
            if count <= 1 {
                modifierCounts[key] = 0
				modifierHeldKeyCodes[key] = nil
                heldModifiers.remove(mask)
            } else {
                modifierCounts[key] = count - 1
            }
        }
    }

    /// Splits a modifier release by the route each mask was held on. A mask
    /// whose peer hold was already released there lands in neither.
    private func splitModifierRelease(_ modifier: CGEventFlags) -> (local: CGEventFlags, remote: CGEventFlags) {
        let relaying = shouldRelayUniversalControlAction()
        stateLock.lock()
        defer { stateLock.unlock() }
        var local = CGEventFlags()
        var remote = CGEventFlags()
		for mask in ModifierKeyEmissionPolicy.modifierMasks where modifier.contains(mask) {
            let route = heldOutputRoutes.modifierReleaseRoute(
                mask: mask.rawValue,
                totalCount: modifierCounts[mask.rawValue] ?? 0,
                relaying: relaying
            )
            switch route {
            case .remote: remote.insert(mask)
            case .local: local.insert(mask)
            case .releasedOnPeer: break
            }
        }
        return (local, remote)
    }

    /// Drops forgotten peer holds from the shared counts. Requires stateLock.
    private func forgetRemoteModifierHoldsLocked(_ remoteCounts: [UInt64: Int]) {
        for (key, remoteCount) in remoteCounts {
            let remaining = max(0, (modifierCounts[key] ?? 0) - remoteCount)
            modifierCounts[key] = remaining
            if remaining == 0 {
                modifierHeldKeyCodes[key] = nil
                heldModifiers.remove(CGEventFlags(rawValue: key))
            }
        }
    }

    /// Releases on the peer every key and modifier still held there. Called
    /// before a relay session ends, while the peer still accepts our input.
    private func releaseRemoteRoutedOutputs() {
        let held = stateLock.withLock { heldOutputRoutes.takeRemoteHolds() }
        for keyCode in held.keys {
            _ = UniversalControlMouseRelay.shared.sendKeyUp(keyCode)
        }
        guard !held.modifierCounts.isEmpty else { return }
        _ = UniversalControlMouseRelay.shared.sendReleaseAllModifiers()
        stateLock.withLock { forgetRemoteModifierHoldsLocked(held.modifierCounts) }
    }

    // MARK: - Mouse Button State

    /// Tracks currently held mouse buttons to determine if moving should be a drag
    private var heldMouseButtons: Set<CGMouseButton> = []

    /// Thread-safe check if left mouse button is currently held
    var isLeftMouseButtonHeld: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return heldMouseButtons.contains(.left)
    }

    /// Tracks click timing for double/triple click detection
    private var lastClickTime: [CGMouseButton: Date] = [:]
    private var clickCounts: [CGMouseButton: Int64] = [:]

    /// Monotonically increasing mouse event number shared across mouseDown/mouseDragged/mouseUp.
    /// Real hardware assigns the same event number to a mouseDown and its matching mouseUp, with
    /// all intervening mouseDragged events also sharing that number. System tools like screencapture
    /// use this field to correlate a down-drag-up sequence into a single continuous gesture.
    private var mouseEventNumber: Int64 = 0

    /// Tracks sub-pixel movement residuals to prevent quantization stickiness
    private var residualMovement: CGPoint = .zero

    /// Tracked cursor position for Accessibility Zoom compatibility
    /// When zoom is active, reading cursor position from the system can return transformed
    /// coordinates that cause "reset" behavior. We track position internally instead.
    private var trackedCursorPosition: CGPoint?
    /// Last time we synced the tracked position with the system (for drift correction)
    private var lastCursorSyncTime: CFAbsoluteTime = 0
    /// Last time moveMouse was called (to detect inactivity and clear tracked position)
    private var lastMouseMoveTime: CFAbsoluteTime = 0
    /// True after controller movement crosses a local edge and is being relayed
    /// to the Mac Studio.
    private var universalControlRelayActive = false
    /// Local edge point where the current remote relay session started.
    private var universalControlRelayEdgePoint: CGPoint?
    private var universalControlRelayStartedAt: CFAbsoluteTime?
    private var lastUniversalControlRelayDebugLog: CFAbsoluteTime = 0

    /// Clears the relay-session fields under stateLock. Writes happen on
    /// mouseQueue, but shouldRelayUniversalControlAction() reads
    /// universalControlRelayActive from other queues, so unsynchronized
    /// writes would be a data race.
    private func deactivateUniversalControlRelaySession() {
        stateLock.lock()
        universalControlRelayActive = false
        universalControlRelayEdgePoint = nil
        universalControlRelayStartedAt = nil
        stateLock.unlock()
    }

    private func shouldRelayUniversalControlAction() -> Bool {
        stateLock.lock()
        let active = universalControlRelayActive
        stateLock.unlock()
		return active
			&& UniversalControlMouseRelay.shared.canSendToRemote
			&& UniversalControlMouseRelay.shared.hasReceivedRemoteCursorStatus
    }

    /// Cached union of all screen frames
    private var cachedScreenBounds: CGRect?
    /// Cached primary display height
    private var cachedPrimaryHeight: CGFloat?
    /// Cached accessibility state
    private var isAccessibilityTrusted: Bool = false
    
    /// Reusable event source for warp suppression interval (avoids creating one per frame)
    private let warpEventSource: CGEventSource?

    init(
		codexMicroOutput: any CodexMicroOutputProtocol = CodexMicroBridgeService.shared,
		mediaKeyEventPoster: any MediaKeyEventPosting = SystemMediaKeyEventPoster(),
		keyboardEventPoster: any KeyboardEventPosting = SystemKeyboardEventPoster(),
		clipboard: ClipboardRestoreSession = .shared,
		isAccessibilityTrusted: Bool = AXIsProcessTrusted()
	) {
		self.codexMicroOutput = codexMicroOutput
		self.mediaKeyEventPoster = mediaKeyEventPoster
		self.keyboardEventPoster = keyboardEventPoster
		self.clipboard = clipboard
        // .hidSystemState simulates hardware-level events, which are often more reliable for system shortcuts
        eventSource = CGEventSource(stateID: .hidSystemState)

        // Pre-create a combined-session event source with suppression disabled.
        // This avoids creating a new CGEventSource on every mouse move frame (120Hz).
        let warpSource = CGEventSource(stateID: .combinedSessionState)
        warpSource?.localEventsSuppressionInterval = 0.0
        warpEventSource = warpSource
		heldModifierPointerEventBridge = HeldModifierPointerEventBridge(heldModifiers: { [weak self] in
			guard let self, !self.shouldRelayUniversalControlAction() else { return [] }
			return self.getHeldModifiers()
		})

        // Check accessibility once on init
        self.isAccessibilityTrusted = isAccessibilityTrusted

        // Listen for screen changes to invalidate cache
        screenChangeObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.stateLock.lock()
            self.cachedScreenBounds = nil
            self.cachedPrimaryHeight = nil
            self.stateLock.unlock()
        }
    }

    deinit {
		heldModifierPointerEventBridge?.stop()
        if let token = screenChangeObserver {
            NotificationCenter.default.removeObserver(token)
        }
        if hidSystemConnection != 0 {
            IOServiceClose(hidSystemConnection)
        }
    }

    /// Check if we can post events (using cached state).
    /// Locked: called from keyboardQueue, mouseQueue, and callers' threads.
    /// Safe to lock here — every caller invokes this before taking stateLock.
    private func checkAccessibility() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        if !isAccessibilityTrusted {
            // Re-check just in case user granted it recently
            isAccessibilityTrusted = AXIsProcessTrusted()
        }
        return isAccessibilityTrusted
    }

    /// Ensures screen bounds and height are cached. Must be called with stateLock held.
    private func ensureScreenCache() -> (CGRect, CGFloat) {
        if let bounds = cachedScreenBounds, let height = cachedPrimaryHeight {
            return (bounds, height)
        }

        // Use CoreGraphics APIs which are thread-safe (no main thread requirement)
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        var validFrame = CGRect.null

        // Get all active displays via CoreGraphics instead of NSScreen.screens
        var displayCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &displayCount)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetActiveDisplayList(displayCount, &displays, &displayCount)

        for display in displays {
            let displayBounds = CGDisplayBounds(display)
            validFrame = validFrame.union(displayBounds)
        }

        cachedScreenBounds = validFrame
        cachedPrimaryHeight = primaryHeight
        return (validFrame, primaryHeight)
    }

    // MARK: - Mouse Simulation

    /// Moves the mouse cursor by a delta
    func moveMouse(dx: CGFloat, dy: CGFloat) {
        // Dispatch to dedicated mouse queue
        mouseQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.checkAccessibility() else { return }
            guard let source = self.eventSource else { return }

            // Apply new delta to residual
            let totalDx = dx + self.residualMovement.x
            let totalDy = dy + self.residualMovement.y

            // Calculate integer pixels to move (rounding to nearest)
            let moveX = round(totalDx)
            let moveY = round(totalDy)

            // Update residual (keep the sub-pixel part)
            self.residualMovement = CGPoint(x: totalDx - moveX, y: totalDy - moveY)

            // If no pixel-level movement, skip to preserve residual for next frame
            if moveX == 0 && moveY == 0 { return }

            // Single lock acquisition for all state
            self.stateLock.lock()
            let heldButtons = self.heldMouseButtons
            let eventNumber = self.mouseEventNumber
            let (bounds, primaryDisplayHeight) = self.ensureScreenCache()

            // Use tracked position if available, otherwise sync from system
            // This prevents Accessibility Zoom coordinate transformations from causing
            // cursor "reset" behavior when reading position each frame
            let now = CFAbsoluteTimeGetCurrent()
            let zoomActive = Self.isZoomCurrentlyActive()

            // Pointer-lock (FPS) relative mode: bypass the tracked/clamped absolute
            // path entirely so aiming never dies at a screen edge. Tracking is
            // cleared so absolute mode re-syncs from the system on exit.
            if self.shouldUseRelativeMouseMovementLocked(now: now, zoomActive: zoomActive) {
                self.trackedCursorPosition = nil
                self.lastMouseMoveTime = now
                self.stateLock.unlock()
                self.postRelativeMouseMove(
                    dx: Int(moveX),
                    dy: Int(moveY),
                    heldButtons: heldButtons,
                    eventNumber: eventNumber
                )
                return
            }

            let currentCGPoint: CGPoint

            // If there's been no movement for 2+ seconds, clear tracked position
            // This ensures we re-sync if user moved cursor with physical trackpad
            if now - self.lastMouseMoveTime > 2.0 {
                self.trackedCursorPosition = nil
            }
            self.lastMouseMoveTime = now

            if let tracked = self.trackedCursorPosition {
                // When zoom is active, always use tracked position (never sync during movement)
                // When zoom is inactive, sync every 0.5s for drift correction
                if zoomActive || now - self.lastCursorSyncTime < 0.5 {
                    currentCGPoint = tracked
                } else {
                    // Zoom inactive and timeout expired - sync from system
                    if let locationEvent = CGEvent(source: nil) {
                        currentCGPoint = locationEvent.location
                    } else {
                        let nsLocation = NSEvent.mouseLocation
                        currentCGPoint = CGPoint(
                            x: nsLocation.x,
                            y: primaryDisplayHeight - nsLocation.y
                        )
                    }
                    self.lastCursorSyncTime = now
                }
            } else {
                // No tracked position - sync from system (first movement or after inactivity)
                if let locationEvent = CGEvent(source: nil) {
                    currentCGPoint = locationEvent.location
                } else {
                    let nsLocation = NSEvent.mouseLocation
                    currentCGPoint = CGPoint(
                        x: nsLocation.x,
                        y: primaryDisplayHeight - nsLocation.y
                    )
                }
                self.lastCursorSyncTime = now
            }

            self.stateLock.unlock()

            let newX = currentCGPoint.x + moveX
            let newY = currentCGPoint.y + moveY

            // Determine event type based on held buttons (drag if button held)
            let eventType: CGEventType
            let mouseButton: CGMouseButton

            if heldButtons.contains(.left) {
                eventType = .leftMouseDragged
                mouseButton = .left
            } else if heldButtons.contains(.right) {
                eventType = .rightMouseDragged
                mouseButton = .right
            } else if heldButtons.contains(.center) {
                eventType = .otherMouseDragged
                mouseButton = .center
            } else {
                eventType = .mouseMoved
                mouseButton = .left // Default for move events
            }

            // Clamp to valid local screen bounds for local targeting.
            let clampedX = max(bounds.minX, min(bounds.maxX - 1, newX))
            let clampedY = max(bounds.minY, min(bounds.maxY - 1, newY))
            let isDrag = eventType != .mouseMoved
			let proposedPoint = CGPoint(x: newX, y: newY)
			let clampedPoint = CGPoint(x: clampedX, y: clampedY)

			let relayConfirmationTimedOut = UniversalControlRelaySessionPolicy.shouldCancelForMissingInitialCursorStatus(
				sessionActive: self.universalControlRelayActive,
				hasReceivedCursorStatus: UniversalControlMouseRelay.shared.hasReceivedRemoteCursorStatus,
				elapsedSinceStart: self.universalControlRelayStartedAt.map { now - $0 }
			)

			let canContinueRemoteHandoff = UniversalControlMouseRelay.shared.canStartRemoteHandoff
			if (zoomActive || isDrag || !canContinueRemoteHandoff || relayConfirmationTimedOut), self.universalControlRelayActive {
                self.releaseRemoteRoutedOutputs()
                self.deactivateUniversalControlRelaySession()
				if relayConfirmationTimedOut {
					UniversalControlMouseRelay.shared.suppressRemoteHandoff(reason: "no authenticated cursor status")
				}
                UniversalControlMouseRelay.shared.cancelUnconfirmedRemoteSession()
            }

			let canStartRemoteHandoff = UniversalControlMouseRelay.shared.canStartRemoteHandoff
			let localEventPoint = UniversalControlRelayLocalMousePolicy.eventPoint(
				proposed: proposedPoint,
				clamped: clampedPoint,
				zoomActive: zoomActive,
				isDrag: isDrag,
				relayCanHandleEdge: canStartRemoteHandoff || self.universalControlRelayActive
			)
			self.logUniversalControlRelayCandidateIfNeeded(
				current: currentCGPoint,
				proposed: proposedPoint,
				delta: CGPoint(x: moveX, y: moveY),
				zoomActive: zoomActive,
				isDrag: isDrag,
				canSendToRemote: canStartRemoteHandoff
			)

            if !zoomActive && !isDrag && canStartRemoteHandoff {
                let handoffDecision = UniversalControlMouseRelay.shared.handoffDecision(
                    current: currentCGPoint,
					proposed: proposedPoint,
                    delta: CGPoint(x: moveX, y: moveY)
                )
                let movingPastLocalEdge = handoffDecision != nil
                let keepRelaying = self.universalControlRelayActive

                if movingPastLocalEdge || keepRelaying {
                    if !self.universalControlRelayActive, let handoffDecision {
                        self.universalControlRelayEdgePoint = handoffDecision.localEdgePoint
                        UniversalControlMouseRelay.shared.beginRemoteSession(zone: handoffDecision.zone)
                        UniversalControlMouseRelay.shared.showLocalHandoffPortal(for: handoffDecision)
                    }
                    if keepRelaying,
                       UniversalControlMouseRelay.shared.shouldReturnFromRemote(
                           dx: Int(moveX),
                           dy: Int(moveY)
                       ) {
                        self.releaseRemoteRoutedOutputs()
                        self.deactivateUniversalControlRelaySession()
                        UniversalControlMouseRelay.shared.endRemoteSession()
                    } else {
                        if UniversalControlMouseRelay.shared.sendMove(dx: Int(moveX), dy: Int(moveY)) {
							self.stateLock.lock()
							self.universalControlRelayActive = true
							if self.universalControlRelayStartedAt == nil {
								self.universalControlRelayStartedAt = now
							}
							self.stateLock.unlock()
								if UniversalControlRelaySessionPolicy.shouldRouteMovementToRemote(
									sessionActive: self.universalControlRelayActive,
									hasReceivedCursorStatus: UniversalControlMouseRelay.shared.hasReceivedRemoteCursorStatus
								) {
									let edgePoint = self.universalControlRelayEdgePoint ?? CGPoint(x: clampedX, y: clampedY)
									self.stateLock.lock()
									self.trackedCursorPosition = edgePoint
									self.stateLock.unlock()
									Self.updateSharedTrackedPosition(
										edgePoint,
										delta: CGPoint(x: moveX, y: moveY)
									)
									TelemetryService.shared.recordContinuousPointerActivity()
									return
								}
						} else {
							self.releaseRemoteRoutedOutputs()
							self.deactivateUniversalControlRelaySession()
                            UniversalControlMouseRelay.shared.cancelUnconfirmedRemoteSession()
                        }
                    }
                }
            }

            // CGWarpMouseCursorPosition was previously called here every frame for
            // non-drag moves, but profiling showed it consumed 98.7% of mouse-queue
            // CPU time (synchronous Mach IPC to WindowServer, ~4.9ms per call at 120Hz).
            // The event posted below already moves the cursor to the correct location,
            // making the warp redundant.
            // The suppression interval is still set to prevent 250ms cursor freeze
            // if other code paths (e.g., warpMouseTo) trigger a warp.
            if !isDrag {
                self.warpEventSource?.localEventsSuppressionInterval = 0.0
            }

			let localAppliedDelta = UniversalControlRelayLocalMousePolicy.appliedDelta(
				from: currentCGPoint,
				to: localEventPoint
			)
			let localDeltaX = Int(localAppliedDelta.x.rounded())
			let localDeltaY = Int(localAppliedDelta.y.rounded())
			let localTrackedPoint = UniversalControlRelayLocalMousePolicy.trackedPoint(
				clamped: clampedPoint
			)
			let localTrackedDelta = UniversalControlRelayLocalMousePolicy.appliedDelta(
				from: currentCGPoint,
				to: localTrackedPoint
			)

			// Update tracked position to avoid reading back transformed coordinates.
			// Track the local in-bounds point, even if an off-edge event is posted to
			// let macOS/remote handoff cross screens.
            self.stateLock.lock()
			self.trackedCursorPosition = localTrackedPoint
            self.stateLock.unlock()

            // Update shared position for other services (e.g., ActionFeedbackIndicator)
            // Pass the movement delta for relative positioning during zoom
			Self.updateSharedTrackedPosition(localTrackedPoint, delta: localTrackedDelta)

            // If Accessibility Zoom is active, tell it to focus on the new cursor position
            // This helps the zoom viewport follow the cursor movement
            if zoomActive {
				var focusRect = CGRect(x: localEventPoint.x - 1, y: localEventPoint.y - 1, width: 2, height: 2)
                UAZoomChangeFocus(&focusRect, nil, UAZoomChangeFocusType(kUAZoomFocusTypeOther))
            }

            // During zoom, drags/buttons force cursor position through IOHID.
            // Plain movement remains CGEvent-based; IOHID relative movement
            // gets trapped on the local Universal Control edge.
            let dragCategory: ZoomMouseEventPolicy.MouseEventCategory = isDrag ? .drag : .move
            var postedViaHID = false
            if ZoomMouseEventPolicy.shouldUseIOHIDPostEvent(zoomActive: zoomActive, category: dragCategory) {
                let setCursorPosition = ZoomMouseEventPolicy.shouldSetCursorPositionInIOHIDEvent(
                    zoomActive: zoomActive,
                    category: dragCategory
                )
                if isDrag {
                    postedViaHID = self.postMouseDragViaHID(
						at: localEventPoint,
                        button: mouseButton,
						dx: localDeltaX,
						dy: localDeltaY,
                        eventNumber: eventNumber,
                        setCursorPosition: setCursorPosition
                    )
                } else {
                    postedViaHID = self.postMouseMoveViaHID(
                        at: currentCGPoint,
                        dx: Int(moveX),
                        dy: Int(moveY)
                    )
                }
            }

			if postedViaHID && (localDeltaX != 0 || localDeltaY != 0) {
				TelemetryService.shared.recordContinuousPointerActivity()
			}
            if !postedViaHID {
                if let event = CGEvent(
                    mouseEventSource: source,
                    mouseType: eventType,
					mouseCursorPosition: localEventPoint,
                    mouseButton: mouseButton
                ) {
                    // Set delta fields for Accessibility Zoom viewport panning
					event.setIntegerValueField(.mouseEventDeltaX, value: Int64(localDeltaX))
					event.setIntegerValueField(.mouseEventDeltaY, value: Int64(localDeltaY))
                    // For drag events, set the same event number as the originating mouseDown
                    // and pressure so system tools (screencapture, etc.) recognize the drag
                    // as part of a continuous down-drag-up gesture.
                    if isDrag {
                        event.setIntegerValueField(.mouseEventNumber, value: eventNumber)
                        event.setDoubleValueField(.mouseEventPressure, value: 1.0)
                    }
                    event.post(tap: .cghidEventTap)
					if localDeltaX != 0 || localDeltaY != 0 {
						TelemetryService.shared.recordContinuousPointerActivity()
					}
                } else {
                    NSLog("[InputSimulator] Failed to create mouse move event - check Accessibility permissions")
                }
            }
        }
    }

    private func logUniversalControlRelayCandidateIfNeeded(
        current: CGPoint,
        proposed: CGPoint,
        delta: CGPoint,
        zoomActive: Bool,
        isDrag: Bool,
        canSendToRemote: Bool
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        stateLock.lock()
        guard now - lastUniversalControlRelayDebugLog > 1 else {
            stateLock.unlock()
            return
        }
        lastUniversalControlRelayDebugLog = now
        let active = universalControlRelayActive
        stateLock.unlock()

        NSLog(
            "[InputSimulator] UC relay candidate current=%d,%d proposed=%d,%d delta=%d,%d zoom=%@ drag=%@ canSend=%@ active=%@",
            Int(current.x),
            Int(current.y),
            Int(proposed.x),
            Int(proposed.y),
            Int(delta.x),
            Int(delta.y),
            zoomActive ? "true" : "false",
            isDrag ? "true" : "false",
            canSendToRemote ? "true" : "false",
            active ? "true" : "false"
        )
    }

    /// Moves the mouse cursor by posting relative delta fields.
    /// This lets macOS apply its native pointer acceleration, matching real trackpad feel.
    func moveMouseNative(dx: Int, dy: Int) {
        mouseQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.checkAccessibility() else { return }
            guard dx != 0 || dy != 0 else { return }

            self.stateLock.lock()
            let heldButtons = self.heldMouseButtons
            let eventNumber = self.mouseEventNumber
            self.stateLock.unlock()

            let eventType: CGEventType
            let mouseButton: CGMouseButton
            if heldButtons.contains(.left) {
                eventType = .leftMouseDragged
                mouseButton = .left
            } else if heldButtons.contains(.right) {
                eventType = .rightMouseDragged
                mouseButton = .right
            } else if heldButtons.contains(.center) {
                eventType = .otherMouseDragged
                mouseButton = .center
            } else {
                eventType = .mouseMoved
                mouseButton = .left
            }

            // Get current cursor position for the event location
            let cursorPos: CGPoint
            if let locEvent = CGEvent(source: nil) {
                cursorPos = locEvent.location
            } else {
                let ns = NSEvent.mouseLocation
                let screenH = NSScreen.main?.frame.height ?? 1080
                cursorPos = CGPoint(x: ns.x, y: screenH - ns.y)
            }

            var postedViaHID = false
            let category: ZoomMouseEventPolicy.MouseEventCategory = eventType == .mouseMoved ? .move : .drag
            let zoomActive = Self.isZoomCurrentlyActive()

            if ZoomMouseEventPolicy.shouldUseIOHIDPostEvent(zoomActive: zoomActive, category: category) {
                if eventType == .mouseMoved {
                    postedViaHID = self.postMouseMoveViaHID(at: cursorPos, dx: dx, dy: dy)
                } else {
                    postedViaHID = self.postMouseDragViaHID(
                        at: cursorPos,
                        button: mouseButton,
                        dx: dx,
                        dy: dy,
                        eventNumber: eventNumber,
                        setCursorPosition: ZoomMouseEventPolicy.shouldSetCursorPositionInIOHIDEvent(
                            zoomActive: zoomActive,
                            category: category
                        )
                    )
                }
            }

			guard !postedViaHID else {
				TelemetryService.shared.recordContinuousPointerActivity()
				return
			}

            guard let event = CGEvent(
                mouseEventSource: self.eventSource,
                mouseType: eventType,
                mouseCursorPosition: cursorPos,
                mouseButton: mouseButton
            ) else {
                NSLog("[InputSimulator] Failed to create native mouse move event - check Accessibility permissions")
                return
            }

            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx))
            event.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy))
            // For drag events, set the same event number as the originating mouseDown
            // and pressure so system tools (screencapture, etc.) recognize the drag.
            if eventType != .mouseMoved {
                event.setIntegerValueField(.mouseEventNumber, value: eventNumber)
                event.setDoubleValueField(.mouseEventPressure, value: 1.0)
            }
            event.post(tap: .cghidEventTap)
			TelemetryService.shared.recordContinuousPointerActivity()
        }
    }

    /// Warps the mouse cursor to an absolute position (Quartz coordinates) and resets tracking.
    /// Used after swipe typing ends to move the real cursor to where the swipe cursor was.
    func warpMouseTo(point: CGPoint) {
        mouseQueue.async { [weak self] in
            guard let self = self else { return }
            self.warpEventSource?.localEventsSuppressionInterval = 0.0
            _ = CGWarpMouseCursorPosition(point)
            self.stateLock.lock()
            self.trackedCursorPosition = point
            let now = CFAbsoluteTimeGetCurrent()
            self.lastMouseMoveTime = now
            self.lastCursorSyncTime = now
            self.stateLock.unlock()
        }
    }

    /// Accumulated scroll delta for Accessibility Zoom (Control+scroll -> keyboard shortcut conversion)
    private var accessibilityZoomAccumulator: CGFloat = 0
    /// Threshold for triggering a zoom step (in scroll pixels)
    private let accessibilityZoomThreshold: CGFloat = 10.0
    /// Last time we sent a zoom keyboard shortcut (for rate limiting)
    private var lastAccessibilityZoomTime: Date = .distantPast
    /// Minimum interval between zoom keyboard shortcuts
    private let accessibilityZoomMinInterval: TimeInterval = 0.05
    /// Counter for Control+scroll zoom attempts
    private var zoomAttemptCount: Int = 0
    /// Whether we've ever seen zoom level above 1.0 (proves shortcuts are working)
    private var hasEverSeenZoomActive: Bool = false
    /// Whether we've already shown the keyboard shortcuts warning
    private var hasShownZoomKeyboardShortcutWarning: Bool = false

    /// Scrolls by a delta
    func scroll(event scrollEvent: ScrollEvent) {
        let dx = scrollEvent.dx
        let dy = scrollEvent.dy
        let phase = scrollEvent.phase
        let momentumPhase = scrollEvent.momentumPhase
        let isContinuous = scrollEvent.isContinuous
        let flags = scrollEvent.flags

        if shouldRelayUniversalControlAction(),
           UniversalControlMouseRelay.shared.sendScroll(
                dx: dx,
                dy: dy,
                phase: phase,
                momentumPhase: momentumPhase,
                isContinuous: isContinuous,
                flags: flags
           ) {
			if dx != 0 || dy != 0 {
				TelemetryService.shared.recordContinuousPointerActivity()
			}
            return
        }

        // Check if Control is held - if so, convert to Accessibility Zoom keyboard shortcuts
        // macOS Accessibility Zoom doesn't respond to synthetic Control+scroll events,
        // but does respond to Option+Command+Plus/Minus keyboard shortcuts
        if flags.contains(.maskControl) && dy != 0 {
            handleAccessibilityZoom(dy: dy)
            return
        }

        mouseQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.checkAccessibility() else { return }

            if let event = CGEvent(
                scrollWheelEvent2Source: self.eventSource,
                units: .pixel,
                wheelCount: 2,
                wheel1: Int32(dy),
                wheel2: Int32(dx),
                wheel3: 0
            ) {
                if isContinuous {
                    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                    event.setIntegerValueField(.scrollWheelEventInstantMouser, value: 0)
                    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
                    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
                    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy))
                    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(dx))
                }
                if let phase {
                    event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
                }
                if let momentumPhase {
                    event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentumPhase.rawValue))
                }
                // Set modifier flags on the scroll event (excluding Control which was handled above)
                let scrollFlags = flags.subtracting(.maskControl)
                if scrollFlags.rawValue != 0 {
                    event.flags = event.flags.union(scrollFlags)
                }
                event.post(tap: .cghidEventTap)
				if Int32(dx) != 0 || Int32(dy) != 0 || (isContinuous && (dx != 0 || dy != 0)) {
					TelemetryService.shared.recordContinuousPointerActivity()
				}
            } else {
                NSLog("[InputSimulator] Failed to create scroll wheel event - check Accessibility permissions")
            }
        }
    }

    /// Handles Accessibility Zoom by converting Control+scroll to Option+Command+Plus/Minus.
    /// Protected by stateLock to prevent data races on accumulator and zoom detection state
    /// when called concurrently from multiple threads via scroll().
    private func handleAccessibilityZoom(dy: CGFloat) {
        stateLock.lock()

        // Accumulate scroll delta
        accessibilityZoomAccumulator += dy

        // Check if we've accumulated enough for a zoom step
        guard abs(accessibilityZoomAccumulator) >= accessibilityZoomThreshold else {
            stateLock.unlock()
            return
        }

        // Rate limit keyboard shortcut sending
        let now = Date()
        guard now.timeIntervalSince(lastAccessibilityZoomTime) >= accessibilityZoomMinInterval else {
            stateLock.unlock()
            return
        }

        // Determine zoom direction: positive dy = scroll up = zoom in
        let zoomIn = accessibilityZoomAccumulator > 0

        // Reset accumulator
        accessibilityZoomAccumulator = 0
        lastAccessibilityZoomTime = now

        // Check if zoom is working before sending shortcut
        // If we've ever seen zoom active (level > 1.0 or UAZoomEnabled), shortcuts work
        if !hasEverSeenZoomActive {
            if UAZoomEnabled() || getCurrentZoomLevel() > 1.001 {
                hasEverSeenZoomActive = true
            } else if !hasShownZoomKeyboardShortcutWarning {
                zoomAttemptCount += 1
                // After 5 attempts with no zoom activity, show warning and stop sending shortcuts
                if zoomAttemptCount >= 5 {
                    hasShownZoomKeyboardShortcutWarning = true
                    stateLock.unlock()
                    showZoomKeyboardShortcutWarning()
                    return // Don't send shortcuts that won't work
                }
            } else {
                // Warning was already shown and zoom still not working - don't send shortcuts
                stateLock.unlock()
                return
            }
        }

        stateLock.unlock()

        // Send zoom keyboard shortcut on keyboard queue
        // Option+Command+= (zoom in) or Option+Command+- (zoom out)
        noteKeyboardWork()
        keyboardQueue.async { [weak self] in
            guard let self = self else { return }
			guard self.checkAccessibility() else { return }

            // kVK_ANSI_Equal = 0x18 = 24, kVK_ANSI_Minus = 0x1B = 27
            let keyCode: CGKeyCode = zoomIn ? 24 : 27
            let modifiers: CGEventFlags = [.maskAlternate, .maskCommand]

            // Press the key with modifiers
            if let downEvent = CGEvent(keyboardEventSource: self.eventSource, virtualKey: keyCode, keyDown: true) {
                downEvent.flags = modifiers
                downEvent.post(tap: .cghidEventTap)
				TelemetryService.shared.recordContinuousPointerActivity()
            } else {
                NSLog("[InputSimulator] Failed to create zoom key-down event - check Accessibility permissions")
            }

            usleep(10000) // 10ms hold

            if let upEvent = CGEvent(keyboardEventSource: self.eventSource, virtualKey: keyCode, keyDown: false) {
                upEvent.flags = modifiers
                upEvent.post(tap: .cghidEventTap)
            } else {
                NSLog("[InputSimulator] Failed to create zoom key-up event - check Accessibility permissions")
            }
        }
    }

    /// Gets the current Accessibility Zoom level from user defaults
    private func getCurrentZoomLevel() -> Double {
        UserDefaults(suiteName: "com.apple.universalaccess")?.double(forKey: "closeViewZoomFactor") ?? 1.0
    }

    /// Resets zoom detection state so shortcuts will be tried again.
    /// Called when user opens Settings to enable keyboard shortcuts.
    /// Protected by stateLock for consistency with handleAccessibilityZoom.
    private func resetZoomDetectionState() {
        stateLock.lock()
        zoomAttemptCount = 0
        hasShownZoomKeyboardShortcutWarning = false
        stateLock.unlock()
        // Don't reset hasEverSeenZoomActive - if it was working before, it should still work
    }

    /// Shows a warning that keyboard shortcuts need to be enabled for Accessibility Zoom
    private func showZoomKeyboardShortcutWarning() {
        DispatchQueue.main.async {
            // Create a non-modal floating panel instead of blocking alert
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 450, height: 200),
                styleMask: [.titled, .closable, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.title = "ControllerKeys"
            panel.level = .floating
            panel.isFloatingPanel = true
            panel.becomesKeyOnlyIfNeeded = true
            panel.hidesOnDeactivate = false

            let contentView = NSView(frame: panel.contentRect(forFrameRect: panel.frame))

            // App icon
            if let appIcon = NSApp.applicationIconImage {
                let iconView = NSImageView(frame: NSRect(x: 20, y: 110, width: 64, height: 64))
                iconView.image = appIcon
                contentView.addSubview(iconView)
            }

            // Title
            let titleField = NSTextField(labelWithString: "Enable Keyboard Shortcuts for Zoom")
            titleField.frame = NSRect(x: 94, y: 150, width: 340, height: 24)
            titleField.font = NSFont.boldSystemFont(ofSize: 14)
            titleField.isEditable = false
            titleField.isBordered = false
            titleField.backgroundColor = .clear
            contentView.addSubview(titleField)

            // Message
            let textField = NSTextField(wrappingLabelWithString:
                "To use Control+Scroll for Accessibility Zoom with your controller, enable \"Use keyboard shortcuts to zoom\" in System Settings.\n\nSystem Settings → Accessibility → Zoom"
            )
            textField.frame = NSRect(x: 94, y: 55, width: 340, height: 90)
            textField.isEditable = false
            textField.isBordered = false
            textField.backgroundColor = .clear
            textField.font = NSFont.systemFont(ofSize: 12)
            contentView.addSubview(textField)

            // Buttons - properly spaced
            let dismissButton = NSButton(title: "Dismiss", target: nil, action: nil)
            dismissButton.frame = NSRect(x: 220, y: 15, width: 100, height: 32)
            dismissButton.bezelStyle = .rounded
            dismissButton.keyEquivalent = "\u{1b}" // Escape
            contentView.addSubview(dismissButton)

            let openButton = NSButton(title: "Open Settings", target: nil, action: nil)
            openButton.frame = NSRect(x: 330, y: 15, width: 110, height: 32)
            openButton.bezelStyle = .rounded
            openButton.keyEquivalent = "\r"
            contentView.addSubview(openButton)

            panel.contentView = contentView
            panel.center()

            // Use a simple approach - just make the panel orderable and let user interact
            panel.orderFrontRegardless()

            // Store reference to prevent deallocation and set up click handlers
            objc_setAssociatedObject(panel, "keepAlive", panel, .OBJC_ASSOCIATION_RETAIN)

            // Use block-based approach for button actions
            class ButtonHandler: NSObject {
                let panel: NSPanel
                let onOpenSettings: () -> Void
                init(panel: NSPanel, onOpenSettings: @escaping () -> Void) {
                    self.panel = panel
                    self.onOpenSettings = onOpenSettings
                }
                @objc func openSettings() {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Zoom") {
                        NSWorkspace.shared.open(url)
                    }
                    onOpenSettings()
                    objc_setAssociatedObject(panel, "keepAlive", nil, .OBJC_ASSOCIATION_RETAIN)
                    objc_setAssociatedObject(panel, "handler", nil, .OBJC_ASSOCIATION_RETAIN)
                    panel.close()
                }
                @objc func dismiss() {
                    objc_setAssociatedObject(panel, "keepAlive", nil, .OBJC_ASSOCIATION_RETAIN)
                    objc_setAssociatedObject(panel, "handler", nil, .OBJC_ASSOCIATION_RETAIN)
                    panel.close()
                }
            }
            let handler = ButtonHandler(panel: panel) { [weak self] in
                // Reset state so zoom shortcuts will be tried again after user enables setting
                self?.resetZoomDetectionState()
            }
            objc_setAssociatedObject(panel, "handler", handler, .OBJC_ASSOCIATION_RETAIN)
            openButton.target = handler
            openButton.action = #selector(ButtonHandler.openSettings)
            dismissButton.target = handler
            dismissButton.action = #selector(ButtonHandler.dismiss)

            // Auto-dismiss after 30 seconds to prevent orphaned panels.
            // If the user doesn't interact, the panel closes itself and
            // the associated objects are cleaned up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak panel] in
                guard let panel = panel, panel.isVisible else { return }
                objc_setAssociatedObject(panel, "keepAlive", nil, .OBJC_ASSOCIATION_RETAIN)
                objc_setAssociatedObject(panel, "handler", nil, .OBJC_ASSOCIATION_RETAIN)
                panel.close()
            }
        }
    }

    // MARK: - Scroll Action Simulation

    private func performScrollAction(_ keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
        let amount: CGFloat = 10
        let delta = KeyCodeMapping.scrollDelta(for: keyCode, amount: amount)
        scroll(event: ScrollEvent(dx: delta.dx, dy: delta.dy, flags: modifiers))
    }

    // MARK: - Mouse Button Simulation

    private func pressMouseButton(_ keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
        // Both down and up dispatch to the serial mouseQueue, maintaining order
        mouseButtonDown(keyCode, modifiers: modifiers)
        mouseButtonUp(keyCode, modifiers: modifiers)
    }

    /// Modifiers a mouse event must carry, captured when the click is requested.
    /// Stamping them on the event itself (instead of relying on the held-modifier
    /// bridge tap, which reads `heldModifiers` later on its own thread) keeps a
    /// quick ⌘-click from losing ⌘ when the hold is released before the tap runs.
    private func mouseEventFlags(adding modifiers: CGEventFlags) -> CGEventFlags {
        stateLock.withLock { heldModifiers }.union(modifiers)
    }

    private func mouseButtonDown(_ keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
        guard checkAccessibility() else { return }
        guard let source = eventSource else { return }

        let (downType, button) = mouseEventType(for: keyCode, down: true)
        let flags = mouseEventFlags(adding: modifiers)

        // Dispatch on mouseQueue so mouse button events and drag events from
        // moveMouse are properly ordered on the same serial queue. Without this,
        // mouseDown (from input queue) and leftMouseDragged (from mouseQueue)
        // can arrive out of order, causing system tools like screencapture to
        // miss the drag sequence entirely.
        mouseQueue.async { [weak self] in
            guard let self = self else { return }

            self.stateLock.lock()

            let cgLocation = self.resolveClickLocationLocked(now: CFAbsoluteTimeGetCurrent())

            // Track hold state
            self.heldMouseButtons.insert(button)

            // Assign a new event number for this down-drag-up sequence.
            // All subsequent mouseDragged and mouseUp events will reuse this number,
            // which is how macOS correlates them into a single gesture (required by
            // system tools like screencapture).
            self.mouseEventNumber += 1
            let eventNumber = self.mouseEventNumber

            // Calculate click count for double/triple click support
            let now = Date()
            let clickCount: Int64
            if let lastTime = self.lastClickTime[button],
               now.timeIntervalSince(lastTime) < Config.multiClickThreshold {
                clickCount = (self.clickCounts[button] ?? 0) + 1
            } else {
                clickCount = 1
            }
            self.clickCounts[button] = clickCount
            self.lastClickTime[button] = now

            self.stateLock.unlock()

            let zoomActive = Self.isZoomCurrentlyActive()

            // During zoom, force cursor position to avoid compositor flash and keep click targeting.
            var posted = false
            if ZoomMouseEventPolicy.shouldUseIOHIDPostEvent(zoomActive: zoomActive, category: .buttonDown) {
                posted = self.postMouseEventViaHID(
                    down: true,
                    at: cgLocation,
                    button: button,
                    clickCount: clickCount,
                    eventNumber: eventNumber,
                    flags: flags,
                    setCursorPosition: ZoomMouseEventPolicy.shouldSetCursorPositionInIOHIDEvent(
                        zoomActive: zoomActive,
                        category: .buttonDown
                    )
                )
            }

            if !posted {
                // Normal path (no zoom) or IOHIDPostEvent fallback
                if let event = CGEvent(
                    mouseEventSource: source,
                    mouseType: downType,
                    mouseCursorPosition: cgLocation,
                    mouseButton: button
                ) {
                    event.setIntegerValueField(.mouseEventClickState, value: clickCount)
                    event.setIntegerValueField(.mouseEventNumber, value: eventNumber)
                    event.setIntegerValueField(.mouseEventDeltaX, value: 0)
                    event.setIntegerValueField(.mouseEventDeltaY, value: 0)
                    event.setDoubleValueField(.mouseEventPressure, value: 1.0)
                    event.flags = flags
                    event.post(tap: .cghidEventTap)
                } else {
                    NSLog("[InputSimulator] Failed to create mouse-down event for button %d - check Accessibility permissions", button.rawValue)
                }
            }

            if zoomActive {
                var focusRect = CGRect(x: cgLocation.x - 1, y: cgLocation.y - 1, width: 2, height: 2)
                UAZoomChangeFocus(&focusRect, nil, UAZoomChangeFocusType(kUAZoomFocusTypeOther))
            }
        }
    }

    private func mouseButtonUp(_ keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
        guard checkAccessibility() else { return }
        guard let source = eventSource else { return }

        let (upType, button) = mouseEventType(for: keyCode, down: false)
        let flags = mouseEventFlags(adding: modifiers)

        mouseQueue.async { [weak self] in
            guard let self = self else { return }

            self.stateLock.lock()

            let cgLocation = self.resolveClickLocationLocked(now: CFAbsoluteTimeGetCurrent())

            // Update hold state
            self.heldMouseButtons.remove(button)

            // Use the same click count and event number as the down event
            let clickCount = self.clickCounts[button] ?? 1
            let eventNumber = self.mouseEventNumber

            self.stateLock.unlock()

            let zoomActive = Self.isZoomCurrentlyActive()

            // During zoom, force cursor position to avoid compositor flash and keep click targeting.
            var posted = false
            if ZoomMouseEventPolicy.shouldUseIOHIDPostEvent(zoomActive: zoomActive, category: .buttonUp) {
                posted = self.postMouseEventViaHID(
                    down: false,
                    at: cgLocation,
                    button: button,
                    clickCount: clickCount,
                    eventNumber: eventNumber,
                    flags: flags,
                    setCursorPosition: ZoomMouseEventPolicy.shouldSetCursorPositionInIOHIDEvent(
                        zoomActive: zoomActive,
                        category: .buttonUp
                    )
                )
            }

            if !posted {
                if let event = CGEvent(
                    mouseEventSource: source,
                    mouseType: upType,
                    mouseCursorPosition: cgLocation,
                    mouseButton: button
                ) {
                    event.setIntegerValueField(.mouseEventClickState, value: clickCount)
                    event.setIntegerValueField(.mouseEventNumber, value: eventNumber)
                    event.setIntegerValueField(.mouseEventDeltaX, value: 0)
                    event.setIntegerValueField(.mouseEventDeltaY, value: 0)
                    event.setDoubleValueField(.mouseEventPressure, value: 0.0)
                    event.flags = flags
                    event.post(tap: .cghidEventTap)
                } else {
                    NSLog("[InputSimulator] Failed to create mouse-up event for button %d - check Accessibility permissions", button.rawValue)
                }
            }

            if zoomActive {
                var focusRect = CGRect(x: cgLocation.x - 1, y: cgLocation.y - 1, width: 2, height: 2)
                UAZoomChangeFocus(&focusRect, nil, UAZoomChangeFocusType(kUAZoomFocusTypeOther))
            }
        }
    }

    // MARK: - IOHIDPostEvent for zoom-safe mouse clicks

    /// Opens a connection to the HID system for IOHIDPostEvent. Returns true if ready.
    private func ensureHIDSystemConnection() -> Bool {
        if hidSystemConnection != 0 { return true }
        if hidSystemConnectionAttempted { return false }
        hidSystemConnectionAttempted = true

        guard let matching = IOServiceMatching(kIOHIDSystemClass) else { return false }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != IO_OBJECT_NULL else {
            NSLog("[InputSimulator] Could not find IOHIDSystem service")
            return false
        }
        defer { IOObjectRelease(service) }

        let result = IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &hidSystemConnection)
        if result != KERN_SUCCESS {
            NSLog("[InputSimulator] Could not open IOHIDSystem connection: %d", result)
            return false
        }
        return true
    }

    /// Posts a mouse move event via IOHIDPostEvent with relative cursor positioning.
    /// This preserves relative HID semantics so system-level pointer routing can
    /// consume edge-crossing deltas.
    /// Returns true if the event was successfully posted.
    private func postMouseMoveViaHID(
        at _: CGPoint,
        dx: Int,
        dy: Int
    ) -> Bool {
        guard ensureHIDSystemConnection() else { return false }

        // With kIOHIDSetRelativeCursorPosition, NX_MOUSEMOVED expects the
        // location argument to be relative-origin neutral. Passing the current
        // absolute edge point pins Universal Control to that screen boundary.
        let point = IOGPoint(x: 0, y: 0)

        var eventData = NXEventData()
        withUnsafeMutablePointer(to: &eventData) { ptr in
            memset(UnsafeMutableRawPointer(ptr), 0, MemoryLayout<NXEventData>.size)
        }
        eventData.mouseMove.dx = Int32(dx)
        eventData.mouseMove.dy = Int32(dy)

        let result = IOHIDPostEvent(
            hidSystemConnection,
            UInt32(NX_MOUSEMOVED),
            point,
            &eventData,
            UInt32(kNXEventDataVersion),
            0,
            IOOptionBits(kIOHIDSetRelativeCursorPosition)
        )

        if result != KERN_SUCCESS {
            NSLog("[InputSimulator] IOHIDPostEvent move failed: %d", result)
            return false
        }
        return true
    }

    /// Posts a mouse drag event via IOHIDPostEvent.
    /// During Accessibility Zoom, callers pass `setCursorPosition=true` so the
    /// drag is delivered at the IOKit level without the zoom compositor flash.
    /// Outside zoom, callers leave it false to use relative cursor positioning.
    /// Returns true if the event was successfully posted.
    private func postMouseDragViaHID(
        at location: CGPoint,
        button: CGMouseButton,
        dx: Int,
        dy: Int,
        eventNumber: Int64,
        setCursorPosition: Bool
    ) -> Bool {
        guard ensureHIDSystemConnection() else { return false }

        let eventType: UInt32
        switch button {
        case .left: eventType = UInt32(NX_LMOUSEDRAGGED)
        case .right: eventType = UInt32(NX_RMOUSEDRAGGED)
        default: eventType = UInt32(NX_OMOUSEDRAGGED)
        }

        let point = IOGPoint(x: Int16(clamping: Int(location.x)), y: Int16(clamping: Int(location.y)))

        var eventData = NXEventData()
        withUnsafeMutablePointer(to: &eventData) { ptr in
            memset(UnsafeMutableRawPointer(ptr), 0, MemoryLayout<NXEventData>.size)
        }
        // Drag events use the mouseMove data union member for delta fields
        eventData.mouseMove.dx = Int32(dx)
        eventData.mouseMove.dy = Int32(dy)

        let result = IOHIDPostEvent(
            hidSystemConnection,
            eventType,
            point,
            &eventData,
            UInt32(kNXEventDataVersion),
            0,  // eventFlags
            setCursorPosition
                ? IOOptionBits(kIOHIDSetCursorPosition)
                : IOOptionBits(kIOHIDSetRelativeCursorPosition)
        )

        if result != KERN_SUCCESS {
            NSLog("[InputSimulator] IOHIDPostEvent drag failed: %d", result)
            return false
        }
        return true
    }

    /// Posts a mouse button event via IOHIDPostEvent.
    /// During Accessibility Zoom, callers pass `setCursorPosition=true` so click
    /// targeting stays correct without the zoom compositor flash. Outside zoom,
    /// callers leave it false to preserve relative HID semantics.
    /// Returns true if the event was successfully posted.
    private func postMouseEventViaHID(
        down: Bool,
        at location: CGPoint,
        button: CGMouseButton,
        clickCount: Int64,
        eventNumber: Int64,
        flags: CGEventFlags,
        setCursorPosition: Bool
    ) -> Bool {
        guard ensureHIDSystemConnection() else { return false }

        let eventType: UInt32
        if down {
            switch button {
            case .left: eventType = UInt32(NX_LMOUSEDOWN)
            case .right: eventType = UInt32(NX_RMOUSEDOWN)
            default: eventType = UInt32(NX_OMOUSEDOWN)
            }
        } else {
            switch button {
            case .left: eventType = UInt32(NX_LMOUSEUP)
            case .right: eventType = UInt32(NX_RMOUSEUP)
            default: eventType = UInt32(NX_OMOUSEUP)
            }
        }

        let point = IOGPoint(x: Int16(clamping: Int(location.x)), y: Int16(clamping: Int(location.y)))

        var eventData = NXEventData()
        withUnsafeMutablePointer(to: &eventData) { ptr in
            memset(UnsafeMutableRawPointer(ptr), 0, MemoryLayout<NXEventData>.size)
        }
        eventData.mouse.buttonNumber = UInt8(button.rawValue)
        eventData.mouse.click = Int32(clickCount)
        eventData.mouse.pressure = UInt8(down ? 255 : 0)
        eventData.mouse.eventNum = Int16(clamping: eventNumber)

        let result = IOHIDPostEvent(
            hidSystemConnection,
            eventType,
            point,
            &eventData,
            UInt32(kNXEventDataVersion),
            IOOptionBits(truncatingIfNeeded: flags.rawValue),
            setCursorPosition
                ? IOOptionBits(kIOHIDSetCursorPosition)
                : IOOptionBits(0)
        )

        if result != KERN_SUCCESS {
            NSLog("[InputSimulator] IOHIDPostEvent failed: %d", result)
            return false
        }
        return true
    }

    private func mouseEventType(for keyCode: CGKeyCode, down: Bool) -> (CGEventType, CGMouseButton) {
        KeyCodeMapping.mouseEventType(for: keyCode, down: down)
    }

    /// Resolves click location while `stateLock` is held.
    private func resolveClickLocationLocked(now: CFAbsoluteTime) -> CGPoint {
        let fallbackLocation = NSEvent.mouseLocation
        let primaryDisplayHeight = CGDisplayBounds(CGMainDisplayID()).height
        return MouseClickLocationPolicy.resolve(
            zoomActive: Self.isZoomCurrentlyActive(),
            trackedCursorPosition: trackedCursorPosition,
            lastControllerMoveTime: lastMouseMoveTime,
            fallbackMouseLocation: fallbackLocation,
            primaryDisplayHeight: primaryDisplayHeight,
            now: now,
            trackedCursorMaxAge: Config.zoomTrackedClickMaxAge
        )
    }

    // MARK: - Media Key Simulation

    private func pressMediaKey(_ keyCode: CGKeyCode) {
		// Volume and brightness step on key down; a short hold lets a Dial
		// turn's rapid steps through instead of queueing 50 ms apiece.
		let hold: useconds_t = KeyCodeMapping.isStepMediaKey(keyCode) ? 10000 : 50000
		noteKeyboardWork()
		keyboardQueue.async {
			self.mediaKeyEventPoster.postMediaKey(keyCode, keyDown: true)
            usleep(hold)
			self.mediaKeyEventPoster.postMediaKey(keyCode, keyDown: false)
        }
    }

    // MARK: - Mapping Execution

    /// Executes a key mapping (does a full press+release cycle)
    func executeMapping(_ mapping: KeyMapping) {
        #if DEBUG
        print("📋 executeMapping called:")
        print("   keyCode: \(mapping.keyCode?.description ?? "nil")")
        print("   modifiers - cmd:\(mapping.modifiers.command) opt:\(mapping.modifiers.option) shift:\(mapping.modifiers.shift) ctrl:\(mapping.modifiers.control)")
        print("   cgEventFlags: \(mapping.modifiers.cgEventFlags.rawValue)")
        print("   isHoldModifier: \(mapping.isHoldModifier)")
        #endif

        if let keyCode = mapping.keyCode {
            if KeyCodeMapping.isModifierKey(keyCode) {
                // Tap a modifier key with left/right side preserved.
                // Hold + delayed release matches the modifier-only mapping path below.
                holdModifierKey(keyCode)
                DispatchQueue.main.asyncAfter(deadline: .now() + Config.modifierReleaseCheckDelay) { [weak self] in
                    self?.releaseModifierKey(keyCode)
                }
            } else {
                // For any mapping with a key code, do a full press (handles both regular keys and mouse buttons).
                // Use the side-aware variant so the L/R modifier side selection on the mapping is honored.
                pressKey(keyCode, modifiers: mapping.modifiers)
            }
        } else if mapping.modifiers.hasAny {
            // Modifier-only mapping - tap the modifiers
			holdModifiers(mapping.modifiers)
            DispatchQueue.main.asyncAfter(deadline: .now() + Config.modifierReleaseCheckDelay) { [weak self] in
				self?.releaseModifiers(mapping.modifiers)
            }
        }
    }

    /// Starts holding a mapping (for hold-type mappings)
    func startHoldMapping(_ mapping: KeyMapping) {
        // Hold any modifiers
        if mapping.modifiers.hasAny {
			holdModifiers(mapping.modifiers)
        }
        // Hold the key/mouse button
        if let keyCode = mapping.keyCode {
            if KeyCodeMapping.isModifierKey(keyCode) {
                holdModifierKey(keyCode)
            } else {
                keyDown(keyCode, modifiers: mapping.modifiers.cgEventFlags)
            }
        }
    }

    /// Stops holding a mapping
    func stopHoldMapping(_ mapping: KeyMapping) {
        // Release the key/mouse button first
        if let keyCode = mapping.keyCode {
            if KeyCodeMapping.isModifierKey(keyCode) {
                releaseModifierKey(keyCode)
            } else {
                keyUp(keyCode)
            }
        }
        // Then release modifiers
        if mapping.modifiers.hasAny {
			releaseModifiers(mapping.modifiers)
        }
    }

    // MARK: - Text Typing

    /// Types text character-by-character or pastes via clipboard, then optionally presses Enter.
    func typeText(_ text: String, speed: Int, pressEnter: Bool) {
        if shouldRelayUniversalControlAction(),
           UniversalControlMouseRelay.shared.sendTypeText(text, speed: speed, pressEnter: pressEnter) {
            return
        }

        noteKeyboardWork()
        keyboardQueue.async { [weak self] in
            guard let self = self else { return }

            // 0 = paste from clipboard (the documented "instant" speed).
            // <= 0 routes to the same path: a malicious profile setting a
            // negative `speed` would otherwise reach typeString → 60 / -1
            // → useconds_t crash on the unsigned conversion.
            if speed <= 0 {
                self.pasteString(text)
            } else {
                self.typeString(text, speed: speed)
            }

            if pressEnter, self.checkAccessibility() {
                self.postKeyPress(36, modifiers: []) // 36 = Return key
            }
        }
    }

    private func typeString(_ text: String, speed: Int) {
        // Calculate delay in microseconds
        let charDelayUs = useconds_t((60.0 / Double(speed)) * 1_000_000)

        for char in text {
            // Full UTF-16 unit array: non-BMP characters (emoji, etc.) need a
            // surrogate pair; posting only the first unit emits garbage.
            var chars = Array(String(char).utf16)
            guard !chars.isEmpty else { continue }

            if let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) {
                event.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: &chars)
                event.flags = []
                keyboardEventPoster.postKeyboardEvent(event)
            }

            usleep(Config.keyPressDuration)

            if let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) {
                event.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: &chars)
                event.flags = []
                keyboardEventPoster.postKeyboardEvent(event)
            }

            usleep(charDelayUs)
        }
    }

    private func pasteString(_ text: String) {
        // Write synchronously: NSPasteboard is safe off the main thread, and
        // dispatching to main raced the propagation delay — a busy main thread
        // meant Cmd+V pasted the previous clipboard contents.
        clipboard.paste(text) {
            guard checkAccessibility() else { return }
            postKeyPress(CGKeyCode(kVK_ANSI_V), modifiers: .maskCommand)
        }
    }
}

// Import Carbon for key codes
import Carbon.HIToolbox

private let kVK_Command = 0x37
private let kVK_Shift = 0x38
private let kVK_Option = 0x3A
private let kVK_Control = 0x3B

/// Returns additional flags needed for special keys (arrow keys, function keys, etc.)
/// Delegates to KeyCodeMapping.specialKeyFlags for centralized, testable logic.
private func specialKeyFlags(for keyCode: CGKeyCode) -> CGEventFlags {
    KeyCodeMapping.specialKeyFlags(for: keyCode)
}
