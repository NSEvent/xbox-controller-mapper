import Foundation
import CoreGraphics

/// Handles joystick polling, mouse movement, scroll wheel, direction keys, focus mode, and gyro aiming.
///
/// Extracted from MappingEngine to reduce its responsibilities. Operates on the shared
/// `EngineState` and reads controller data via `ControllerService` thread-safe properties.
extension MappingEngine {

    // MARK: - Joystick Polling Lifecycle

    func startJoystickPollingIfNeeded() {
        stopJoystickPollingInternal()

        let timer = DispatchSource.makeTimerSource(queue: pollingQueue)
        timer.schedule(deadline: .now(), repeating: Config.joystickPollInterval, leeway: .microseconds(100))
        timer.setEventHandler { [weak self] in
            let now = CFAbsoluteTimeGetCurrent()
            self?.processJoysticks(now: now)
            self?.processTouchpadMomentumTick(now: now)
        }
        timer.resume()
        joystickTimer = timer
    }

    func stopJoystickPollingInternal() {
        joystickTimer?.cancel()
        joystickTimer = nil

		let cleanup = state.lock.withLock {
			let cleanup = RoutingBoundaryCleanup(
				state: state,
				releaseAllModifiers: true
			)
			state.resetTransientInputState(consumingPendingButtonReleases: true)
			return cleanup
        }
		performRoutingBoundaryCleanup(cleanup)
		syncActiveManualLayerId()
    }

    // MARK: - Joystick Processing (called at 120Hz from pollingQueue)

    /// - Precondition: Must be called on pollingQueue
    nonisolated func processJoysticks(now: CFAbsoluteTime) {
        dispatchPrecondition(condition: .onQueue(pollingQueue))

        // Relay sends, haptics, SwipeTypingEngine calls, and handleButton
        // re-entry must not run while state.lock is held: button events on
        // inputQueue contend with this lock, and nesting it over relay/storage
        // locks risks an ordering inversion (see MappingEngine.setupBindings,
        // which deliberately releases the lock before calling handleButton).
        // State transitions are computed under the lock; side effects are
        // queued here and drained after unlock. Defers run LIFO, so declaring
        // the drain BEFORE the unlock guarantees it executes outside the lock
        // on every exit path, including early returns.
        var deferredIO: [() -> Void] = []
        defer { for action in deferredIO { action() } }

        state.lock.lock()
        defer { state.lock.unlock() }

        guard state.isEnabled, !state.isLocked, let settings = state.joystickSettings else { return }

        let dt = state.lastJoystickSampleTime > 0 ? now - state.lastJoystickSampleTime : Config.joystickPollInterval
        state.lastJoystickSampleTime = now

        let isFocusActive = state.isFocusActiveLocked(settings: settings, inputSimulator: inputSimulator)
        // focusEdge MUST be captured before updateFocusModeState runs — it syncs
        // wasFocusActive on an edge, which would make this comparison always
        // false and re-enable the double-haptic the suppression exists to stop.
        let focusEdge = isFocusActive != state.wasFocusActive
        updateFocusModeState(isFocusActive: isFocusActive, settings: settings, now: now, deferring: &deferredIO)

        // Gyro activation is resolved per tick by the shared helper (state.lock
        // is held here); focusEdge lets the gyro haptic tell a latch-driven
        // edge from one the focus handler already announced.
        let isGyroActive = state.gyroActiveLocked(isFocusActive: isFocusActive)
        updateGyroActivationState(
            isGyroActive: isGyroActive,
            settings: settings,
            focusEdgeThisTick: focusEdge,
            deferring: &deferredIO
        )

        // Single lock acquisition for all controller input state (cache-friendly snapshot)
        let controllerSnapshot = controllerService.snapshot()
		triggerMIDIOutput.update(
			left: Double(controllerSnapshot.leftTrigger), right: Double(controllerSnapshot.rightTrigger),
			leftConfiguration: settings.leftTriggerMIDI, rightConfiguration: settings.rightTriggerMIDI, now: now
		)
		// Resolve and normalize once, including keyboard, wheel and directory overlays.
		let activeLayer = state.effectiveActiveLayerIds.last.flatMap { state.layersById[$0] }
		let leftTuning = activeLayer?.leftStickTuning?.applied(to: settings.leftStick) ?? settings.leftStick
		let rightTuning = activeLayer?.rightStickTuning?.applied(to: settings.rightStick) ?? settings.rightStick
		let leftStick = StickCalibrationMeasurement.normalized(controllerSnapshot.leftStick, outerRange: leftTuning.outerRange)
		let rightStick = StickCalibrationMeasurement.normalized(controllerSnapshot.rightStick, outerRange: rightTuning.outerRange)
		let analogPrecisionMultiplier = settings.analogPrecisionMultiplier(
			leftTrigger: Double(controllerSnapshot.leftTrigger),
			rightTrigger: Double(controllerSnapshot.rightTrigger)
		)
		processGyroAiming(
			settings: settings,
			now: now,
			isGyroActive: isGyroActive,
			hasMotion: controllerSnapshot.hasMotion,
			isSteamController: controllerSnapshot.isSteamController
		)

        // Batch UI singleton reads: one lock per singleton instead of multiple per-property reads.
        // Previously 6 separate lock/unlock cycles across 3 singletons; now 3 total.
        let keyboardSnapshot = OnScreenKeyboardManager.shared.keyboardUISnapshot()
        let swipeSnapshot = SwipeTypingEngine.shared.swipeSnapshot()
        let remoteOverlayState = UniversalControlMouseRelay.shared.remoteOverlayState()
        let navigatorVisible = DirectoryNavigatorManager.shared.threadSafeIsVisible
            || remoteOverlayState.directoryNavigatorVisible

        // Swipe typing: left trigger toggles swipe mode, touchpad touch drives word boundaries
        let remoteKeyboardVisible = remoteOverlayState.keyboardVisible
        let keyboardVisible = keyboardSnapshot.visible || remoteKeyboardVisible
        let letterArea = keyboardSnapshot.letterArea
        let leftTrigger = controllerSnapshot.leftTrigger
        if keyboardVisible && state.swipeTypingEnabled {
            let isSwipeClickHeld = remoteKeyboardVisible
                ? UniversalControlMouseRelay.shared.isOutgoingRemoteLeftMouseButtonHeld
                : inputSimulator.isLeftMouseButtonHeld
            let wasSwipeActive = state.swipeTypingActive
            if !wasSwipeActive && leftTrigger > Config.swipeTriggerThreshold {
                state.swipeTypingActive = true
                state.wasTouchpadTouching = isSwipeClickHeld
                deferredIO.append {
                    if !remoteKeyboardVisible || !UniversalControlMouseRelay.shared.sendSwipeMode(active: true) {
                        SwipeTypingEngine.shared.activateMode()
                    }
                }
            } else if wasSwipeActive && leftTrigger < Config.swipeTriggerReleaseThreshold {
                // Click and trigger let go together: the release debounce below hasn't ended
                // the swipe yet, so end it here or the word would be lost.
                let endsSwipe = state.wasTouchpadTouching && !isSwipeClickHeld
                state.swipeTypingActive = false
                state.wasTouchpadTouching = false
                state.swipeClickReleaseFrames = 0
                deferredIO.append {
                    if endsSwipe,
                       !remoteKeyboardVisible || !UniversalControlMouseRelay.shared.sendSwipeEnd() {
                        SwipeTypingEngine.shared.endSwipe()
                    }
                    if !remoteKeyboardVisible || !UniversalControlMouseRelay.shared.sendSwipeMode(active: false) {
                        SwipeTypingEngine.shared.deactivateMode()
                    }
                }
            }

            if state.swipeTypingActive {
                let isClicking = isSwipeClickHeld
                let wasClicking = state.wasTouchpadTouching
                if isClicking && !wasClicking {
                    state.swipeClickReleaseFrames = 0
                    deferredIO.append { [controllerService] in
                        let beganRemotely = remoteKeyboardVisible
                            && UniversalControlMouseRelay.shared.sendSwipeBegin()
                        if !beganRemotely, letterArea.width > 0 && letterArea.height > 0,
                           let mouseEvent = CGEvent(source: nil) {
                            let quartz = mouseEvent.location
                            let screenHeight = CGFloat(CGDisplayPixelsHigh(CGMainDisplayID()))
                            let cocoaX = quartz.x
                            let cocoaY = screenHeight - quartz.y
                            // This click chooses a predicted word; starting a swipe would
                            // remove the bar before its button sees the mouse up.
                            if swipeSnapshot.state == .showingPredictions,
                               OnScreenKeyboardManager.shared.isOverPredictionBar(CGPoint(x: cocoaX, y: cocoaY)) {
                                return
                            }
                            let normalized = CGPoint(
                                x: (cocoaX - letterArea.origin.x) / letterArea.width,
                                y: 1.0 - (cocoaY - letterArea.origin.y) / letterArea.height
                            )
                            SwipeTypingEngine.shared.setCursorPosition(normalized)
                            SwipeTypingEngine.shared.beginSwipe()
                        } else if !beganRemotely {
                            SwipeTypingEngine.shared.beginSwipe()
                        }
                        controllerService.playHaptic(
                            intensity: Config.swipeBeginHapticIntensity,
                            sharpness: Config.swipeBeginHapticSharpness,
                            duration: Config.swipeBeginHapticDuration,
                            transient: true
                        )
                    }
                } else if !isClicking && wasClicking {
                    state.swipeClickReleaseFrames += 1
                    if state.swipeClickReleaseFrames >= 3 {
                        let swipeCursorPos = swipeSnapshot.cursorPosition
                        state.swipeClickReleaseFrames = 0
                        deferredIO.append { [controllerService, inputSimulator] in
                            let endedRemotely = remoteKeyboardVisible
                                && UniversalControlMouseRelay.shared.sendSwipeEnd()
                            // No swipe to end after a click on the prediction bar.
                            guard endedRemotely || SwipeTypingEngine.shared.endSwipe() else { return }
                            controllerService.playHaptic(
                                intensity: Config.swipeEndHapticIntensity,
                                sharpness: Config.swipeEndHapticSharpness,
                                duration: Config.swipeEndHapticDuration,
                                transient: true
                            )
                            if letterArea.width > 0 && letterArea.height > 0 {
                                let screenHeight = CGFloat(CGDisplayPixelsHigh(CGMainDisplayID()))
                                let cocoaX = swipeCursorPos.x * letterArea.width + letterArea.origin.x
                                let cocoaY = (1.0 - swipeCursorPos.y) * letterArea.height + letterArea.origin.y
                                let quartzY = screenHeight - cocoaY
                                inputSimulator.warpMouseTo(point: CGPoint(x: cocoaX, y: quartzY))
                            }
                        }
                    }
                } else if isClicking {
                    state.swipeClickReleaseFrames = 0
                }
                if isClicking || state.swipeClickReleaseFrames == 0 {
                    state.wasTouchpadTouching = isClicking
                }

                if remoteKeyboardVisible, isClicking {
                    let sensitivity = state.swipeTypingSensitivity
                    deferredIO.append {
                        _ = UniversalControlMouseRelay.shared.sendSwipeJoystick(
                            x: Double(leftStick.x),
                            y: Double(-leftStick.y),
                            sensitivity: sensitivity
                        )
                    }
                } else if swipeSnapshot.state == .swiping {
                    let sensitivity = state.swipeTypingSensitivity
                    deferredIO.append {
                        SwipeTypingEngine.shared.updateCursorFromJoystick(
                            x: Double(leftStick.x),
                            y: Double(-leftStick.y),
                            sensitivity: sensitivity
                        )
                    }
                }
            }
        } else if state.swipeTypingActive {
            state.swipeTypingActive = false
            state.wasTouchpadTouching = false
            deferredIO.append {
                if !UniversalControlMouseRelay.shared.sendSwipeMode(active: false) {
                    SwipeTypingEngine.shared.deactivateMode()
                }
            }
        }

        let swipeBlocksLeftStick = state.swipeTypingActive
            && (swipeSnapshot.state == .swiping || (remoteKeyboardVisible && inputSimulator.isLeftMouseButtonHeld))
        guard !swipeBlocksLeftStick else {
			// A held direction can be the very click that is swiping, so
			// directions wait for the stick to center.
			releaseStickOutputs(.left, stick: leftStick, settings: settings, waitsForCenter: true)
			releaseStickOutputs(.right, stick: rightStick, settings: settings, waitsForCenter: true)
            if state.commandWheelActive {
				updateCommandWheel(rightStick: rightStick, deferring: &deferredIO)
            }
            return
        }

        let effectiveLeftMode = leftTuning.mode
        let effectiveRightMode = rightTuning.mode

        if JoystickHandlerDiagnostics.pollDumpEnabled,
           abs(leftStick.x) > 0.05 || abs(leftStick.y) > 0.05 {
            NSLog("[CK_POLL_DUMP] poll leftStick=(%.2f,%.2f) effectiveLeftMode=%@",
                  leftStick.x, leftStick.y, "\(effectiveLeftMode)")
        }

        let leftInput = JoystickStickInput(
			stick: leftStick,
            side: .left,
            settings: settings,
            tuning: leftTuning,
			analogPrecisionMultiplier: analogPrecisionMultiplier,
            dt: dt,
            now: now
        )
		releaseStickOutputs(.left, stick: leftStick, settings: settings, notOwnedBy: effectiveLeftMode)
        effectiveLeftMode.strategy.process(leftInput, on: self)

        // Right stick navigates directory navigator when visible
        if navigatorVisible {
			releaseStickOutputs(.right, stick: rightStick, settings: settings)
            processDirectoryNavigatorStick(rightStick, now: now, deferring: &deferredIO)
        } else if state.commandWheelActive {
			releaseStickOutputs(.right, stick: rightStick, settings: settings)
            updateCommandWheel(rightStick: rightStick, deferring: &deferredIO)
        } else {
            let rightInput = JoystickStickInput(
				stick: rightStick,
                side: .right,
                settings: settings,
                tuning: rightTuning,
				analogPrecisionMultiplier: analogPrecisionMultiplier,
                dt: dt,
                now: now
            )
			releaseStickOutputs(.right, stick: rightStick, settings: settings, notOwnedBy: effectiveRightMode)
            effectiveRightMode.strategy.process(rightInput, on: self)
        }
    }

    // MARK: - Stick Handoff

	/// Lets go of keys and directions a stick still holds when its new mode, or
	/// the overlay using the stick, doesn't track them (`notOwnedBy: nil`).
	///
	/// A direction that itself holds a layer or overlay open stays pressed until
	/// the stick centers. Releasing it sooner would close the layer, hand the
	/// stick back, and press it again on the next tick.
	/// - Precondition: `state.lock` is held.
	nonisolated private func releaseStickOutputs(
		_ side: JoystickSide,
		stick: CGPoint,
		settings: JoystickSettings,
		notOwnedBy mode: StickMode? = nil,
		waitsForCenter: Bool = false
	) {
		let keys = side == .left ? state.leftStickHeldKeys : state.rightStickHeldKeys
		if !keys.isEmpty, mode != .wasdKeys, mode != .arrowKeys {
			keys.forEach { inputSimulator.keyUp($0) }
			if side == .left { state.leftStickHeldKeys = [] } else { state.rightStickHeldKeys = [] }
		}

		let directions = side == .left ? state.leftStickHeldDirectionButtons : state.rightStickHeldDirectionButtons
		guard !directions.isEmpty, mode != .custom, mode != .dpad else { return }
		var remaining: Set<ControllerButton> = []
		if hypot(Double(stick.x), Double(stick.y)) > smallestDirectionDeadzone(side, settings: settings) {
			let overlayButtons = [state.onScreenKeyboardButton, state.laserPointerButton,
				state.directoryNavigatorButton, state.commandWheelButton].compactMap { $0 }
			remaining = waitsForCenter
				? directions
				: directions.intersection(state.buttonsActingAsLayerActivators.union(overlayButtons))
		}
		if side == .left {
			updateHeldDirectionButtons(remaining, heldButtons: &state.leftStickHeldDirectionButtons)
		} else {
			updateHeldDirectionButtons(remaining, heldButtons: &state.rightStickHeldDirectionButtons)
		}
	}

	/// The direction may have been pressed under another layer's deadzone than
	/// the one active now, so "centered" means inside all of them. Deadzones that
	/// can't press a direction don't count: a mouse deadzone of 0 would keep the
	/// direction down on any stick that rests slightly off center.
	/// - Precondition: `state.lock` is held.
	nonisolated private func smallestDirectionDeadzone(_ side: JoystickSide, settings: JoystickSettings) -> Double {
		let base = side == .left ? settings.leftStick : settings.rightStick
		let layered = state.effectiveActiveLayerIds.compactMap { id -> StickTuning? in
			let layer = state.layersById[id]
			return (side == .left ? layer?.leftStickTuning : layer?.rightStickTuning)?.applied(to: base)
		}
		return ([base] + layered).flatMap { tuning -> [Double] in
			switch tuning.mode {
			case .custom: return tuning.customDirectionLayout.directions.map(tuning.customDeadzone(for:))
			case .dpad: return [side == .left ? tuning.mouseDeadzone : tuning.scrollDeadzone]
			default: return []
			}
		}.min() ?? .infinity // Nothing could press it again, so let go now.
	}

    // MARK: - Directory Navigator Stick Navigation

    /// Converts right stick input into directory navigator navigation commands.
    /// Uses a deadzone + throttle approach: the first deflection triggers immediately,
    /// then repeats at the D-pad repeat interval while held.
    nonisolated func processDirectoryNavigatorStick(_ stick: CGPoint, now: CFAbsoluteTime, deferring deferredIO: inout [() -> Void]) {
        let deadzone: Double = state.joystickSettings?.rightStick.mouseDeadzone ?? 0.4
        let magnitude = sqrt(Double(stick.x * stick.x + stick.y * stick.y))

        guard magnitude > deadzone else {
            state.directoryNavStickWasInDeadzone = true
            return
        }

        // Determine dominant axis direction
        let button: ControllerButton
        if abs(stick.x) > abs(stick.y) {
            button = stick.x > 0 ? .dpadRight : .dpadLeft
        } else {
            button = stick.y > 0 ? .dpadUp : .dpadDown
        }

        let justEntered = state.directoryNavStickWasInDeadzone
        state.directoryNavStickWasInDeadzone = false

        if justEntered {
            // First deflection — move immediately
            state.directoryNavLastMoveTime = now
            deferredIO.append { Self.dispatchDirectoryNavigation(button) }
        } else if now - state.directoryNavLastMoveTime >= Config.dpadRepeatInterval {
            // Repeat at dpad interval
            state.directoryNavLastMoveTime = now
            deferredIO.append { Self.dispatchDirectoryNavigation(button) }
        }
    }

    /// Relay-or-local dispatch for a directory navigator move. Runs outside
    /// state.lock (network send + MainActor hop).
    private nonisolated static func dispatchDirectoryNavigation(_ button: ControllerButton) {
        if UniversalControlMouseRelay.shared.sendDirectoryNavigation(button) {
            return
        }
        Task { @MainActor in
            DirectoryNavigatorManager.shared.handleDPadNavigation(button)
        }
    }

    // MARK: - Command Wheel Update

    /// Updates the command wheel selection from the right stick input.
    /// Called from processJoysticks() when the command wheel is active.
    nonisolated func updateCommandWheel(rightStick: CGPoint, deferring deferredIO: inout [() -> Void]) {
        let altMods = state.wheelAlternateModifiers
        deferredIO.append {
            let alternateHeld: Bool = {
                guard altMods.command || altMods.option || altMods.shift || altMods.control else { return false }
                let flags = CGEventSource.flagsState(.combinedSessionState)
                if altMods.command && !flags.contains(.maskCommand) { return false }
                if altMods.option && !flags.contains(.maskAlternate) { return false }
                if altMods.shift && !flags.contains(.maskShift) { return false }
                if altMods.control && !flags.contains(.maskControl) { return false }
                return true
            }()
            if UniversalControlMouseRelay.shared.sendCommandWheelUpdate(stick: rightStick, alternateHeld: alternateHeld) {
                return
            }
			DispatchQueue.main.async { [weak self] in
				guard let self, self.state.lock.withLock({ self.state.isEnabled && self.state.commandWheelActive }) else { return }
                CommandWheelManager.shared.setShowingAlternate(alternateHeld)
                CommandWheelManager.shared.updateSelection(stickX: rightStick.x, stickY: rightStick.y)
            }
        }
    }

    // MARK: - Stick Smoothing

    nonisolated func smoothStick(_ raw: CGPoint, previous: CGPoint, dt: TimeInterval) -> CGPoint {
        JoystickMath.smoothStick(raw, previous: previous, dt: dt,
                                 minCutoff: Config.joystickMinCutoffFrequency,
                                 maxCutoff: Config.joystickMaxCutoffFrequency)
    }

    // MARK: - Scroll Double-Tap Boost

    nonisolated func updateScrollDoubleTapState(rawStick: CGPoint, tuning: StickTuning, now: TimeInterval) {
        let deadzone = tuning.scrollDeadzone
        let magnitudeSquared = rawStick.x * rawStick.x + rawStick.y * rawStick.y
        let deadzoneSquared = deadzone * deadzone
        let isOutside = magnitudeSquared > deadzoneSquared

        if state.scrollBoostDirection != 0, isOutside {
            let currentDirection = rawStick.y >= 0 ? 1 : -1
            if abs(rawStick.y) >= abs(rawStick.x) * Config.scrollTapDirectionRatio,
               currentDirection != state.scrollBoostDirection {
                state.scrollBoostDirection = 0
            }
        }

        if isOutside {
            state.rightStickWasOutsideDeadzone = true
            state.rightStickPeakYAbs = max(state.rightStickPeakYAbs, abs(Double(rawStick.y)))
            if abs(rawStick.y) >= abs(rawStick.x) * Config.scrollTapDirectionRatio {
                state.rightStickLastDirection = rawStick.y >= 0 ? 1 : -1
            }
            return
        }

        guard state.rightStickWasOutsideDeadzone else { return }
        state.rightStickWasOutsideDeadzone = false

        if state.rightStickPeakYAbs >= Config.scrollTapThreshold, state.rightStickLastDirection != 0 {
            if now - state.lastRightStickTapTime <= Config.scrollDoubleTapWindow,
               state.rightStickLastDirection == state.lastRightStickTapDirection {
                state.scrollBoostDirection = state.rightStickLastDirection
            }
            state.lastRightStickTapTime = now
            state.lastRightStickTapDirection = state.rightStickLastDirection
        }

        state.rightStickPeakYAbs = 0
        state.rightStickLastDirection = 0
    }

    // MARK: - Gyro Aiming Helpers

    /// Smooth deadzone ramp: returns 0 below deadzone, quadratic ease-in through
    /// a transition zone of width `deadzone`, then linear above `2 * deadzone`.
    /// Eliminates the hard cutoff discontinuity that causes stutter at the boundary.
    nonisolated func smoothDeadzone(_ value: Double, deadzone: Double) -> Double {
        JoystickMath.smoothDeadzone(value, deadzone: deadzone)
    }

    // MARK: - Mouse Movement (incl. Focus Mode + Gyro Aiming)

    nonisolated func updateFocusModeState(isFocusActive: Bool, settings: JoystickSettings, now: CFAbsoluteTime, deferring deferredIO: inout [() -> Void]) {
        let wasFocusActive = state.wasFocusActive

        if isFocusActive != wasFocusActive {
            state.wasFocusActive = isFocusActive
            deferredIO.append { [self] in
				performFocusModeHaptic(
					entering: isFocusActive,
					enabled: settings.focusModeHapticsEnabled
				)

                if !UniversalControlMouseRelay.shared.sendFocusMode(active: isFocusActive) {
                    Task { @MainActor in
                        if isFocusActive {
                            FocusModeIndicator.shared.show()
                        } else {
                            FocusModeIndicator.shared.hide()
                        }
                    }
                }
            }

            if !isFocusActive {
                state.focusExitTime = now
                state.currentMultiplier = settings.focusMultiplier
            }
        } else if isFocusActive {
            deferredIO.append {
                if UniversalControlMouseRelay.shared.sendFocusMode(active: true) {
                    Task { @MainActor in
                        FocusModeIndicator.shared.hide()
                    }
                } else {
                    Task { @MainActor in
                        FocusModeIndicator.shared.show()
                    }
                }
            }
        }
    }

	/// Tracks gyro activation edges: calibration prep + filter resets on any
	/// activation (focus entry, toggle-on, hold-press, pause-release, profile load
	/// in always-on), plus an activation haptic. The haptic plays on every gyro
	/// edge in every mode — including latch-driven edges in legacy focusModifier
	/// mode (a silent toggle would be guess-and-check) — except when the edge IS
	/// this tick's focus edge in legacy mode, which the focus handler already
	/// announced.
	/// - Precondition: caller holds `state.lock` (invoked from the poll tick).
	nonisolated func updateGyroActivationState(
		isGyroActive: Bool,
		settings: JoystickSettings,
		focusEdgeThisTick: Bool,
		deferring deferredIO: inout [() -> Void]
	) {
		guard isGyroActive != state.wasGyroActive else { return }
		state.wasGyroActive = isGyroActive

		if isGyroActive {
			let calibrationDelay = Self.focusModeGyroCalibrationDelay(
				isSteamController: controllerService.threadSafeIsSteamController,
				hapticsEnabled: settings.focusModeHapticsEnabled
			)
			controllerService.prepareForGyroAimingActivation(calibrationDelay: calibrationDelay)
			state.gyroFilterX.reset()
			state.gyroFilterY.reset()
			state.lastGyroTime = 0
		}

		let focusHandlerCoversThisEdge = settings.gyroActivationMode == .focusModifier && focusEdgeThisTick
		if settings.focusModeHapticsEnabled && !focusHandlerCoversThisEdge {
			deferredIO.append { [self] in
				performFocusModeHaptic(entering: isGyroActive, enabled: true)
			}
		}
	}

	nonisolated func processGyroAiming(
		settings: JoystickSettings,
		now: CFAbsoluteTime,
		isGyroActive: Bool,
		hasMotion: Bool,
		isSteamController: Bool
	) {
        if isGyroActive && hasMotion {
            let (pitchRate, rollRate) = controllerService.consumeAverageMotionRates()

            // Skip filter update if no new gyro samples arrived this tick
            // (poll at 120Hz can outpace gyro at ~100Hz); avoids feeding false zeros
            if pitchRate != 0 || rollRate != 0 {
                let gyroDeadzone = settings.gyroAimingDeadzone
                let mult = settings.gyroAimingMultiplier
                // Bias drift while gyro stays active is handled at the sensor
                // layer: both the Steam and DS4 paths continuously recenter
                // their bias while the controller rests (see SteamGyroBias /
                // DS4GyroRecenter). The engine deliberately does no idle
                // recalibration here — an engine-level quiet-window reset would
                // wipe converged calibrations and misread slow pans as rest.

                // Smooth deadzone ramp: quadratic ease-in over a transition zone
                // avoids the hard cutoff discontinuity that causes stutter at the boundary
				let horizontalBoost = isSteamController
					? Config.steamGyroAimingRollBoost
					: Config.gyroAimingRollBoost
                let gyroDx = -smoothDeadzone(abs(rollRate), deadzone: gyroDeadzone)
					* (rollRate < 0 ? -1.0 : 1.0) * mult * horizontalBoost
                let gyroDy = -smoothDeadzone(abs(pitchRate), deadzone: gyroDeadzone)
                    * (pitchRate < 0 ? -1.0 : 1.0) * mult

				let filteredDx: Double
				let filteredDy: Double
				if isSteamController {
					filteredDx = gyroDx
					filteredDy = gyroDy
                } else {
					// 1-Euro filter: adaptive smoothing (heavy at low speed, minimal at high speed)
					let dt: Double
					if state.lastGyroTime > 0 {
						dt = max(now - state.lastGyroTime, 1.0 / 240.0)
					} else {
						dt = Config.joystickPollInterval
					}
					state.lastGyroTime = now

					filteredDx = state.gyroFilterX.filter(gyroDx, dt: dt)
					filteredDy = state.gyroFilterY.filter(gyroDy, dt: dt)
				}

                if abs(filteredDx) > 0.01 || abs(filteredDy) > 0.01 {
                    inputSimulator.moveMouse(dx: CGFloat(filteredDx), dy: CGFloat(filteredDy))
                }
            }
        } else {
			if hasMotion {
				controllerService.clearAccumulatedMotionRates()
			}
            // Reset filter state when gyro is inactive so there's no stale residual on re-entry
            if state.lastGyroTime > 0 {
                state.gyroFilterX.reset()
                state.gyroFilterY.reset()
                state.lastGyroTime = 0
            }
        }
    }

    nonisolated func processMouseMovement(
		_ stick: CGPoint,
		tuning: StickTuning,
		settings: JoystickSettings,
		analogPrecisionMultiplier: Double,
		now: CFAbsoluteTime
    ) {
        let isFocusActive = state.isFocusActiveLocked(settings: settings, inputSimulator: inputSimulator)

        if state.focusExitTime > 0 && (now - state.focusExitTime) < Config.focusExitPauseDuration {
            return
        }

        guard let magnitude = JoystickMath.circularDeadzone(
            x: Double(stick.x), y: Double(stick.y), deadzone: tuning.mouseDeadzone
        ) else { return }

        let normalizedMagnitude = JoystickMath.normalizedMagnitude(magnitude, deadzone: tuning.mouseDeadzone)
        let acceleratedMagnitude = pow(normalizedMagnitude, tuning.mouseAccelerationExponent)

		let baseTargetMultiplier = isFocusActive ? settings.focusMultiplier : tuning.mouseMultiplier
		let targetMultiplier = baseTargetMultiplier * analogPrecisionMultiplier

        if state.currentMultiplier == 0 {
            state.currentMultiplier = targetMultiplier
        }

        state.currentMultiplier += Config.focusMultiplierSmoothingAlpha * (targetMultiplier - state.currentMultiplier)

        let scale = acceleratedMagnitude * state.currentMultiplier / magnitude
		let oriented = tuning.mouseOrientation.orient(stick)
		let dx = oriented.x * scale
		let dy = (tuning.invertMouseY ? oriented.y : -oriented.y) * scale

        inputSimulator.moveMouse(dx: dx, dy: dy)
        usageStatsService?.recordJoystickMouseDistance(dx: Double(dx), dy: Double(dy))
    }

    // MARK: - Scrolling

    nonisolated func processScrolling(_ stick: CGPoint, rawStick: CGPoint, tuning: StickTuning, settings: JoystickSettings, now: TimeInterval) {
        guard let magnitude = JoystickMath.circularDeadzone(
            x: Double(stick.x), y: Double(stick.y), deadzone: tuning.scrollDeadzone
        ) else { return }

        let normalizedMag = JoystickMath.normalizedMagnitude(magnitude, deadzone: tuning.scrollDeadzone)
        let acceleratedMagnitude = pow(normalizedMag, tuning.scrollAccelerationExponent)
        let scale = acceleratedMagnitude * tuning.scrollMultiplier / magnitude

        let effectiveX = JoystickMath.scrollEffectiveX(
            stickX: Double(stick.x), stickY: Double(stick.y),
            thresholdRatio: Config.scrollHorizontalThresholdRatio
        )

		var delta = JoystickMath.scrollDelta(
			effectiveX: Double(effectiveX),
			stickY: Double(stick.y),
			scale: Double(scale),
			invertX: tuning.invertScrollX,
			invertY: tuning.invertScrollY
		)

        if state.scrollBoostDirection != 0,
           (rawStick.y >= 0 ? 1 : -1) == state.scrollBoostDirection {
			delta.y *= settings.scrollBoostMultiplier
        }

        inputSimulator.scroll(
            event: ScrollEvent(
				dx: delta.x,
				dy: delta.y,
                phase: nil,
                momentumPhase: nil,
                isContinuous: false,
                flags: inputSimulator.getHeldModifiers()
            )
        )
		usageStatsService?.recordScrollDistance(dx: Double(delta.x), dy: Double(delta.y))
    }

    // MARK: - Direction Keys (WASD / Arrow)

    nonisolated func processDirectionKeys(
        stick: CGPoint,
        deadzone: Double,
        mode: StickMode,
        heldKeys: inout Set<CGKeyCode>,
        invertY: Bool
    ) {
        let upKey: CGKeyCode = mode == .wasdKeys ? 13 : 126
        let downKey: CGKeyCode = mode == .wasdKeys ? 1 : 125
        let leftKey: CGKeyCode = mode == .wasdKeys ? 0 : 123
        let rightKey: CGKeyCode = mode == .wasdKeys ? 2 : 124

        var targetKeys: Set<CGKeyCode> = []

        let magnitudeSquared = stick.x * stick.x + stick.y * stick.y
        let deadzoneSquared = deadzone * deadzone

        if magnitudeSquared > deadzoneSquared {
            let stickX = Double(stick.x)
            let stickY = Double(stick.y) * (invertY ? -1.0 : 1.0)
            let threshold = 0.4

            if stickY > threshold {
                targetKeys.insert(upKey)
            } else if stickY < -threshold {
                targetKeys.insert(downKey)
            }

            if stickX > threshold {
                targetKeys.insert(rightKey)
            } else if stickX < -threshold {
                targetKeys.insert(leftKey)
            }
        }

        for key in heldKeys {
            if !targetKeys.contains(key) {
                inputSimulator.keyUp(key)
            }
        }

        for key in targetKeys {
            if !heldKeys.contains(key) {
                inputSimulator.keyDown(key, modifiers: [])
            }
        }

        heldKeys = targetKeys
    }

    // MARK: - Axis Direction Buttons (WASD / Arrow)

    nonisolated func processAxisDirectionButtons(
        stick: CGPoint,
        side: JoystickSide,
        deadzone: Double,
        heldButtons: inout Set<ControllerButton>,
        invertY: Bool
    ) {
        let targetButtons = JoystickDirectionResolver.activeAxisButtons(
            stick: stick,
            side: side,
            deadzone: deadzone,
            invertY: invertY
        )
        updateHeldDirectionButtons(targetButtons, heldButtons: &heldButtons)
    }

    // MARK: - Custom Direction Buttons

    /// D-Pad stick mode: maps stick deflection to the controller's D-pad
    /// buttons (8-way; diagonals press two), pressing/releasing on threshold
    /// crossing. Same held-set bookkeeping as custom direction buttons.
    nonisolated func processDPadDirectionButtons(
        stick: CGPoint,
        side: JoystickSide,
        tuning: StickTuning,
        heldButtons: inout Set<ControllerButton>
    ) {
        let deadzone = side == .left ? tuning.mouseDeadzone : tuning.scrollDeadzone
        let invertY = side == .left ? tuning.invertMouseY : tuning.invertScrollY
        let directions = JoystickDirectionResolver.activeAxisDirections(
            stick: stick,
            deadzone: deadzone,
            invertY: invertY
        )
        let targetButtons: Set<ControllerButton> = Set(directions.compactMap { direction in
            switch direction {
            case .up: return .dpadUp
            case .down: return .dpadDown
            case .left: return .dpadLeft
            case .right: return .dpadRight
            case .upLeft, .upRight, .downLeft, .downRight: return nil  // activeAxisDirections returns cardinals only
            }
        })
        if JoystickHandlerDiagnostics.pollDumpEnabled,
           abs(stick.x) > 0.05 || abs(stick.y) > 0.05 {
            NSLog("[CK_POLL_DUMP] dpadStrategy side=%@ stick=(%.2f,%.2f) dz=%.2f invY=%d dirs=%@ targets=%@",
                  side == .left ? "L" : "R", stick.x, stick.y, deadzone, invertY ? 1 : 0,
                  directions.map { "\($0)" }.joined(separator: ","),
                  targetButtons.map { $0.rawValue }.sorted().joined(separator: ","))
        }
        updateHeldDirectionButtons(targetButtons, heldButtons: &heldButtons)
    }

    nonisolated func processCustomDirectionButtons(
        stick: CGPoint,
        side: JoystickSide,
        tuning: StickTuning,
        heldButtons: inout Set<ControllerButton>
    ) {
		let usesAxisMovement = tuning.customDirectionLayout == .fourWay &&
			customDirectionMappingsUseAxisMovement(side: side)
		let previousDirection = heldButtons.count == 1
			? heldButtons.first?.joystickDirection
			: nil
		let targetButtons = usesAxisMovement
			? JoystickDirectionResolver.activeAxisButtons(
				stick: stick,
				side: side,
				tuning: tuning
			)
			: JoystickDirectionResolver.activeButtons(
				stick: stick,
				side: side,
				tuning: tuning,
				previousDirection: previousDirection
			)
        updateHeldDirectionButtons(targetButtons, heldButtons: &heldButtons)
		processCustomDirectionScrollActions(targetButtons, stick: stick, side: side, tuning: tuning)
    }

	/// Caller holds the engine state lock.
	nonisolated func customDirectionMappingsUseAxisMovement(side: JoystickSide) -> Bool {
		guard let profile = state.activeProfile else { return false }

		return ControllerButton.joystickDirectionButtons(side: side).allSatisfy { button in
			guard let mapping = ButtonMappingResolutionPolicy.resolve(
				button: button,
				profile: profile,
				activeLayerIds: state.effectiveActiveLayerIds,
				layerActivatorMap: state.layerActivatorMap
			) else {
				return false
			}

			return mapping.isJoystickAxisMovementMapping
		}
	}

	nonisolated private func processCustomDirectionScrollActions(
		_ targetButtons: Set<ControllerButton>,
		stick: CGPoint,
		side: JoystickSide,
		tuning: StickTuning
	) {
		guard let profile = state.activeProfile else { return }

		for button in targetButtons {
			guard let mapping = ButtonMappingResolutionPolicy.resolve(
				button: button,
				profile: profile,
				activeLayerIds: state.effectiveActiveLayerIds,
				layerActivatorMap: state.layerActivatorMap
			),
				mapping.effectiveActionType == .keyPress,
				let keyCode = mapping.keyCode,
				KeyCodeMapping.isScrollAction(keyCode),
				let amount = customDirectionScrollAmount(
					button: button,
					stick: stick,
					side: side,
					tuning: tuning,
					scrollActionSettings: mapping.scrollActionSettings
				)
			else {
				continue
			}

			let delta = KeyCodeMapping.scrollDelta(for: keyCode, amount: amount)
			guard delta.dx != 0 || delta.dy != 0 else { continue }

			let flags = inputSimulator.getHeldModifiers().union(mapping.modifiers.cgEventFlags)
			inputSimulator.scroll(
				event: ScrollEvent(
					dx: delta.dx,
					dy: delta.dy,
					phase: nil,
					momentumPhase: nil,
					isContinuous: true,
					flags: flags
				)
			)
			usageStatsService?.recordScrollDistance(dx: Double(delta.dx), dy: Double(delta.dy))
		}
	}

	nonisolated private func customDirectionScrollAmount(
		button: ControllerButton,
		stick: CGPoint,
		side: JoystickSide,
		tuning: StickTuning,
		scrollActionSettings: ScrollActionSettings?
	) -> CGFloat? {
		guard let direction = button.joystickDirection else { return nil }

		let deadzone = tuning.customDeadzone(for: direction)

		let axisMagnitude: Double
		switch direction {
		case .up, .down:
			axisMagnitude = abs(Double(stick.y))
		case .left, .right:
			axisMagnitude = abs(Double(stick.x))
		case .upLeft, .upRight, .downLeft, .downRight:
			axisMagnitude = sqrt(Double(stick.x * stick.x + stick.y * stick.y))
		}

		guard axisMagnitude > deadzone else { return nil }
		let normalized = min(1.0, max(0.0, JoystickMath.normalizedMagnitude(axisMagnitude, deadzone: deadzone)))
		let accelerationExponent = scrollActionSettings?.accelerationExponent ?? tuning.scrollAccelerationExponent
		let multiplier = scrollActionSettings?.scrollMultiplier ?? tuning.scrollMultiplier
		let accelerated = pow(normalized, accelerationExponent)
		let amount = accelerated * multiplier
		guard amount > 0 else { return nil }
		return CGFloat(amount)
	}

    nonisolated private func updateHeldDirectionButtons(
        _ targetButtons: Set<ControllerButton>,
        heldButtons: inout Set<ControllerButton>
    ) {
        let releasedButtons = heldButtons.subtracting(targetButtons)
        let pressedButtons = targetButtons.subtracting(heldButtons)

        heldButtons = targetButtons

        guard !releasedButtons.isEmpty || !pressedButtons.isEmpty else { return }

        // Called from stick strategies with state.lock held. handleButton takes
        // storage.lock and can run the chord pipeline, so escape the lock by
        // re-enqueueing on pollingQueue (serial — runs after the current tick
        // releases the lock, preserving event order).
        pollingQueue.async { [weak self] in
            guard let self else { return }
            // Release first so moving between directions never leaves a stale held mapping.
            for button in releasedButtons {
                self.controllerService.handleButton(button, pressed: false)
            }
            for button in pressedButtons {
                self.controllerService.handleButton(button, pressed: true)
            }
        }
    }

    // MARK: - Focus Mode Haptics

	nonisolated static func focusModeGyroCalibrationDelay(
		isSteamController: Bool,
		hapticsEnabled: Bool
	) -> TimeInterval {
		guard isSteamController, hapticsEnabled else { return 0 }
		return Config.focusEntryHapticDuration + 0.08
	}

	nonisolated func performFocusModeHaptic(entering: Bool, enabled: Bool) {
		guard enabled else { return }
        let intensity: Float = entering ? Config.focusEntryHapticIntensity : Config.focusExitHapticIntensity
        let sharpness: Float = entering ? Config.focusEntryHapticSharpness : Config.focusExitHapticSharpness
        let duration: TimeInterval = entering ? Config.focusEntryHapticDuration : Config.focusExitHapticDuration
        controllerService.playHaptic(intensity: intensity, sharpness: sharpness, duration: duration)
    }

    /// Releases all direction keys for both sticks (called on disable)
    nonisolated func releaseAllDirectionKeys() {
        let (leftKeys, rightKeys, directionButtons) = state.lock.withLock {
            let left = state.leftStickHeldKeys
            let right = state.rightStickHeldKeys
            let directions = state.leftStickHeldDirectionButtons.union(state.rightStickHeldDirectionButtons)
            state.leftStickHeldKeys.removeAll()
            state.rightStickHeldKeys.removeAll()
            state.leftStickHeldDirectionButtons.removeAll()
            state.rightStickHeldDirectionButtons.removeAll()
            return (left, right, directions)
        }

        for key in leftKeys {
            inputSimulator.keyUp(key)
        }
        for key in rightKeys {
            inputSimulator.keyUp(key)
        }
        for button in directionButtons {
            controllerService.handleButton(button, pressed: false)
        }
    }
}

/// Env-gated (CK_POLL_DUMP=1) diagnostics for the 120Hz polling loop. Off by
/// default; used to bring up stickless 8BitDo pads where the d-pad arrives via
/// the left-stick path. Logs effective stick mode + resolved d-pad directions.
enum JoystickHandlerDiagnostics {
    static let pollDumpEnabled = ProcessInfo.processInfo.environment["CK_POLL_DUMP"] == "1"
}

private extension KeyMapping {
	var isJoystickAxisMovementMapping: Bool {
		keyCode != nil
			&& modifiers == ModifierFlags()
			&& macroId == nil
			&& scriptId == nil
			&& systemCommand == nil
			&& isHoldModifier
	}
}
