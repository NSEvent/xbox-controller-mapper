import Foundation
import CoreGraphics

extension MappingEngine {
    /// Thread-safe state container used by `MappingEngine` from polling callbacks.
    final class EngineState: @unchecked Sendable {
        /// Explicit nonisolated deinit prevents Swift 6 from inferring a
        /// MainActor-isolated deinit from the enclosing `@MainActor`
        /// MappingEngine. Without this, the cross-executor deinit hop double-
        /// freed inside SequenceDetector's deallocation (libmalloc abort), which
        /// silently broke every test that constructed an EngineState.
        nonisolated deinit { }

        let lock = NSLock()
        var isEnabled = true
        var isLocked = false
		var inputMuteGate = ControllerInputMuteGate()

        // Mirrors of MainActor data
        var activeProfile: Profile?
        var frontmostBundleId: String?
        var joystickSettings: JoystickSettings?

        // Precomputed lookup caches (rebuilt on profile change)
        var chordParticipantButtons: Set<ControllerButton> = []
        var sequenceParticipantButtons: Set<ControllerButton> = []
        var chordLookup: [Set<ControllerButton>: ChordMapping] = [:]
        var layersById: [UUID: Layer] = [:]

        // Button State
        var heldButtons: [ControllerButton: KeyMapping] = [:]
        var activeChordButtons: Set<ControllerButton> = []
        var lastTapTime: [ControllerButton: CFAbsoluteTime] = [:]
        var pendingSingleTap: [ControllerButton: DispatchWorkItem] = [:]
		var pendingDoubleTapPressTime: [ControllerButton: CFAbsoluteTime] = [:]
		var unresolvedPhysicalTapPresses: [ControllerButton: CFAbsoluteTime] = [:]
		var physicalTapPressOwners: [ControllerButton: PhysicalTapPress] = [:]
		var cancelledPhysicalTapPressCutoffs: [ControllerButton: CFAbsoluteTime] = [:]
        var pendingReleaseActions: [ControllerButton: DispatchWorkItem] = [:]
		// Press-time mappings whose release action fires when the button comes up.
		var armedReleaseActions: [ControllerButton: KeyMapping] = [:]
        var longHoldTimers: [ControllerButton: DispatchWorkItem] = [:]
        var longHoldTriggered: Set<ControllerButton> = []
        var repeatTimers: [ControllerButton: DispatchSourceTimer] = [:]
        var holdRepeatTimers: [ControllerButton: DispatchSourceTimer] = [:]
		var smoothScrollMappings: [ControllerButton: KeyMapping] = [:]
		var smoothScrollTimers: [ControllerButton: DispatchSourceTimer] = [:]
		var physicalButtonResolutions: [ControllerButton: ControllerButton] = [:]
        // Sequence detection (passive tracking, zero-latency)
        let sequenceDetector = SequenceDetector()

        var onScreenKeyboardButton: ControllerButton? = nil
        var onScreenKeyboardHoldMode: Bool = false
        var laserPointerButton: ControllerButton? = nil
        var laserPointerHoldMode: Bool = false
        var directoryNavigatorButton: ControllerButton? = nil
        var directoryNavigatorHoldMode: Bool = false
        var commandWheelButton: ControllerButton? = nil
        var commandWheelHoldMode: Bool = false
        var commandWheelActive: Bool = false
        var wheelAlternateModifiers: ModifierFlags = ModifierFlags()
        var dpadNavigationTimer: DispatchSourceTimer? = nil
        var dpadNavigationButton: ControllerButton? = nil

        // Layer State
		// Ordered list of manually activated layer IDs; latest item takes priority.
        var activeLayerIds: [UUID] = []
		// A toggle-style layer sits above the app layer and below held layers.
		var latchedLayerId: UUID?
		// App-activated layer sits below every manually held layer.
		var appActivatedLayerId: UUID?
		var effectiveActiveLayerIds: [UUID] {
			effectiveActiveLayerIds(appActivatedLayerId: appActivatedLayerId)
		}

		func effectiveActiveLayerIds(appActivatedLayerId: UUID?) -> [UUID] {
			effectiveActiveLayerIds(
				appActivatedLayerId: appActivatedLayerId,
				latchedLayerId: latchedLayerId
			)
		}

		func effectiveActiveLayerIds(
			appActivatedLayerId: UUID?,
			latchedLayerId: UUID?
		) -> [UUID] {
			var ids = appActivatedLayerId.map { [$0] } ?? []
			if let latchedLayerId, !ids.contains(latchedLayerId) {
				ids.append(latchedLayerId)
			}
			ids.append(contentsOf: activeLayerIds.filter { !ids.contains($0) })
			return ids
		}
        var layerActivatorMap: [ControllerButton: UUID] = [:]
        // Tracks buttons that actually activated a layer (vs. being remapped within another layer)
        var buttonsActingAsLayerActivators: Set<ControllerButton> = []
        // Buttons whose press was consumed by a special action (e.g., double-tap unlock)
        // — release should be a no-op so the single-tap doesn't fire.
        var pressConsumedByAction: Set<ControllerButton> = []
		// Buttons whose in-flight action was cancelled by a routing boundary.
		// Unlike `pressConsumedByAction`, this is checked only on release so a
		// disconnect that never delivers key-up cannot poison the next press.
		var cancelledPhysicalButtonReleases: Set<ControllerButton> = []
		// Physical buttons whose press was sent to the Universal Control peer.
		// Their release goes to the peer too, even if the cursor has returned,
		// so a remote press never ends as a local tap.
		var remoteRoutedButtons: Set<ControllerButton> = []

        // Joystick State
        var smoothedLeftStick: CGPoint = .zero
        var smoothedRightStick: CGPoint = .zero
        var leftStickHeldKeys: Set<CGKeyCode> = []
        var rightStickHeldKeys: Set<CGKeyCode> = []
        var leftStickHeldDirectionButtons: Set<ControllerButton> = []
        var rightStickHeldDirectionButtons: Set<ControllerButton> = []
        var lastJoystickSampleTime: TimeInterval = 0
        var smoothedTouchpadDelta: CGPoint = .zero
        var lastTouchpadSampleTime: TimeInterval = 0
        // Touchpad movement coalescing: a burst of high-rate touchpad samples is
        // summed into one net delta and applied once per scheduled flush, so a
        // bursty transport (BT→USB bridge dongle, or a wired DualSense at its
        // native high report rate) can't backlog the serial pollingQueue and
        // replay the swipe path. See MappingEngine.enqueueCoalescedTouchpadMovement.
        var coalescedTouchpadDelta: CGPoint = .zero
        var touchpadFlushScheduled: Bool = false
        var smoothedTouchpadCenterDelta: CGPoint = .zero
        var smoothedTouchpadDistanceDelta: Double = 0
        var lastTouchpadGestureSampleTime: TimeInterval = 0
        var isTouchpadGestureActive = false
        var touchpadScrollResidualX: Double = 0
        var touchpadScrollResidualY: Double = 0
        var touchpadMomentumVelocity: CGPoint = .zero
        var touchpadMomentumLastUpdate: TimeInterval = 0
        var touchpadMomentumLastGestureTime: TimeInterval = 0
        var touchpadMomentumWasActive = false
        var touchpadMomentumCandidateVelocity: CGPoint = .zero
        var touchpadMomentumCandidateTime: TimeInterval = 0
        var touchpadMomentumHighVelocityStartTime: TimeInterval = 0
        var touchpadMomentumHighVelocitySampleCount: Int = 0
        var touchpadMomentumPeakVelocity: CGPoint = .zero
        var touchpadMomentumPeakMagnitude: Double = 0
        var smoothedTouchpadPanVelocity: CGPoint = .zero
        var touchpadPanActive = false
        var touchpadPinchAccumulator: Double = 0
        var touchpadMagnifyGestureActive: Bool = false
        var touchpadMagnifyDirection: Double = 0
        var touchpadMagnifyDirectionLockUntil: TimeInterval = 0
		var appleTVRemoteCodexMicroDialAccumulator: Double = 0

        var rightStickWasOutsideDeadzone = false
        var rightStickPeakYAbs: Double = 0
        var rightStickLastDirection: Int = 0
        var lastRightStickTapTime: TimeInterval = 0
        var lastRightStickTapDirection: Int = 0
        var scrollBoostDirection: Int = 0

        // Swipe typing state
        var swipeTypingEnabled: Bool = false
        var swipeTypingSensitivity: Double = 0.5
        var swipeTypingActive: Bool = false
        var swipeTypingCursorX: Double = 0.5
        var swipeTypingCursorY: Double = 0.5
        var wasTouchpadTouching: Bool = false
        var swipeClickReleaseFrames: Int = 0  // debounce: consecutive frames with click released

        // Directory navigator stick navigation
        var directoryNavLastMoveTime: TimeInterval = 0
        var directoryNavStickWasInDeadzone = true

        // Focus mode state
        var wasFocusActive = false
        var currentMultiplier: Double = 0
        var focusExitTime: TimeInterval = 0

        // Gyro aiming filter state
        var gyroFilterX = OneEuroFilter(fcmin: 1.0, beta: 0.007, dcutoff: 1.0)
        var gyroFilterY = OneEuroFilter(fcmin: 1.0, beta: 0.007, dcutoff: 1.0)
        var lastGyroTime: TimeInterval = 0

        // Gyro activation state (see GyroActivationResolver).
        // gyroToggledOn is the latch flipped by the Gyro Toggle action; the hold/pause
        // sets track buttons currently held on Gyro Hold / Gyro Pause mappings.
        // This is user-facing modal state (like the UI-overlay fields), NOT transient
        // input state: it survives intra-session routing boundaries and settings
        // republishes, and is re-derived only on profile switch, mode change, or
        // full reset.
        var gyroToggledOn: Bool = false
        var gyroHoldButtons: Set<ControllerButton> = []
        var gyroPauseButtons: Set<ControllerButton> = []
        /// Buttons currently holding the Wiimote tilt/IR pointer engaged.
        var wiimotePointerButtons: Set<ControllerButton> = []
        var wiimotePointerToggledOn = false
        var wasGyroActive = false

        /// Re-derives the Gyro Toggle latch from the bound settings' activation mode.
        /// Caller must hold `lock`.
        func rederiveGyroLatchLocked() {
            gyroToggledOn = (joystickSettings ?? .default).gyroActivationMode.initialToggledOn
        }

        /// Clears all gyro modal state and re-derives the latch — the ONE
        /// clearing site, shared by full resets and profile switches so the
        /// two paths can never diverge. Caller must hold `lock`.
        func clearGyroModalStateLocked() {
            wasGyroActive = false
            gyroHoldButtons.removeAll()
            gyroPauseButtons.removeAll()
            // Callers follow up with syncWiimotePointerEngagement() so the
            // service-side engaged flag can't outlive the cleared set.
            wiimotePointerButtons.removeAll()
            wiimotePointerToggledOn = false
            rederiveGyroLatchLocked()
        }

        /// Flips the Gyro Toggle latch and returns the new state. Together with
        /// `setGyroLatchLocked`, these are the ONLY latch writers besides the
        /// re-derive — button intercept, scripting hooks, and executor command
        /// all route through them. Caller must hold `lock`.
        func toggleGyroLatchLocked() -> Bool {
            gyroToggledOn.toggle()
            return gyroToggledOn
        }

        /// Sets the Gyro Toggle latch directly (scripting `gyroSetActive`).
        /// Caller must hold `lock`.
        func setGyroLatchLocked(_ on: Bool) {
            gyroToggledOn = on
        }

        /// Whether gyro aiming should drive the mouse right now — the single
        /// source of truth shared by the joystick poll tick and the scripting
        /// `gyroIsActive()` hook. Caller must hold `lock`.
        func gyroActiveLocked(isFocusActive: Bool) -> Bool {
            guard isEnabled, !isLocked,
                  let settings = joystickSettings, settings.gyroAimingEnabled else { return false }
            return GyroActivationResolver.isActive(
                mode: settings.gyroActivationMode,
                isFocusActive: isFocusActive,
                toggledOn: gyroToggledOn,
                holdButtonsDown: !gyroHoldButtons.isEmpty,
                pauseButtonsDown: !gyroPauseButtons.isEmpty
            )
        }

        /// Whether focus mode (slow stick, focus-modifier gyro, its haptics) is
        /// on. The gamepad must hold the focus modifier itself: Command held by
        /// a foot pedal mapping is not the gamepad asking for precision. Caller
        /// must hold `lock`.
        func isFocusActiveLocked(settings: JoystickSettings, inputSimulator: InputSimulatorProtocol) -> Bool {
            let focusFlags = settings.focusModeModifier.cgEventFlags
            return focusFlags.rawValue != 0
                && inputSimulator.isHoldingModifiers(focusFlags)
                && gamepadHoldsFocusModifierLocked(focusFlags)
        }

        /// Whether a gamepad button holds part of the focus modifier. A modifier
        /// with no held mapping behind it (e.g. relayed from a peer Mac) counts.
        func gamepadHoldsFocusModifierLocked(_ focusFlags: CGEventFlags) -> Bool {
            let holders = heldButtons.filter { _, mapping in
                var flags = mapping.modifiers.cgEventFlags
                if let keyCode = mapping.keyCode { flags.formUnion(KeyCodeMapping.modifierFlag(for: keyCode)) }
                return !flags.intersection(focusFlags).isEmpty
            }
            return holders.isEmpty || holders.keys.contains { !$0.isAuxiliaryDeviceButton }
        }

        /// Thread-safe reset: acquires the lock, resets all transient state, and releases the lock.
        /// Use this when you are NOT already holding the lock.
        func lockedReset() {
            lock.lock()
            defer { lock.unlock() }
            reset()
        }

        /// Resets input/session state that should not survive a routing boundary.
		///
		/// App-layer changes preserve manually held layers and open overlays: those
		/// are user-owned context, not outputs from the outgoing app layer. Profile
		/// changes preserve overlays but clear manual layers because their IDs belong
		/// to the old profile. In both cases, physical releases for cancelled actions
		/// are consumed so they cannot fire a mapping from the incoming context.
		///
        /// Caller MUST already hold `lock`.
		func resetTransientInputState(
			preservingManualLayers: Bool = false,
			preservingUIOverlays: Bool = false,
			consumingPendingButtonReleases: Bool = false,
			preservingGyroState: Bool = false,
			preservingHeldActionsFor preservedHeldActionButtons: Set<ControllerButton> = []
		) {
			let preservedActiveLayerIds = preservingManualLayers ? activeLayerIds : []
			let preservedLatchedLayerId = preservingManualLayers ? latchedLayerId : nil
			let preservedLayerActivatorButtons = preservingManualLayers
				? buttonsActingAsLayerActivators
				: []
			let preservedHeldButtons = heldButtons.filter {
				preservedHeldActionButtons.contains($0.key)
			}
			let preservedHoldRepeatTimers = holdRepeatTimers.filter {
				preservedHeldActionButtons.contains($0.key)
			}
			let preservedArmedReleaseActions = armedReleaseActions.filter {
				preservedHeldActionButtons.contains($0.key)
			}

			let preservedOnScreenKeyboardButton = preservingUIOverlays ? onScreenKeyboardButton : nil
			let preservedOnScreenKeyboardHoldMode = preservingUIOverlays && onScreenKeyboardHoldMode
			let preservedLaserPointerButton = preservingUIOverlays ? laserPointerButton : nil
			let preservedLaserPointerHoldMode = preservingUIOverlays && laserPointerHoldMode
			let preservedDirectoryNavigatorButton = preservingUIOverlays ? directoryNavigatorButton : nil
			let preservedDirectoryNavigatorHoldMode = preservingUIOverlays && directoryNavigatorHoldMode
			let preservedCommandWheelButton = preservingUIOverlays ? commandWheelButton : nil
			let preservedCommandWheelHoldMode = preservingUIOverlays && commandWheelHoldMode
			let preservedCommandWheelActive = preservingUIOverlays && commandWheelActive
			let preservedWheelAlternateModifiers = preservingUIOverlays
				? wheelAlternateModifiers
				: ModifierFlags()

			let preservedPhysicalButtonResolutions = consumingPendingButtonReleases
				? physicalButtonResolutions
				: [:]
			let previouslyCancelledPhysicalButtonReleases = consumingPendingButtonReleases
				? cancelledPhysicalButtonReleases
				: []
			var cancelledButtons: Set<ControllerButton> = []
			if consumingPendingButtonReleases {
				for (button, press) in physicalTapPressOwners {
					cancelledPhysicalTapPressCutoffs[button] = max(cancelledPhysicalTapPressCutoffs[button] ?? press.time, press.time)
				}
				cancelledButtons.formUnion(pressConsumedByAction)
				cancelledButtons.formUnion(heldButtons.keys)
				cancelledButtons.formUnion(activeChordButtons)
				cancelledButtons.formUnion(pendingSingleTap.keys)
				cancelledButtons.formUnion(pendingReleaseActions.keys)
				cancelledButtons.formUnion(armedReleaseActions.keys)
				cancelledButtons.formUnion(longHoldTimers.keys)
				cancelledButtons.formUnion(repeatTimers.keys)
				cancelledButtons.formUnion(holdRepeatTimers.keys)
				cancelledButtons.formUnion(smoothScrollMappings.keys)
				cancelledButtons.formUnion(smoothScrollTimers.keys)
				cancelledButtons.formUnion(physicalButtonResolutions.values)
				cancelledButtons.subtract(preservedHeldActionButtons)

				if preservingManualLayers {
					cancelledButtons.subtract(buttonsActingAsLayerActivators)
				} else {
					cancelledButtons.formUnion(buttonsActingAsLayerActivators)
				}

				if preservingUIOverlays {
					[
						onScreenKeyboardButton,
						laserPointerButton,
						directoryNavigatorButton,
						commandWheelButton
					]
					.compactMap { $0 }
					.forEach { cancelledButtons.remove($0) }
				}
			}
			let resolvedButtonsWithPhysicalInputs = Set(physicalButtonResolutions.values)
			var cancelledPhysicalButtons = Set(
				physicalButtonResolutions.compactMap { physicalButton, resolvedButton in
					cancelledButtons.contains(resolvedButton) ? physicalButton : nil
				}
			)
			cancelledPhysicalButtons.formUnion(
				cancelledButtons.subtracting(resolvedButtonsWithPhysicalInputs)
			)

			heldButtons.removeAll()
            activeChordButtons.removeAll()
            lastTapTime.removeAll()
			pendingDoubleTapPressTime.removeAll()
			unresolvedPhysicalTapPresses.removeAll()
			physicalTapPressOwners.removeAll()

            pendingSingleTap.values.forEach { $0.cancel() }
            pendingSingleTap.removeAll()

            pendingReleaseActions.values.forEach { $0.cancel() }
            pendingReleaseActions.removeAll()
			// A boundary (disconnect, profile/layer switch) drops armed releases:
			// firing them against a different routing state would be a stray action.
			armedReleaseActions.removeAll()

            longHoldTimers.values.forEach { $0.cancel() }
            longHoldTimers.removeAll()
            longHoldTriggered.removeAll()

            repeatTimers.values.forEach { $0.cancel() }
            repeatTimers.removeAll()

			holdRepeatTimers
				.filter { !preservedHeldActionButtons.contains($0.key) }
				.values
				.forEach { $0.cancel() }
			holdRepeatTimers.removeAll()

			smoothScrollTimers.values.forEach { $0.cancel() }
			smoothScrollTimers.removeAll()
			smoothScrollMappings.removeAll()
			physicalButtonResolutions.removeAll()

            sequenceDetector.reset()

            onScreenKeyboardButton = nil
            onScreenKeyboardHoldMode = false
            laserPointerButton = nil
            laserPointerHoldMode = false
            directoryNavigatorButton = nil
            directoryNavigatorHoldMode = false
            commandWheelButton = nil
            commandWheelHoldMode = false
            commandWheelActive = false
            wheelAlternateModifiers = ModifierFlags()

            dpadNavigationTimer?.cancel()
            dpadNavigationTimer = nil
            dpadNavigationButton = nil

            activeLayerIds.removeAll()
			latchedLayerId = nil
            buttonsActingAsLayerActivators.removeAll()
            pressConsumedByAction.removeAll()
			cancelledPhysicalButtonReleases.removeAll()
            // layerActivatorMap is rebuilt on profile updates.

            smoothedLeftStick = .zero
            smoothedRightStick = .zero
            leftStickHeldKeys.removeAll()
            rightStickHeldKeys.removeAll()
            leftStickHeldDirectionButtons.removeAll()
            rightStickHeldDirectionButtons.removeAll()
            lastJoystickSampleTime = 0
            smoothedTouchpadDelta = .zero
            lastTouchpadSampleTime = 0
            coalescedTouchpadDelta = .zero
            touchpadFlushScheduled = false
            smoothedTouchpadCenterDelta = .zero
            smoothedTouchpadDistanceDelta = 0
            lastTouchpadGestureSampleTime = 0
            isTouchpadGestureActive = false
            touchpadScrollResidualX = 0
            touchpadScrollResidualY = 0
            touchpadMomentumVelocity = .zero
            touchpadMomentumLastUpdate = 0
            touchpadMomentumLastGestureTime = 0
            touchpadMomentumWasActive = false
            touchpadMomentumCandidateVelocity = .zero
            touchpadMomentumCandidateTime = 0
            touchpadMomentumHighVelocityStartTime = 0
            touchpadMomentumHighVelocitySampleCount = 0
            touchpadMomentumPeakVelocity = .zero
            touchpadMomentumPeakMagnitude = 0
            smoothedTouchpadPanVelocity = .zero
            touchpadPanActive = false
            touchpadPinchAccumulator = 0
            touchpadMagnifyGestureActive = false
            touchpadMagnifyDirection = 0
            touchpadMagnifyDirectionLockUntil = 0
			appleTVRemoteCodexMicroDialAccumulator = 0
            rightStickWasOutsideDeadzone = false
            rightStickPeakYAbs = 0
            rightStickLastDirection = 0
            lastRightStickTapTime = 0
            lastRightStickTapDirection = 0
            scrollBoostDirection = 0
            // Note: swipeTypingEnabled and swipeTypingSensitivity are config-derived,
            // not transient state — they are set by the profile binding, not reset here.
            swipeTypingActive = false
            swipeTypingCursorX = 0.5
            swipeTypingCursorY = 0.5
            wasTouchpadTouching = false
            swipeClickReleaseFrames = 0
            directoryNavLastMoveTime = 0
            directoryNavStickWasInDeadzone = true
            wasFocusActive = false
            currentMultiplier = 0
            focusExitTime = 0
            gyroFilterX.reset()
            gyroFilterY.reset()
            lastGyroTime = 0
            // Gyro modal state survives intra-session boundaries (app-layer
            // transitions, layer toggles, same-profile settings republishes) the
            // same way UI overlays do; a full reset clears it and re-derives the
            // latch so the mode's initial state applies on the next session.
            if !preservingGyroState {
                clearGyroModalStateLocked()
            }

			if preservingManualLayers {
				activeLayerIds = preservedActiveLayerIds
				latchedLayerId = preservedLatchedLayerId
				buttonsActingAsLayerActivators = preservedLayerActivatorButtons
			}

			heldButtons = preservedHeldButtons
			holdRepeatTimers = preservedHoldRepeatTimers
			armedReleaseActions = preservedArmedReleaseActions

			if preservingUIOverlays {
				onScreenKeyboardButton = preservedOnScreenKeyboardButton
				onScreenKeyboardHoldMode = preservedOnScreenKeyboardHoldMode
				laserPointerButton = preservedLaserPointerButton
				laserPointerHoldMode = preservedLaserPointerHoldMode
				directoryNavigatorButton = preservedDirectoryNavigatorButton
				directoryNavigatorHoldMode = preservedDirectoryNavigatorHoldMode
				commandWheelButton = preservedCommandWheelButton
				commandWheelHoldMode = preservedCommandWheelHoldMode
				commandWheelActive = preservedCommandWheelActive
				wheelAlternateModifiers = preservedWheelAlternateModifiers
			}

			if consumingPendingButtonReleases {
				physicalButtonResolutions = preservedPhysicalButtonResolutions
				cancelledPhysicalButtonReleases =
					previouslyCancelledPhysicalButtonReleases.union(cancelledPhysicalButtons)
			}
        }

        /// Resets all transient state. Caller MUST already hold `lock`.
		func reset(consumingPendingButtonReleases: Bool = false) {
            chordParticipantButtons.removeAll()
            sequenceParticipantButtons.removeAll()
            chordLookup.removeAll()
            layersById.removeAll()
			resetTransientInputState(
				consumingPendingButtonReleases: consumingPendingButtonReleases
			)
        }
    }
}
