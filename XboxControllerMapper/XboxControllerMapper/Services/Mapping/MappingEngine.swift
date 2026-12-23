import Foundation
import Combine
import CoreGraphics

/// Orchestrates game controller input to keyboard/mouse output mapping
///
/// The MappingEngine is the central coordinator that:
/// 1. Listens to controller input events from ControllerService
/// 2. Looks up appropriate mappings from the active Profile
/// 3. Applies complex mapping logic (chords, long-holds, double-taps)
/// 4. Simulates keyboard/mouse output via InputSimulator
/// 5. Tracks joystick input and provides mouse movement
///
/// **Key Features:**
/// - **Chord Detection** - Multiple buttons pressed simultaneously trigger combined action
/// - **Long-Hold Detection** - Different action when button held >500ms threshold
/// - **Double-Tap Detection** - Different action on rapid double-press within time window
/// - **Repeat-While-Held** - Key repeats continuously while button is held
/// - **Hold Modifiers** - Button acts as modifier key (Cmd, Option, Shift, Control) while held
/// - **Joystick Mapping** - Left stick → mouse movement, Right stick → scroll wheel
/// - **Focus Mode** - Sensitivity boost when app window in focus
/// - **App-Specific Overrides** - Different mappings per application (bundle ID)
///
/// **Thread Safety:** @MainActor isolation with internal NSLock for nonisolated callbacks
///
/// **Performance:** Polling @ 120Hz with UI throttled to 15Hz refresh rate
///
/// **Configuration:** Tunable parameters in `Config.swift`
///
/// Sub-services (implemented as extensions on MappingEngine):
/// - `JoystickHandler` — joystick polling, mouse/scroll movement, direction keys, focus mode, gyro
/// - `TouchpadInputHandler` — touchpad movement, two-finger gestures, momentum scrolling
/// - `MotionInputHandler` — gyro gesture detection and execution
/// - `UIIntegrationService` — on-screen keyboard, command wheel, laser pointer, directory navigator

@MainActor
class MappingEngine: ObservableObject {
	nonisolated let triggerMIDIOutput: TriggerMIDIOutput
    @Published var isEnabled = true
	@Published private(set) var inputPreviewCount = 0
	@Published private(set) var waitingForNeutralInput = false
	private var nativeControllerMute: UUID?
	private var inputPreviewTokens: Set<UUID> = []
	private var pendingPreviewReleases: Set<UUID> = []
	private var sequencePhysicalObserver: UUID?
	private var previewReleaseTask: Task<Void, Never>?
    @Published var isLocked = false
	/// Highest-priority manually activated layer, for UI presentation.
	/// App-activated layers are intentionally excluded from editor selection.
	@Published private(set) var activeManualLayerId: UUID?
	/// Highest-priority effective layer, including app activation. Presentation
	/// only; editor scope remains an independent user choice.
	@Published private(set) var activeRuntimeLayerId: UUID?

    let controllerService: ControllerService
    let profileManager: ProfileManager
	let appMonitor: AppMonitor
    nonisolated let inputSimulator: InputSimulatorProtocol
	nonisolated let codexMicroOutput: any CodexMicroOutputProtocol
    let inputLogService: InputLogService?
    nonisolated let usageStatsService: UsageStatsService?
    nonisolated let mappingExecutor: MappingExecutor
    nonisolated let scriptEngine: ScriptEngine

    // MARK: - Thread-Safe State

    let inputQueue = DispatchQueue(label: "com.xboxmapper.input", qos: .userInteractive)
    let pollingQueue = DispatchQueue(label: "com.xboxmapper.polling", qos: .userInteractive)

    let state = EngineState()

    struct RoutingBoundaryCleanup {
		let heldMappings: [KeyMapping]
		let leftKeys: Set<CGKeyCode>
		let rightKeys: Set<CGKeyCode>
		let directionButtons: Set<ControllerButton>
		let releaseAllModifiers: Bool

		init(
			state: EngineState,
			releaseAllModifiers: Bool = false,
			preservingHeldActionsFor preservedHeldButtons: Set<ControllerButton> = []
		) {
			heldMappings = state.heldButtons.compactMap { button, mapping in
				preservedHeldButtons.contains(button) ? nil : mapping
			}
			leftKeys = state.leftStickHeldKeys
			rightKeys = state.rightStickHeldKeys
			directionButtons = state.leftStickHeldDirectionButtons
				.union(state.rightStickHeldDirectionButtons)
			let hasActiveRoutingState = !heldMappings.isEmpty
				|| !leftKeys.isEmpty
				|| !rightKeys.isEmpty
				|| !directionButtons.isEmpty
				|| !state.physicalButtonResolutions.isEmpty
				|| state.onScreenKeyboardButton != nil
				|| state.laserPointerButton != nil
				|| state.directoryNavigatorButton != nil
				|| state.commandWheelButton != nil
			self.releaseAllModifiers = releaseAllModifiers && hasActiveRoutingState
		}
    }

    // Joystick polling
    var joystickTimer: DispatchSourceTimer?

    private var cancellables = Set<AnyCancellable>()

    init(
		controllerService: ControllerService,
		profileManager: ProfileManager,
		appMonitor: AppMonitor,
		inputSimulator: InputSimulatorProtocol = InputSimulator(),
		inputLogService: InputLogService? = nil,
		usageStatsService: UsageStatsService? = nil,
		codexMicroOutput: any CodexMicroOutputProtocol = CodexMicroBridgeService.shared,
		midiService: any MIDIControlChangeSending = VirtualMIDIService.shared
	) {
        self.controllerService = controllerService
        self.profileManager = profileManager
        self.appMonitor = appMonitor
        self.inputSimulator = inputSimulator
		self.codexMicroOutput = codexMicroOutput
        self.inputLogService = inputLogService
        self.usageStatsService = usageStatsService

        // Create script engine for JavaScript scripting support
        let engine = ScriptEngine(
            inputSimulator: inputSimulator,
            inputQueue: inputQueue,
            controllerService: controllerService,
            inputLogService: inputLogService
        )
        self.scriptEngine = engine
		self.triggerMIDIOutput = TriggerMIDIOutput(sender: midiService)

		self.mappingExecutor = MappingExecutor(
			inputSimulator: inputSimulator,
			inputQueue: inputQueue,
			inputLogService: inputLogService,
			profileManager: profileManager,
			usageStatsService: usageStatsService,
			scriptEngine: engine,
			midiService: midiService
		)

        // Set up on-screen keyboard manager with our input simulator
        OnScreenKeyboardManager.shared.setInputSimulator(inputSimulator)
        // The Wiimote pointer posts through this same simulator so held
        // mapped clicks turn its moves into drags (see wiimotePointerSimulator).
        controllerService.wiimotePointerSimulator = inputSimulator
        Task { @MainActor in
            if let service = usageStatsService {
                OnScreenKeyboardManager.shared.setUsageStatsService(service)
                CommandWheelManager.shared.setUsageStatsService(service)
            }
        }
        Task { @MainActor [weak self] in
            OnScreenKeyboardManager.shared.setHapticHandler { [weak self] in
                self?.controllerService.playHaptic(
                    intensity: Config.keyboardActionHapticIntensity,
                    sharpness: Config.keyboardActionHapticSharpness,
                    duration: Config.keyboardActionHapticDuration,
                    transient: true
                )
            }
        }

		mappingExecutor.systemCommandExecutor.toggleLayerHandler = { [weak self] profileId, layerId in
			self?.toggleMappedLayer(in: profileId) { _ in layerId } ?? false
		}
		engine.toggleLayerHandler = { [weak self] profileId, target in
			self?.toggleMappedLayer(in: profileId) { layers in
				if let id = UUID(uuidString: target) { return id }
				let matches = layers.values.filter { $0.name == target }
				return matches.count == 1 ? matches.first?.id : nil
			} ?? false
		}

        // Set up webhook feedback handler for haptics and visual feedback
        mappingExecutor.systemCommandExecutor.webhookFeedbackHandler = { [weak self] success, message in
            guard let self = self else { return }

            if success {
                self.controllerService.playHaptic(
                    intensity: Config.webhookSuccessHapticIntensity,
                    sharpness: Config.webhookSuccessHapticSharpness,
                    duration: Config.webhookSuccessHapticDuration,
                    transient: true
                )
            } else {
                self.controllerService.playHaptic(
                    intensity: Config.webhookFailureHapticIntensity,
                    sharpness: Config.webhookFailureHapticSharpness,
                    duration: Config.webhookFailureHapticDuration,
                    transient: false
                )
                DispatchQueue.main.asyncAfter(deadline: .now() + Config.webhookFailureHapticGap + Config.webhookFailureHapticDuration) { [weak self] in
                    self?.controllerService.playHaptic(
                        intensity: Config.webhookFailureHapticIntensity,
                        sharpness: Config.webhookFailureHapticSharpness,
                        duration: Config.webhookFailureHapticDuration,
                        transient: false
                    )
                }
            }

            Task { @MainActor in
                ActionFeedbackIndicator.shared.show(
                    action: message,
                    type: success ? .webhookSuccess : .webhookFailure
                )
            }
        }

        setupBindings()

        // Wire scripting gyro hooks (gyroToggle/gyroSetActive/gyroIsActive globals).
        // Captures the state object, not self, to avoid a retain cycle with the
        // engine-owned ScriptEngine.
        let engineState = self.state
        let engineInputSimulator = self.inputSimulator
        engine.gyroControl = ScriptEngine.GyroControl(
            toggle: { [weak engineState] in
                guard let s = engineState else { return false }
                return s.lock.withLock { s.toggleGyroLatchLocked() }
            },
            setActive: { [weak engineState] on in
                guard let s = engineState else { return }
                s.lock.withLock { s.setGyroLatchLocked(on) }
            },
            isActive: { [weak engineState] in
                guard let s = engineState else { return false }
                return s.lock.withLock {
                    guard let settings = s.joystickSettings else { return false }
                    let isFocusActive = s.isFocusActiveLocked(settings: settings, inputSimulator: engineInputSimulator)
                    // gyroActiveLocked is the same source of truth the poll tick
                    // uses (incl. the isEnabled/isLocked gates).
                    return s.gyroActiveLocked(isFocusActive: isFocusActive)
                }
            }
        )

        // Initial state sync — the WHOLE block is locked: setupBindings has
        // already subscribed (and, with a controller attached at construction,
        // the isConnected sink has synchronously started the poll timer), so
        // none of these state writes may interleave with locked readers.
        let initialProfile = profileManager.activeProfile
        let oskSettings = profileManager.onScreenKeyboardSettings
        let initialBundleId = appMonitor.frontmostBundleId
        let initialAppLayerId = AppLayerActivationPolicy.resolve(
            bundleId: initialBundleId,
            controllerKeysBundleId: Bundle.main.bundleIdentifier,
            profile: initialProfile
        )
        self.state.lock.withLock {
            self.state.activeProfile = initialProfile
            self.state.joystickSettings = initialProfile?.joystickSettings
            self.state.rederiveGyroLatchLocked()
            self.state.swipeTypingEnabled = oskSettings.swipeTypingEnabled
            self.state.swipeTypingSensitivity = oskSettings.swipeTypingSensitivity
            self.state.frontmostBundleId = initialBundleId
            self.state.appActivatedLayerId = initialAppLayerId
            self.state.sequenceDetector.configure(sequences: initialProfile?.sequenceMappings ?? [])
            self.state.applyProfileIndex(MappingProfileIndex(profile: initialProfile))
        }
		let registration = controllerService.observeTimedPhysicalButtons { [weak self] buttons, time in
			guard let self else { return }
			let chordWindow = self.controllerService.threadSafeChordWindow
			self.inputQueue.async { [weak self] in
				self?.advanceReleasedSequences(buttons, at: time, chordWindow: chordWindow)
			}
		}
		sequencePhysicalObserver = registration.id
		state.lock.withLock { state.sequenceDetector.resetPhysical(initiallyHeld: registration.held) }
        syncLatencySettings(for: profileManager.activeProfile)
        syncGestureSettings(from: profileManager.activeProfile?.joystickSettings)
        syncPointerLockMouseMode(from: profileManager.activeProfile?.joystickSettings)
        syncTouchpadSettings(from: profileManager.activeProfile)
        syncMotionActivation(for: profileManager.activeProfile)
    }

    /// Tears down all subscriptions and timers. Must be called before dropping
    /// the last reference to avoid leaking Combine subscriptions.
    func tearDown() {
		if let sequencePhysicalObserver { controllerService.removePhysicalButtonObserver(sequencePhysicalObserver) }
		sequencePhysicalObserver = nil
		previewReleaseTask?.cancel()
		controllerService.onInputEvent = nil
        cancellables.removeAll()
        joystickTimer?.cancel()
        joystickTimer = nil
    }

	/// Releases every held output and drains asynchronous transports before exit.
	func shutdown() {
		disable()
		mappingExecutor.midiService.flushPendingOutput()
		tearDown()
	}

    private func syncLatencySettings(for profile: Profile?) {
		let chordButtons = MappingProfileIndex(profile: profile).chordParticipantButtons
        controllerService.chordParticipantButtons = chordButtons
        controllerService.lowLatencyInputEnabled = profile?.inputLatencyMode == .realtime
    }

    /// Pushes effective gesture detection settings from the profile into ControllerStorage
    /// so the motion callback thread can read them without accessing JoystickSettings.
    /// Also resets gesture detector tracking state to prevent stale gestures from a
    /// previous profile carrying over (e.g., a mid-tracking gesture completing after switch).
    /// Pushes touchpad-related ControllerStorage flags that affect callback policy.
    /// ControllerService doesn't otherwise know about JoystickSettings or Profile,
    /// so MappingEngine is responsible for keeping these in sync whenever the
    /// active profile changes.
    private func syncTouchpadSettings(from profile: Profile?) {
        let settings = profile?.joystickSettings ?? .default
        controllerService.requireActiveTouchForRegionClick = settings.requireActiveTouchForRegionClick
		controllerService.appleTVRemoteCircularScrollEnabled = settings.appleTVRemoteCircularScrollEnabled
        controllerService.touchpadInputMode = profile?.touchpadInputMode ?? .wholePad
    }

    private func syncTouchpadSettings(from settings: JoystickSettings?) {
        // Backwards-compat shim for callers that didn't switch to the
        // profile-based overload yet. Falls back to whole-pad mode since we
        // don't know the active profile here.
        let settings = settings ?? .default
        controllerService.requireActiveTouchForRegionClick = settings.requireActiveTouchForRegionClick
		controllerService.appleTVRemoteCircularScrollEnabled = settings.appleTVRemoteCircularScrollEnabled
    }

    private func syncPointerLockMouseMode(from settings: JoystickSettings?) {
        inputSimulator.setPointerLockMouseMode((settings ?? .default).pointerLockMouseMode)
    }

    private func syncGestureSettings(from settings: JoystickSettings?) {
        let settings = settings ?? .default
        controllerService.storage.lock.lock()
        controllerService.storage.motionGestureDetector.reset()
        controllerService.storage.motionGestureDetector.pitchActivationThreshold = settings.effectiveGestureActivationThreshold
        controllerService.storage.motionGestureDetector.pitchMinPeakVelocity = settings.effectiveGestureMinPeakVelocity
        controllerService.storage.motionGestureDetector.rollActivationThreshold = settings.effectiveGestureRollActivationThreshold
        controllerService.storage.motionGestureDetector.rollMinPeakVelocity = settings.effectiveGestureRollMinPeakVelocity
        controllerService.storage.motionGestureDetector.cooldown = settings.effectiveGestureCooldown
        controllerService.storage.motionGestureDetector.oppositeDirectionCooldown = settings.effectiveGestureOppositeDirectionCooldown
        controllerService.storage.lock.unlock()
    }

    private func syncMotionActivation(for profile: Profile?) {
        let shouldEnableMotion = ControllerMotionActivationPolicy.shouldEnableMotion(
            profile: profile,
            hasMotion: controllerService.threadSafeHasMotion
        )
        controllerService.setMotionSensorsActive(shouldEnableMotion)
    }

    /// Plays haptic feedback for a discrete controller action if the mapping has a haptic style configured.
    nonisolated func playActionHaptic(style: HapticStyle?) {
        guard let style else { return }
        controllerService.playHaptic(
            intensity: style.intensity,
            sharpness: style.sharpness,
            duration: style.duration,
            transient: true
        )
    }

    private func setupBindings() {
        // Sync Profile
        profileManager.$activeProfile
            .sink { [weak self] profile in
                guard let self = self else { return }
				// Auto-follow changes presentation metadata on physical input.
				// It must not release held actions or erase sequence/chord progress.
				let previewOnlyChange = self.state.lock.withLock {
					guard var previous = self.state.activeProfile, let profile,
						(previous.controllerPreviewLayout != profile.controllerPreviewLayout ||
						 previous.pinnedControllerPreviewLayout != profile.pinnedControllerPreviewLayout ||
						 previous.customControllerLayoutID != profile.customControllerLayoutID ||
						 previous.mappingOverlayMode != profile.mappingOverlayMode ||
						 previous.mappingOverlayPosition != profile.mappingOverlayPosition) else { return false }
					previous.controllerPreviewLayout = profile.controllerPreviewLayout
					previous.pinnedControllerPreviewLayout = profile.pinnedControllerPreviewLayout
					previous.customControllerLayoutID = profile.customControllerLayoutID
					previous.mappingOverlayMode = profile.mappingOverlayMode
					previous.mappingOverlayPosition = profile.mappingOverlayPosition
					guard previous == profile else { return false }
					self.state.activeProfile = profile
					return true
				}
				if previewOnlyChange { return }
				let sequenceHeld = self.controllerService.storage.lock.withLock { self.controllerService.storage.activeButtons }
				let (cleanup, isProfileSwitch) = self.state.lock.withLock {
					let cleanup = RoutingBoundaryCleanup(state: self.state)
					let isProfileSwitch = self.state.activeProfile?.id != profile?.id
					let oldGyroMode = self.state.joystickSettings?.gyroActivationMode
					if isProfileSwitch {
						self.triggerMIDIOutput.reset()
					}
					self.state.resetTransientInputState(
						preservingUIOverlays: true,
						consumingPendingButtonReleases: true,
						preservingGyroState: true
					)
                    self.state.activeProfile = profile
                    self.state.joystickSettings = profile?.joystickSettings
                    // Gyro latch/holds are user-facing modal state. This sink fires on
                    // EVERY profile publish — including settings edits republishing the
                    // same profile (each slider tick) — so preserve gyro state across
                    // those and re-derive only on an actual profile switch or an
                    // activation-mode change.
                    let newGyroMode = (profile?.joystickSettings ?? .default).gyroActivationMode
                    if isProfileSwitch {
                        self.state.clearGyroModalStateLocked()
                    } else if oldGyroMode != newGyroMode {
                        self.state.rederiveGyroLatchLocked()
                    }
					// @Published emits before the new value is stored, so the manager's own
					// onScreenKeyboardSettings still describes the profile being left.
					let osk = profile.map { self.profileManager.resolvedOnScreenKeyboardSettings(for: $0) }
						?? OnScreenKeyboardSettings()
					self.state.swipeTypingEnabled = osk.swipeTypingEnabled
					self.state.swipeTypingSensitivity = osk.swipeTypingSensitivity
					self.state.appActivatedLayerId = AppLayerActivationPolicy.resolve(
						bundleId: self.state.frontmostBundleId,
						controllerKeysBundleId: Bundle.main.bundleIdentifier,
						profile: profile
					)
                    self.state.sequenceDetector.configure(sequences: profile?.sequenceMappings ?? [])
					self.state.sequenceDetector.resetPhysical(initiallyHeld: sequenceHeld)
                    self.state.applyProfileIndex(MappingProfileIndex(profile: profile))
					return (cleanup, isProfileSwitch)
                }
				self.performRoutingBoundaryCleanup(cleanup, resetMIDI: false)
                self.syncGestureSettings(from: profile?.joystickSettings)
                self.syncPointerLockMouseMode(from: profile?.joystickSettings)
                self.syncTouchpadSettings(from: profile)
                self.syncMotionActivation(for: profile)
                self.syncLatencySettings(for: profile)
                // Script `state` is per-profile session memory; settings edits
                // republish the same profile and must not wipe it.
                if isProfileSwitch {
                    self.scriptEngine.clearState()
                }
				self.refreshLayerPresentation()
            }
            .store(in: &cancellables)

		// Share the scoped output mute so switching out with a held control
		// waits for neutral without changing the user's mapping toggle or profile.
		appMonitor.$nativeControllerFocused
			.removeDuplicates()
			.sink { [weak self] focused in
				guard let self else { return }
				if focused {
					self.nativeControllerMute = self.beginInputPreview()
					// A held trigger may already have prepared the stick-driven wheel.
					CommandWheelManager.shared.hide()
					if OnScreenKeyboardManager.shared.isVisible {
						OnScreenKeyboardManager.shared.hide()
					}
				} else if let token = self.nativeControllerMute {
					self.nativeControllerMute = nil
					self.endInputPreview(token)
				}
			}
			.store(in: &cancellables)

        // Sync App Bundle ID
        appMonitor.$frontmostBundleId
            .sink { [weak self] bundleId in
                guard let self = self else { return }
				self.transitionAppActivatedLayer(for: bundleId)
            }
            .store(in: &cancellables)

        // Controller input events — ControllerService owns event emission;
        // MappingEngine owns queue routing and mapping behavior.
		controllerService.setTimedInputHandler { [weak self] event, timing in
			self?.enqueueControllerInputEvent(event, timing: timing)
		}

        // Joystick polling. Deliberately NOT deduplicated: isConnected
        // republishes `true` on every active-controller switch, and that
        // duplicate publish is load-bearing twice over — it re-runs
        // syncMotionActivation after prepareForActiveControllerSwitch disabled
        // the outgoing pad's motion (the ONLY re-enable path), and it gives the
        // Steam-takeover path its engine reset for buttons still held on the
        // replaced pad. The gyro-modal/held-state reset this triggers on a
        // controller switch is intended: new device, stale press state must
        // clear. (A removeDuplicates here was tried and reverted — it left
        // gyro dead after pad switches and modifiers stuck after Steam takeover.)
        controllerService.$isConnected
            .sink { [weak self] connected in
                if connected {
                    self?.startJoystickPollingIfNeeded()
                    self?.syncMotionActivation(for: self?.profileManager.activeProfile)
                } else {
                    self?.stopJoystickPollingInternal()
                }
            }
            .store(in: &cancellables)

        // Apply LED settings only when DualSense first connects
        controllerService.$isConnected
            .removeDuplicates()
            .filter { $0 == true }
            .sink { [weak self] _ in
                guard let self = self else { return }
				if self.controllerService.threadSafeIsPlayStation {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
						self?.refreshLayerPresentation()
                    }
                }
            }
            .store(in: &cancellables)

        // Region clicks no longer use a callback. ControllerService dispatches
        // them directly as `handleButton(.touchpadRegion*Click, pressed:)`,
        // which goes through the standard press/release machinery (long hold,
        // double tap, repeat, layer overrides all work for free).

        // Enable/Disable toggle sync
		$isEnabled.combineLatest($inputPreviewCount)
			.map { enabled, previews in enabled && previews == 0 }
			.removeDuplicates()
            .sink { [weak self] enabled in
                guard let self = self else { return }
				let pendingButtons = self.controllerService.storage.lock.withLock {
					self.controllerService.storage.activeButtons
						.union(self.controllerService.storage.capturedButtonsInWindow)
				}
				self.scriptEngine.outputGate.setEnabled(enabled)
				if !enabled { self.mappingExecutor.macroExecutor.cancelAll() }
				let cleanup: RoutingBoundaryCleanup? = self.state.lock.withLock {
					self.state.inputMuteGate.setEnabled(enabled, pendingButtons: pendingButtons)
                    self.state.isEnabled = enabled
                    if enabled {
                        let profile = self.state.activeProfile
                        self.state.sequenceDetector.configure(sequences: profile?.sequenceMappings ?? [])
						self.state.sequenceDetector.resetPhysical(initiallyHeld: pendingButtons)
                        self.state.applyProfileIndex(MappingProfileIndex(profile: profile))
                        self.syncLatencySettings(for: profile)
                        return nil
                    }
					let cleanup = RoutingBoundaryCleanup(
						state: self.state,
						releaseAllModifiers: true
					)
					self.state.reset(consumingPendingButtonReleases: true)
					return cleanup
                }
                if let cleanup {
					self.performRoutingBoundaryCleanup(cleanup)
					self.syncActiveManualLayerId()
                }
            }
            .store(in: &cancellables)
    }

    private func transitionAppActivatedLayer(for bundleId: String?) {
		let cleanup = state.lock.withLock { () -> RoutingBoundaryCleanup? in
			state.frontmostBundleId = bundleId
			let nextLayerId = AppLayerActivationPolicy.resolve(
				bundleId: bundleId,
				controllerKeysBundleId: Bundle.main.bundleIdentifier,
				profile: state.activeProfile
			)
			guard nextLayerId != state.appActivatedLayerId else { return nil }

			let nextEffectiveLayerIds = state.effectiveActiveLayerIds(
				appActivatedLayerId: nextLayerId
			)
			let preservedHeldButtons = unchangedHeldButtons(
				in: state,
				nextEffectiveLayerIds: nextEffectiveLayerIds
			)
			let cleanup = RoutingBoundaryCleanup(
				state: state,
				preservingHeldActionsFor: preservedHeldButtons
			)
			state.resetTransientInputState(
				preservingManualLayers: true,
				preservingUIOverlays: true,
				consumingPendingButtonReleases: true,
				preservingGyroState: true,
				preservingHeldActionsFor: preservedHeldButtons
			)
			state.appActivatedLayerId = nextLayerId
			return cleanup
		}

		guard let cleanup else { return }
		performRoutingBoundaryCleanup(cleanup, resetMIDI: false)
		refreshLayerPresentation()
    }

	nonisolated private func unchangedHeldButtons(
		in state: EngineState,
		nextEffectiveLayerIds: [UUID]
	) -> Set<ControllerButton> {
		guard let profile = state.activeProfile else { return [] }

		let pressedMappings = state.heldButtons.merging(state.armedReleaseActions) { held, _ in held }
		return Set(pressedMappings.compactMap { button, mapping in
			let nextMapping = ButtonMappingResolutionPolicy.resolve(
				button: button,
				profile: profile,
				activeLayerIds: nextEffectiveLayerIds,
				layerActivatorMap: state.layerActivatorMap
			)
			return nextMapping == mapping ? button : nil
		})
	}

	nonisolated func performRoutingBoundaryCleanup(_ cleanup: RoutingBoundaryCleanup, resetMIDI: Bool = true) {
        syncWiimotePointerEngagement()
		if resetMIDI { triggerMIDIOutput.reset() }
		for mapping in cleanup.heldMappings {
			stopHeldAction(mapping)
		}
		for key in cleanup.leftKeys {
			inputSimulator.keyUp(key)
		}
		for key in cleanup.rightKeys {
			inputSimulator.keyUp(key)
		}
		for button in cleanup.directionButtons {
			controllerService.handleButton(button, pressed: false)
		}
		if cleanup.releaseAllModifiers {
			inputSimulator.releaseAllModifiers()
		}
    }

	func syncActiveManualLayerId() {
		let (manualLayerId, runtimeLayerId) = state.lock.withLock {
			(
				state.activeLayerIds.last ?? state.latchedLayerId,
				state.effectiveActiveLayerIds.last
			)
		}
		if activeManualLayerId != manualLayerId {
			activeManualLayerId = manualLayerId
		}
		if activeRuntimeLayerId != runtimeLayerId {
			activeRuntimeLayerId = runtimeLayerId
		}
	}

	private func refreshLayerPresentation() {
		syncActiveManualLayerId()
		let (isLocked, activeLayerIds, profile) = state.lock.withLock {
			(state.isLocked, state.effectiveActiveLayerIds, state.activeProfile)
		}
		guard !controllerService.partyModeEnabled else { return }
		guard !isLocked else { return }
		if let activeLayerId = activeLayerIds.last,
		   let activeLayer = profile?.layers.first(where: { $0.id == activeLayerId }),
		   let layerLED = activeLayer.dualSenseLEDSettings {
			controllerService.applyLEDSettings(layerLED)
		} else if let profileLED = profile?.dualSenseLEDSettings {
			controllerService.applyLEDSettings(profileLED)
		}
		controllerService.updateBatteryLightBar()
	}

	/// Reasserts the runtime-effective LED state after a settings preview ends.
	/// Editors may inspect Base or an inactive layer without changing which
	/// layer currently owns physical controller feedback.
	func restoreEffectiveLEDSettings() {
		refreshLayerPresentation()
	}

    // MARK: - Button Handling (Background Queue)

    nonisolated private func isButtonUsedInChords(_ button: ControllerButton, profile: Profile) -> Bool {
        return state.lock.withLock { state.chordParticipantButtons.contains(button) }
    }

	nonisolated func resolvedInputButton(for button: ControllerButton) -> ControllerButton {
		let remoteContext = controllerService.threadSafeControllerPresentationState.isAppleTVRemote
		return state.lock.withLock {
			guard let profile = state.activeProfile else { return button }
			return ButtonMappingResolutionPolicy.resolvedButton(
				button: button,
				profile: profile,
				activeLayerIds: state.effectiveActiveLayerIds,
				layerActivatorMap: state.layerActivatorMap,
				remoteContext: remoteContext
			)
		}
	}

	nonisolated private func beginPhysicalButtonResolution(for button: ControllerButton) -> ControllerButton {
		let resolvedButton = resolvedInputButton(for: button)
		state.lock.withLock {
			state.physicalButtonResolutions[button] = resolvedButton
			state.cancelledPhysicalButtonReleases.remove(button)
		}
		inputLogService?.notePhysicalSource(button, resolvedAs: resolvedButton)
		return resolvedButton
	}

	nonisolated private func peekResolvedReleaseButton(for button: ControllerButton) -> ControllerButton {
		state.lock.withLock {
			state.physicalButtonResolutions[button]
		} ?? resolvedInputButton(for: button)
	}

	nonisolated private func endPhysicalButtonResolution(for button: ControllerButton) -> ControllerButton {
		state.lock.withLock {
			state.physicalButtonResolutions.removeValue(forKey: button)
		} ?? resolvedInputButton(for: button)
	}

	nonisolated private func beginPhysicalButtonResolutions(for buttons: Set<ControllerButton>) -> Set<ControllerButton> {
		Set(buttons.map { beginPhysicalButtonResolution(for: $0) })
	}

    // MARK: - Special Action Intercepts

    /// Checks if a keyCode maps to a special action (controller lock, laser pointer, etc.)
    /// and executes it. Returns true if the action was intercepted (caller should return early).
    nonisolated private func handleSpecialActionIntercept(
        keyCode: CGKeyCode?,
        buttons: [ControllerButton],
        logType: InputEventType
    ) -> Bool {
        guard let keyCode = keyCode else { return false }

        if keyCode == KeyCodeMapping.controllerLock {
            _ = performLockToggle()
            inputLogService?.log(buttons: buttons, type: logType, action: "Controller Lock")
            return true
        }

        if state.lock.withLock({ state.isLocked }) { return true }

        if keyCode == KeyCodeMapping.showLaserPointer {
            if UniversalControlMouseRelay.shared.sendUIEvent("laserPress", button: buttons.first ?? .a) {
                return true
            }
            DispatchQueue.main.async { LaserPointerOverlay.shared.toggle() }
            inputLogService?.log(buttons: buttons, type: logType, action: "Laser Pointer")
            return true
        }
        if keyCode == KeyCodeMapping.showOnScreenKeyboard {
            if UniversalControlMouseRelay.shared.sendUIEvent("oskPress", button: buttons.first ?? .a) {
                return true
            }
            DispatchQueue.main.async { OnScreenKeyboardManager.shared.toggle() }
            inputLogService?.log(buttons: buttons, type: logType, action: "On-Screen Keyboard")
            return true
        }
        if keyCode == KeyCodeMapping.showDirectoryNavigator {
            if UniversalControlMouseRelay.shared.sendUIEvent("navPress", button: buttons.first ?? .a) {
                return true
            }
            DispatchQueue.main.async { DirectoryNavigatorManager.shared.toggle() }
            inputLogService?.log(buttons: buttons, type: logType, action: "Directory Navigator")
            return true
        }
        if keyCode == KeyCodeMapping.gyroToggle {
            handleGyroActionPressed(buttons.first ?? .a, action: .toggle)
            return true
        }
        if keyCode == KeyCodeMapping.gyroHold || keyCode == KeyCodeMapping.gyroPause {
            // Hold/pause need a press/release pair; chords and sequences are
            // press-only contexts, so treat as a no-op rather than a stuck state.
            NSLog("[MappingEngine] Gyro Hold/Pause ignored in press-only context (%@)", "\(logType)")
            return true
        }
        return false
    }

    // MARK: - Sequence Detection (Zero-Latency)

	nonisolated private func advanceReleasedSequences(_ buttons: Set<ControllerButton>, at time: TimeInterval, chordWindow: TimeInterval) {
		let routesToPeer = UniversalControlMouseRelay.shared.shouldRouteControllerInputToRemote
		let remoteContext = controllerService.threadSafeControllerPresentationState.isAppleTVRemote
		let (completed, profile): ([SequenceMapping], Profile?) = state.lock.withLock {
			guard state.isEnabled, time >= state.sequenceDetector.resetTime else { return ([], nil) }
			// Resolved peer events lack physical overlap timestamps. Never execute
			// a local sequence for buttons whose actions belong to the peer.
			guard !routesToPeer, state.remoteRoutedButtons.isEmpty else {
				state.sequenceDetector.resetPhysical(initiallyHeld: buttons)
				return ([], nil)
			}
			state.sequenceDetector.released.chordWindow = chordWindow
			return (state.receiveSequenceButtons(buttons, at: time, remoteContext: remoteContext), state.activeProfile)
		}
		for sequence in completed {
			let buttons = sequence.inputSteps.flatMap(\.buttons)
			if handleSpecialActionIntercept(keyCode: sequence.keyCode, buttons: buttons, logType: .sequence) { continue }
			if sequence.keyCode == nil, state.lock.withLock({ state.isLocked }) { continue }
			mappingExecutor.executeAction(sequence, for: buttons, profile: profile, logType: .sequence)
			playActionHaptic(style: sequence.hapticStyle)
		}
	}

    nonisolated private func advanceSequenceTracking(_ button: ControllerButton) {
        let now = CFAbsoluteTimeGetCurrent()
        let chordWindow = controllerService.threadSafeChordWindow

        let (completedSequence, profile): (SequenceMapping?, Profile?) = state.lock.withLock {
            state.sequenceDetector.chordWindowTolerance = chordWindow
            let result = state.sequenceDetector.process(button, at: now)
            // Read profile atomically with the detector result to ensure
            // the completed sequence executes against the current profile.
            return (result, state.activeProfile)
        }

        if let sequence = completedSequence {
            if handleSpecialActionIntercept(keyCode: sequence.keyCode, buttons: sequence.steps, logType: .sequence) {
                return
            }
            if sequence.keyCode == nil, state.lock.withLock({ state.isLocked }) { return }
            mappingExecutor.executeAction(sequence, for: sequence.steps, profile: profile, logType: .sequence)
            playActionHaptic(style: sequence.hapticStyle)
        }
    }

    private enum ButtonPressStartState {
        case blocked
		case controllerLock
        case layerActivated(profile: Profile, layerId: UUID)
		case layerToggled(
			profile: Profile,
			layerId: UUID,
			isActive: Bool,
			cleanup: RoutingBoundaryCleanup
		)
        case ready(profile: Profile, lastTap: CFAbsoluteTime?)
    }

    private enum LayerActivatorPressResult {
		case regular
		case controllerLock
		case held(layerId: UUID)
		case toggled(layerId: UUID, isActive: Bool, cleanup: RoutingBoundaryCleanup)
    }

    /// Applies a layer activator while `state.lock` is held.
    ///
    /// Held layers temporarily sit above a latched layer. A different manual
    /// layer may still claim another activator as an explicit mapping; otherwise
    /// toggle-style activators switch directly between latched layers.
    nonisolated private func applyLayerActivatorPress(
		_ button: ControllerButton,
		profile: Profile
    ) -> LayerActivatorPressResult {
		guard let layerId = state.layerActivatorMap[button],
			  let layer = state.layersById[layerId] else {
			return .regular
		}

		if profile.buttonMappings[button]?.keyCode == KeyCodeMapping.controllerLock {
			state.pressConsumedByAction.insert(button)
			return .controllerLock
		}

		guard state.canActivateManualLayer(layerId, with: button) else { return .regular }

		switch layer.activationStyle {
		case .hold:
			state.activeLayerIds.removeAll { $0 == layerId }
			state.activeLayerIds.append(layerId)
			state.buttonsActingAsLayerActivators.insert(button)
			return .held(layerId: layerId)

		case .toggle:
			let cleanup = toggleLayerLocked(layerId)
			return .toggled(layerId: layerId, isActive: state.latchedLayerId == layerId, cleanup: cleanup)
		}
	}

	/// Caller holds state.lock. Physical activators and mapped actions use
	/// the same release cancellation, held-button preservation and layer stack.
	nonisolated private func toggleLayerLocked(_ layerId: UUID) -> RoutingBoundaryCleanup {
		let nextLatchedLayerId = state.latchedLayerId == layerId ? nil : layerId
		let nextEffectiveLayerIds = state.effectiveActiveLayerIds(
			appActivatedLayerId: state.appActivatedLayerId,
			latchedLayerId: nextLatchedLayerId
		)
		let preservedHeldButtons = unchangedHeldButtons(
			in: state,
			nextEffectiveLayerIds: nextEffectiveLayerIds
		)
		let cleanup = RoutingBoundaryCleanup(
			state: state,
			preservingHeldActionsFor: preservedHeldButtons
		)
		state.resetTransientInputState(
			preservingManualLayers: true,
			preservingUIOverlays: true,
			consumingPendingButtonReleases: true,
			preservingGyroState: true,
			preservingHeldActionsFor: preservedHeldButtons
		)
		state.latchedLayerId = nextLatchedLayerId
		return cleanup
	}

	nonisolated private func toggleMappedLayer(
		in profileId: UUID,
		resolve: ([UUID: Layer]) -> UUID?
	) -> Bool {
		let cleanup: RoutingBoundaryCleanup? = state.lock.withLock {
			guard state.isEnabled, !state.isLocked,
			      state.activeProfile?.id == profileId,
			      let layerId = resolve(state.layersById), state.layersById[layerId] != nil else { return nil }
			return toggleLayerLocked(layerId)
		}
		guard let cleanup else { return false }
		performRoutingBoundaryCleanup(cleanup, resetMIDI: false)
		DispatchQueue.main.async { [weak self] in self?.refreshLayerPresentation() }
		return true
	}

    nonisolated private func beginButtonPress(_ button: ControllerButton) -> ButtonPressStartState {
        state.lock.withLock {
            guard state.isEnabled, let profile = state.activeProfile else {
				state.pressConsumedByAction.insert(button)
                #if DEBUG
                if state.isEnabled && state.activeProfile == nil {
                    print("⚠️ MappingEngine: Button \(button) pressed but no active profile — input ignored")
                }
                #endif
                return .blocked
            }

            let lastTap = state.lastTapTime[button]
			switch applyLayerActivatorPress(button, profile: profile) {
			case .regular:
				return .ready(profile: profile, lastTap: lastTap)
			case .controllerLock:
				return .controllerLock
			case .held(let layerId):
                return .layerActivated(profile: profile, layerId: layerId)
			case .toggled(let layerId, let isActive, let cleanup):
				return .layerToggled(
					profile: profile,
					layerId: layerId,
					isActive: isActive,
					cleanup: cleanup
				)
            }
        }
    }

    nonisolated private func resolveButtonPressOutcome(
        _ button: ControllerButton,
        profile: Profile,
        lastTap: CFAbsoluteTime?
    ) -> ButtonPressOrchestrationPolicy.Outcome {
        let remoteOverlayState = UniversalControlMouseRelay.shared.remoteOverlayState()
        let localKeyboardVisible = OnScreenKeyboardManager.shared.threadSafeIsVisible
        let localDirectoryNavigatorVisible = DirectoryNavigatorManager.shared.threadSafeIsVisible
        let keyboardVisible = localKeyboardVisible || remoteOverlayState.keyboardVisible
        let directoryNavigatorVisible = localDirectoryNavigatorVisible || remoteOverlayState.directoryNavigatorVisible
        let mapping = effectiveMapping(for: button, in: profile)
		let isDPadPresetDirection = profile.dpadPreset.primaryKeyCode(for: button) == mapping?.keyCode
		let isOtherLayerActivatorPress = state.lock.withLock { () -> Bool in
			guard let activatorLayerId = state.layerActivatorMap[button],
				  let activeLayerId = state.activeLayerIds.last ?? state.latchedLayerId else {
				return false
			}
			return activeLayerId != activatorLayerId
		}
        let navigationModeActive = keyboardVisible
            ? (localKeyboardVisible
                ? OnScreenKeyboardManager.shared.threadSafeNavigationModeActive
                : remoteOverlayState.keyboardNavigationModeActive)
            : false
        let isChordPart = mapping != nil ? isButtonUsedInChords(button, profile: profile) : false

        return ButtonPressOrchestrationPolicy.resolve(
            button: button,
            mapping: mapping,
            keyboardVisible: keyboardVisible,
            navigationModeActive: navigationModeActive,
            directoryNavigatorVisible: directoryNavigatorVisible,
            remoteSwipePredictionsVisible: remoteOverlayState.swipePredictionsVisible,
            isChordPart: isChordPart,
			isDPadPresetDirection: isDPadPresetDirection,
			isOtherLayerActivatorPress: isOtherLayerActivatorPress,
            lastTap: lastTap,
            inputLatencyMode: profile.inputLatencyMode
        )
    }

    /// - Precondition: Must be called on inputQueue
	nonisolated private func handleButtonPressed(_ button: ControllerButton, pressedAt: CFAbsoluteTime? = nil) {
        dispatchPrecondition(condition: .onQueue(inputQueue))
        LatencyDiagnostics.mark("engine.press \(button.rawValue)")
		if UniversalControlMouseRelay.shared.shouldRouteControllerInputToRemote {
			state.lock.withLock {
				if state.cancelledPhysicalButtonReleases.remove(button) != nil {
					state.physicalButtonResolutions.removeValue(forKey: button)
				}
			}
            if UniversalControlMouseRelay.shared.sendControllerButtonPressed(button) {
				state.lock.withLock { _ = state.remoteRoutedButtons.insert(button) }
			}
            return
        }
		// A peer press whose release never arrived must not claim this local press's release.
		state.lock.withLock { _ = state.remoteRoutedButtons.remove(button) }
		let button = beginPhysicalButtonResolution(for: button)

        // If a region mapping (or other special action) consumed this press,
        // skip normal handling. Don't remove yet — the release handler removes.
        let isConsumed = state.lock.withLock { state.pressConsumedByAction.contains(button) }
        if isConsumed { return }

        switch beginButtonPress(button) {
        case .blocked:
            return

		case .controllerLock:
			_ = performLockToggle()
			inputLogService?.log(buttons: [button], type: .singlePress, action: "Controller Lock")
			return

        case .layerActivated(let profile, let layerId):
			if let layer = profile.layers.first(where: { $0.id == layerId }) {
				#if DEBUG
				print("🔷 Layer activated: \(layer.name)")
				#endif
				inputLogService?.log(buttons: [button], type: .singlePress, action: "Layer: \(layer.name)")
			}
			DispatchQueue.main.async { [weak self] in
				self?.refreshLayerPresentation()
			}
			return

		case .layerToggled(let profile, let layerId, let isActive, let cleanup):
			performRoutingBoundaryCleanup(cleanup, resetMIDI: false)
			if let layer = profile.layers.first(where: { $0.id == layerId }) {
				#if DEBUG
				print("🔷 Layer toggled \(isActive ? "on" : "off"): \(layer.name)")
				#endif
				inputLogService?.log(
					buttons: [button],
					type: .singlePress,
					action: isActive ? "Layer: \(layer.name)" : "Layer Off: \(layer.name)"
				)
			}
			DispatchQueue.main.async { [weak self] in
				self?.refreshLayerPresentation()
			}
			return

        case .ready(let profile, let lastTap):
            if let heldDirectionChord = consumeHeldJoystickDirectionChord(for: button) {
                let chordButtons = heldDirectionChord.buttons.sorted { $0.rawValue < $1.rawValue }
                let chord = heldDirectionChord.mapping
                if handleSpecialActionIntercept(keyCode: chord.keyCode, buttons: chordButtons, logType: .chord) {
                    return
                }
                if chord.keyCode == nil, state.lock.withLock({ state.isLocked }) { return }

                mappingExecutor.executeAction(chord, for: chordButtons, profile: profile, logType: .chord)
                playActionHaptic(style: chord.hapticStyle)
                return
            }

            if !profile.sequenceMappings.isEmpty {
                advanceSequenceTracking(button)
				// This press just locked or unlocked the controller, so its
				// release is ignored. Starting a hold now would leave it stuck.
				if state.lock.withLock({ state.pressConsumedByAction.contains(button) }) { return }
            }

            let outcome = resolveButtonPressOutcome(button, profile: profile, lastTap: lastTap)
			if case .mapping = outcome {} else {
				if state.lock.withLock({ state.pendingDoubleTapPressTime[button] != nil }) {
					clearTapState(for: button)
				}
			}

            if state.lock.withLock({ state.isLocked }) {
                if case .interceptControllerLock = outcome {
                    _ = performLockToggle()
                    return
                }
                // Allow unlock via double-tap or long-hold when those alternates resolve
                // to controller lock. Track the timestamp and on second tap within
                // threshold, toggle. Long-hold fires from the longHoldTimer scheduled below.
                if case .mapping(let context) = outcome {
                    let mapping = context.mapping
                    if let dt = mapping.doubleTapMapping, dt.keyCode == KeyCodeMapping.controllerLock {
                        let now = CFAbsoluteTimeGetCurrent()
                        let prevTap = state.lock.withLock { state.lastTapTime[button] }
                        if let prev = prevTap, now - prev <= dt.threshold {
                            state.lock.withLock {
                                state.lastTapTime.removeValue(forKey: button)
                                state.pressConsumedByAction.insert(button)
                            }
                            _ = performLockToggle()
                        } else {
                            state.lock.withLock {
                                state.lastTapTime[button] = now
                                state.pressConsumedByAction.insert(button)
                            }
                        }
                        return
                    }
                    if let lh = mapping.longHoldMapping, lh.keyCode == KeyCodeMapping.controllerLock {
                        state.lock.withLock { state.pressConsumedByAction.insert(button) }
                        setupLongHoldTimer(for: button, mapping: lh)
                        return
                    }
                    // A release action that toggles the lock must be able to
                    // unlock too: arm it without firing the primary.
                    if mapping.effectiveReleaseMapping?.keyCode == KeyCodeMapping.controllerLock {
                        state.lock.withLock { state.armedReleaseActions[button] = mapping }
                        return
                    }
                }
                return
            }

			if outcome.isConsumedByOverlay {
				state.lock.withLock { _ = state.pressConsumedByAction.insert(button) }
			}

            switch outcome {
            case .interceptDpadNavigation:
                if UniversalControlMouseRelay.shared.sendOnScreenKeyboardNavigation(button) {
                    startDpadNavigationRepeat(button)
                    return
                }
                Task { @MainActor in
                    OnScreenKeyboardManager.shared.handleDPadNavigation(button)
                }
                startDpadNavigationRepeat(button)
                return

            case .interceptKeyboardActivation:
                if UniversalControlMouseRelay.shared.sendOnScreenKeyboardActivate() {
                    return
                }
                DispatchQueue.main.async {
                    OnScreenKeyboardManager.shared.activateHighlightedKey()
                }
                return

            case .interceptOnScreenKeyboard(let holdMode):
                handleOnScreenKeyboardPressed(button, holdMode: holdMode)
                return

            case .interceptLaserPointer(let holdMode):
                handleLaserPointerPressed(button, holdMode: holdMode)
                return

            case .interceptControllerLock:
                _ = performLockToggle()
                return

            case .interceptDirectoryNavigator(let holdMode):
                handleDirectoryNavigatorPressed(button, holdMode: holdMode)
                return

            case .interceptCommandWheel(let holdMode):
                handleCommandWheelPressed(button, holdMode: holdMode)
                return

            case .interceptWiimotePointer(let toggle):
                handleWiimotePointerPressed(button, toggle: toggle)
                return

            case .interceptGyroAction(let action):
                // consumingPress marks the press consumed atomically with the
                // gyro state change, so the release is suppressed from
                // press-time state — the keycode guard in handleButtonReleased
                // can't cover a mapping that changes between press and release
                // (e.g. a held layer's gyro binding released after the layer).
                handleGyroActionPressed(button, action: action, consumingPress: true)
                return

            case .interceptDirectoryNavigation:
                if UniversalControlMouseRelay.shared.sendDirectoryNavigation(button) {
                    startDpadNavigationRepeat(button)
                    return
                }
                Task { @MainActor in
                    DirectoryNavigatorManager.shared.handleDPadNavigation(button)
                }
                startDpadNavigationRepeat(button)
                return

            case .interceptDirectoryConfirm:
                if UniversalControlMouseRelay.shared.sendDirectoryConfirm() {
                    return
                }
                DispatchQueue.main.async {
                    DirectoryNavigatorManager.shared.dismissAndCd()
                }
                return

            case .interceptDirectoryDismiss:
                if UniversalControlMouseRelay.shared.sendDirectoryDismiss() {
                    return
                }
                DispatchQueue.main.async {
                    DirectoryNavigatorManager.shared.hide()
                }
                return

            case .interceptSwipePredictionNavigation:
                if UniversalControlMouseRelay.shared.sendSwipePredictionNavigation(button) {
                    controllerService.playHaptic(
                        intensity: Config.keyboardActionHapticIntensity,
                        sharpness: Config.keyboardActionHapticSharpness,
                        duration: Config.keyboardActionHapticDuration,
                        transient: true
                    )
                    return
                }
                controllerService.playHaptic(
                    intensity: Config.keyboardActionHapticIntensity,
                    sharpness: Config.keyboardActionHapticSharpness,
                    duration: Config.keyboardActionHapticDuration,
                    transient: true
                )
                DispatchQueue.main.async {
                    if button == .dpadRight {
                        SwipeTypingEngine.shared.selectNextPrediction()
                    } else {
                        SwipeTypingEngine.shared.selectPreviousPrediction()
                    }
                }
                return

            case .interceptSwipePredictionConfirm:
                if UniversalControlMouseRelay.shared.sendSwipePredictionConfirm() {
                    controllerService.playHaptic(
                        intensity: Config.keyboardActionHapticIntensity,
                        sharpness: Config.keyboardActionHapticSharpness,
                        duration: Config.keyboardActionHapticDuration,
                        transient: true
                    )
                    return
                }
                controllerService.playHaptic(
                    intensity: Config.keyboardActionHapticIntensity,
                    sharpness: Config.keyboardActionHapticSharpness,
                    duration: Config.keyboardActionHapticDuration,
                    transient: true
                )
                DispatchQueue.main.async {
                    OnScreenKeyboardManager.shared.chooseSwipePrediction()
                }
                return

            case .interceptSwipePredictionCancel:
                if UniversalControlMouseRelay.shared.sendSwipePredictionCancel() {
                    state.lock.withLock {
                        state.swipeTypingActive = false
                        state.wasTouchpadTouching = false
                    }
                    return
                }
                if SwipeTypingEngine.shared.threadSafeState == .showingPredictions {
                    // The word is already typed: take it back and stay in swipe mode.
                    DispatchQueue.main.async {
                        OnScreenKeyboardManager.shared.undoSwipedWord()
                    }
                    return
                }
                state.lock.withLock {
                    state.swipeTypingActive = false
                    state.wasTouchpadTouching = false
                }
                SwipeTypingEngine.shared.deactivateMode()
                return

            case .unmapped:
                inputLogService?.log(buttons: [button], type: .singlePress, action: "(unmapped)")
                return

            case .mapping(let context):
				if context.mapping.isSmoothScrollAction {
					if button.isJoystickDirection {
						state.lock.withLock {
							state.pressConsumedByAction.insert(button)
						}
						return
					}
					handleSmoothScrollMapping(button, mapping: context.mapping)
					return
				}

				if context.mapping.effectiveReleaseMapping != nil {
					handlePressWithReleaseAction(
						button,
						mapping: context.mapping,
						treatAsHold: context.shouldTreatAsHold,
						lastTap: context.lastTap,
						profile: profile
					)
					return
				}

                if context.shouldTreatAsHold {
                    handleHoldMapping(button, mapping: context.mapping, lastTap: context.lastTap, profile: profile)
                    return
                }

				if consumePendingDoubleTapOnPress(button, mapping: context.mapping, profile: profile, pressedAt: pressedAt) {
					return
				}

                if let longHold = context.mapping.longHoldMapping, !longHold.isEmpty {
                    setupLongHoldTimer(for: button, mapping: longHold)
                }

                if let repeatConfig = context.mapping.repeatMapping, repeatConfig.enabled {
                    startRepeatTimer(for: button, mapping: context.mapping, interval: repeatConfig.interval)
                }
            }
        }
    }

    private struct HeldJoystickDirectionChord {
        let mapping: ChordMapping
        let buttons: Set<ControllerButton>
    }

    /// Treat held virtual stick directions as chord modifiers. Stick direction
    /// buttons are generated while the stick stays deflected, so they often
    /// predate the physical button press by longer than the normal chord window.
    /// - Precondition: Must be called on inputQueue
    nonisolated private func consumeHeldJoystickDirectionChord(for button: ControllerButton) -> HeldJoystickDirectionChord? {
        dispatchPrecondition(condition: .onQueue(inputQueue))

        guard !button.isJoystickDirection else { return nil }

        return state.lock.withLock {
            let heldDirections = state.leftStickHeldDirectionButtons.union(state.rightStickHeldDirectionButtons)
            guard !heldDirections.isEmpty else { return nil }

            let chordButtons = heldDirections.union([button])
            guard let chord = state.chordLookup[chordButtons] else { return nil }

            for chordButton in chordButtons {
                state.pendingReleaseActions[chordButton]?.cancel()
                state.pendingReleaseActions.removeValue(forKey: chordButton)

                state.pendingSingleTap[chordButton]?.cancel()
                state.pendingSingleTap.removeValue(forKey: chordButton)
                state.lastTapTime.removeValue(forKey: chordButton)
				state.pendingDoubleTapPressTime.removeValue(forKey: chordButton)
            }

            state.activeChordButtons = chordButtons
            return HeldJoystickDirectionChord(mapping: chord, buttons: chordButtons)
        }
    }

    /// Handles mapping that should be treated as continuously held
    nonisolated private func handleHoldMapping(_ button: ControllerButton, mapping: KeyMapping, lastTap: CFAbsoluteTime?, profile: Profile?) {
        LatencyDiagnostics.mark("engine.holdStart \(button.rawValue) \(mapping.feedbackString)")
        if let doubleTapMapping = mapping.doubleTapMapping, !doubleTapMapping.isEmpty {
            let now = CFAbsoluteTimeGetCurrent()
            if let lastTap = lastTap, now - lastTap <= doubleTapMapping.threshold {
                state.lock.withLock {
                    state.lastTapTime.removeValue(forKey: button)
                }
                if handleSpecialActionIntercept(keyCode: doubleTapMapping.keyCode, buttons: [button], logType: .doubleTap) {
                    playActionHaptic(style: doubleTapMapping.hapticStyle)
                    return
                }
                mappingExecutor.executeAction(doubleTapMapping, for: button, profile: profile, logType: .doubleTap)
                playActionHaptic(style: doubleTapMapping.hapticStyle)
                return
            }
            state.lock.withLock {
                state.lastTapTime[button] = now
            }
        }

        state.lock.withLock {
            state.heldButtons[button] = mapping
        }

		if let midiControlChange = mapping.midiControlChange {
			mappingExecutor.midiService.sendPress(midiControlChange)
		} else {
			inputSimulator.startHoldMapping(mapping)
		}

        if mapping.holdRepeatEnabled,
           let keyCode = mapping.keyCode,
           !KeyCodeMapping.isMouseButton(keyCode) {
            startHoldRepeatTimer(for: button, mapping: mapping)
        }

        playActionHaptic(style: mapping.hapticStyle)
        inputLogService?.log(buttons: [button], type: .singlePress, action: mapping.feedbackString, isHeld: true)
    }

    /// Fires the primary action at press time and arms the release action, so
    /// the pair brackets the physical hold (e.g. a toggle shortcut sent on both
    /// edges acts as hold-to-switch). Hold-path mappings keep their held
    /// semantics; everything else taps immediately instead of on release.
    nonisolated private func handlePressWithReleaseAction(
        _ button: ControllerButton,
        mapping: KeyMapping,
        treatAsHold: Bool,
        lastTap: CFAbsoluteTime?,
        profile: Profile
    ) {
        state.lock.withLock {
            state.armedReleaseActions[button] = mapping
        }

        if treatAsHold {
            handleHoldMapping(button, mapping: mapping, lastTap: lastTap, profile: profile)
            return
        }

        guard !mapping.isEmpty else { return }
        LatencyDiagnostics.mark("engine.pressWithRelease \(button.rawValue) \(mapping.feedbackString)")
        mappingExecutor.executeAction(mapping, for: button, profile: profile)
        playActionHaptic(style: mapping.hapticStyle)
    }

    /// Completes a press armed by `handlePressWithReleaseAction`: ends any held
    /// primary action, then runs the release action exactly once.
    nonisolated private func handleArmedRelease(_ button: ControllerButton, pressedMapping: KeyMapping) {
        if case .heldMapping(let heldMapping)? = cleanupReleaseTimers(for: button) {
            stopHeldAction(heldMapping)
            inputLogService?.dismissHeldFeedback(action: heldMapping.feedbackString)
        }

        guard let releaseMapping = pressedMapping.effectiveReleaseMapping,
              let profile = state.lock.withLock({ () -> Profile? in
                  guard state.isEnabled else { return nil }
                  return state.activeProfile
              }) else { return }

        executeReleaseAction(releaseMapping, for: button, profile: profile)
    }

    /// Runs a release action, routing special keycodes (lock, overlays, gyro)
    /// through the same intercept as the other alternate actions.
    /// `handleSpecialActionIntercept` toggles the lock and swallows everything
    /// else while locked.
    nonisolated func executeReleaseAction(_ releaseMapping: ReleaseMapping, for button: ControllerButton, profile: Profile) {
        if handleSpecialActionIntercept(keyCode: releaseMapping.keyCode, buttons: [button], logType: .release) {
            playActionHaptic(style: releaseMapping.hapticStyle)
            return
        }
        if state.lock.withLock({ state.isLocked }) { return }
        mappingExecutor.executeAction(releaseMapping, for: button, profile: profile, logType: .release)
        playActionHaptic(style: releaseMapping.hapticStyle)
    }

    /// Toggles the controller lock state
    nonisolated func performLockToggle() -> Bool {
		let cleanup: (heldMappings: [KeyMapping], leftKeys: Set<CGKeyCode>, rightKeys: Set<CGKeyCode>, directionButtons: Set<ControllerButton>)?
        let nowLocked: Bool

        state.lock.lock()
        let wasLocked = state.isLocked
        state.isLocked = !wasLocked
        nowLocked = !wasLocked
		// A press must not act on the other side of a lock change: its release
		// would run as a fresh tap. Held layer activators still need theirs.
		state.pressConsumedByAction.formUnion(
			Set(state.physicalButtonResolutions.values).subtracting(state.buttonsActingAsLayerActivators)
		)

        if nowLocked {
			triggerMIDIOutput.reset()
            let leftKeys = state.leftStickHeldKeys
            let rightKeys = state.rightStickHeldKeys
            let directionButtons = state.leftStickHeldDirectionButtons.union(state.rightStickHeldDirectionButtons)
			let heldMappings = Array(state.heldButtons.values)

            state.heldButtons.removeAll()
            state.activeChordButtons.removeAll()

            state.pendingSingleTap.values.forEach { $0.cancel() }
            state.pendingSingleTap.removeAll()
			state.pendingDoubleTapPressTime.removeAll()
			state.unresolvedPhysicalTapPresses.removeAll()
			for (button, press) in state.physicalTapPressOwners {
				state.cancelledPhysicalTapPressCutoffs[button] = max(state.cancelledPhysicalTapPressCutoffs[button] ?? press.time, press.time)
			}
			state.physicalTapPressOwners.removeAll()
            state.pendingReleaseActions.values.forEach { $0.cancel() }
            state.pendingReleaseActions.removeAll()
			// Their primaries already fired; consume the physical release so an
			// unlock before it comes up cannot replay the primary as a tap.
			state.pressConsumedByAction.formUnion(state.armedReleaseActions.keys)
			state.armedReleaseActions.removeAll()
            state.longHoldTimers.values.forEach { $0.cancel() }
            state.longHoldTimers.removeAll()
            state.longHoldTriggered.removeAll()
            state.repeatTimers.values.forEach { $0.cancel() }
            state.repeatTimers.removeAll()
            state.holdRepeatTimers.values.forEach { $0.cancel() }
            state.holdRepeatTimers.removeAll()
			state.smoothScrollTimers.values.forEach { $0.cancel() }
			state.smoothScrollTimers.removeAll()
			state.smoothScrollMappings.removeAll()
            state.dpadNavigationTimer?.cancel()
            state.dpadNavigationTimer = nil
            state.dpadNavigationButton = nil

            state.sequenceDetector.reset()

            state.smoothedLeftStick = .zero
            state.smoothedRightStick = .zero
            state.leftStickHeldKeys.removeAll()
            state.rightStickHeldKeys.removeAll()
            state.leftStickHeldDirectionButtons.removeAll()
            state.rightStickHeldDirectionButtons.removeAll()

            state.smoothedTouchpadDelta = .zero
            state.lastTouchpadSampleTime = 0
            state.touchpadMomentumVelocity = .zero
            state.touchpadMomentumWasActive = false

            state.onScreenKeyboardButton = nil
            state.onScreenKeyboardHoldMode = false
            state.laserPointerButton = nil
            state.laserPointerHoldMode = false
            state.directoryNavigatorButton = nil
            state.directoryNavigatorHoldMode = false
            state.commandWheelActive = false
            state.commandWheelButton = nil
            state.commandWheelHoldMode = false
            state.wiimotePointerButtons.removeAll()
            state.wiimotePointerToggledOn = false

			cleanup = (heldMappings, leftKeys, rightKeys, directionButtons)
        } else {
            cleanup = nil
        }
		state.lock.unlock()

        syncWiimotePointerEngagement()
		_ = OuraRingCommandCenter.shared.centerRing()

        if nowLocked {
            inputSimulator.releaseAllModifiers()
            if let cleanup {
				for mapping in cleanup.heldMappings {
					stopHeldAction(mapping)
				}
                for key in cleanup.leftKeys {
                    inputSimulator.keyUp(key)
                }
                for key in cleanup.rightKeys {
                    inputSimulator.keyUp(key)
                }
                for button in cleanup.directionButtons {
                    controllerService.handleButton(button, pressed: false)
                }
            }

            DispatchQueue.main.async {
                LaserPointerOverlay.shared.hide()
                OnScreenKeyboardManager.shared.hide()
                DirectoryNavigatorManager.shared.hide()
                CommandWheelManager.shared.hide()
            }
        }

        if nowLocked {
            controllerService.playHaptic(
                intensity: Config.lockHapticIntensity1,
                sharpness: Config.lockHapticSharpness1,
                duration: Config.lockHapticDuration1
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + Config.lockHapticDuration1 + Config.lockHapticGap) { [weak self] in
                self?.controllerService.playHaptic(
                    intensity: Config.lockHapticIntensity2,
                    sharpness: Config.lockHapticSharpness2,
                    duration: Config.lockHapticDuration2
                )
            }
        } else {
            controllerService.playHaptic(
                intensity: Config.unlockHapticIntensity,
                sharpness: Config.unlockHapticSharpness,
                duration: Config.unlockHapticDuration
            )
        }

        DispatchQueue.main.async { [weak self] in
            self?.isLocked = nowLocked
            ActionFeedbackIndicator.shared.show(
                action: nowLocked ? "Controller Locked" : "Controller Unlocked",
                type: .singlePress
            )
        }

        // Lightbar feedback: solid red while locked, restore layer/profile color on unlock.
        DispatchQueue.main.async { [weak self] in
            guard let self = self,
                  !self.controllerService.partyModeEnabled else { return }
            if nowLocked {
                var lockedSettings = DualSenseLEDSettings()
                lockedSettings.lightBarEnabled = true
                lockedSettings.lightBarColor = CodableColor(red: 1.0, green: 0.0, blue: 0.0)
                lockedSettings.batteryLightBar = false
                self.controllerService.applyLEDSettings(lockedSettings)
            } else {
                let (activeLayerIds, profile) = self.state.lock.withLock {
					(self.state.effectiveActiveLayerIds, self.state.activeProfile)
                }
                if let activeLayerId = activeLayerIds.last,
                   let activeLayer = profile?.layers.first(where: { $0.id == activeLayerId }),
                   let layerLED = activeLayer.dualSenseLEDSettings {
                    self.controllerService.applyLEDSettings(layerLED)
                } else if let profileLED = profile?.dualSenseLEDSettings {
                    self.controllerService.applyLEDSettings(profileLED)
                }
                self.controllerService.updateBatteryLightBar()
            }
        }

        return nowLocked
    }

    nonisolated func handleLongHoldTriggered(_ button: ControllerButton, mapping: LongHoldMapping) {
        let profile = state.lock.withLock {
            state.longHoldTriggered.insert(button)
            return state.activeProfile
        }

        // Route special action keycodes (controller lock, laser pointer, etc.) through
        // the intercept path. Otherwise the bogus keycode would be sent as a real keypress.
        if handleSpecialActionIntercept(keyCode: mapping.keyCode, buttons: [button], logType: .longPress) {
            playActionHaptic(style: mapping.hapticStyle)
            return
        }

        mappingExecutor.executeAction(mapping, for: button, profile: profile, logType: .longPress)
        playActionHaptic(style: mapping.hapticStyle)
    }

    /// - Precondition: Must be called on inputQueue
	nonisolated private func handleButtonReleased(_ button: ControllerButton, holdDuration: TimeInterval,
		releasedAt: CFAbsoluteTime? = nil) {
        dispatchPrecondition(condition: .onQueue(inputQueue))
        LatencyDiagnostics.mark("engine.release \(button.rawValue)")
		// A press the peer handled releases on the peer, wherever the cursor is
		// now. If the session has ended the peer clears its own held buttons.
		if state.lock.withLock({ state.remoteRoutedButtons.remove(button) != nil }) {
			_ = UniversalControlMouseRelay.shared.sendControllerButtonReleased(button, holdDuration: holdDuration)
			return
		}
		let resolvedButtonForState = peekResolvedReleaseButton(for: button)
		if UniversalControlMouseRelay.shared.shouldRouteControllerInputToRemote {
			let hasLocalButtonState = state.lock.withLock {
				state.heldButtons[resolvedButtonForState] != nil
					|| state.pendingSingleTap[resolvedButtonForState] != nil
					|| state.pendingReleaseActions[resolvedButtonForState] != nil
					|| state.armedReleaseActions[resolvedButtonForState] != nil
					|| state.longHoldTimers[resolvedButtonForState] != nil
					|| state.repeatTimers[resolvedButtonForState] != nil
					|| state.holdRepeatTimers[resolvedButtonForState] != nil
					|| state.smoothScrollMappings[resolvedButtonForState] != nil
					|| state.smoothScrollTimers[resolvedButtonForState] != nil
					|| state.buttonsActingAsLayerActivators.contains(resolvedButtonForState)
					|| state.pressConsumedByAction.contains(resolvedButtonForState)
					|| state.gyroHoldButtons.contains(resolvedButtonForState)
					|| state.gyroPauseButtons.contains(resolvedButtonForState)
					|| state.wiimotePointerButtons.contains(resolvedButtonForState)
					|| state.cancelledPhysicalButtonReleases.contains(button)
			}
            if !hasLocalButtonState {
				_ = endPhysicalButtonResolution(for: button)
                _ = UniversalControlMouseRelay.shared.sendControllerButtonReleased(button, holdDuration: holdDuration)
                return
            }
        }
		let physicalButton = button
		let button = endPhysicalButtonResolution(for: physicalButton)

		// Gyro hold/pause cleanup runs before ANY early return below: the physical
		// release happened, so the set membership must clear even when the release
		// is cancelled by a routing boundary or otherwise consumed. Idempotent.
		handleGyroActionReleased(button)
		handleWiimotePointerReleased(button)

		let wasCancelledByRoutingBoundary = state.lock.withLock {
			guard state.cancelledPhysicalButtonReleases.remove(physicalButton) != nil else { return false }
			// A lock change after the boundary may have marked it as well.
			state.pressConsumedByAction.remove(button)
			return true
		}
		if wasCancelledByRoutingBoundary { return }

        stopRepeatTimer(for: button)

        // If the press was consumed by a special action (e.g., double-tap unlock),
        // skip all release handling so the regular single-tap doesn't fire.
        // Don't clear lastTapTime here — double-tap detection needs that timestamp
        // to survive across presses.
        let consumed = state.lock.withLock { () -> Bool in
            if state.pressConsumedByAction.remove(button) != nil {
                if let timer = state.longHoldTimers.removeValue(forKey: button) { timer.cancel() }
				// Left behind, these would swallow the button's next tap.
				state.activeChordButtons.remove(button)
				state.longHoldTriggered.remove(button)
                return true
            }
            return false
        }
        if consumed {
			stopDpadNavigationRepeat(button)
			return
		}

		if let pressedMapping = state.lock.withLock({ state.armedReleaseActions.removeValue(forKey: button) }) {
			handleArmedRelease(button, pressedMapping: pressedMapping)
			return
		}

        // Layer Activator Release — only deactivate if this button actually activated a layer
        // (it might have been remapped as a regular button within another active layer)
        let layerDeactivation = state.lock.withLock { () -> (didDeactivate: Bool, layerName: String?) in
            guard let layerId = state.layerActivatorMap[button],
                  state.buttonsActingAsLayerActivators.contains(button) else {
                return (false, nil)
            }
            state.activeLayerIds.removeAll { $0 == layerId }
            state.buttonsActingAsLayerActivators.remove(button)
            #if DEBUG
            let layerName = state.activeProfile?
                .layers
                .first(where: { $0.id == layerId })?
                .name
            return (true, layerName)
            #else
            return (true, nil)
            #endif
        }
        if layerDeactivation.didDeactivate {
            #if DEBUG
            if let layerName = layerDeactivation.layerName {
                print("🔷 Layer deactivated: \(layerName)")
            }
            #endif

            // Revert LED settings: apply next active layer's LED, or fall back to profile default.
            // After applying, also kick the battery monitor so battery-light-bar mode resumes
            // if the profile uses it (otherwise its periodic updates would override our color).
			DispatchQueue.main.async { [weak self] in
				self?.refreshLayerPresentation()
			}
            return
        }

        handleOnScreenKeyboardReleased(button)
        handleLaserPointerReleased(button)
        handleDirectoryNavigatorReleased(button)
        handleCommandWheelReleased(button)

		if state.lock.withLock({ state.smoothScrollMappings[button] != nil }),
		   let releaseResult = cleanupReleaseTimers(for: button) {
			if case .smoothScrollMapping(let scrollMapping) = releaseResult {
				inputLogService?.dismissHeldFeedback(action: scrollMapping.feedbackString)
			}
			return
		}

        let remoteOverlayState = UniversalControlMouseRelay.shared.remoteOverlayState()
        let keyboardVisible = OnScreenKeyboardManager.shared.threadSafeIsVisible
            || remoteOverlayState.keyboardVisible
        let directoryNavigatorVisible = DirectoryNavigatorManager.shared.threadSafeIsVisible
            || remoteOverlayState.directoryNavigatorVisible
        if keyboardVisible || directoryNavigatorVisible {
            switch button {
            case .dpadUp, .dpadDown, .dpadLeft, .dpadRight:
                stopDpadNavigationRepeat(button)
                // The press may have started a held mapping or long-hold timer
                // before the overlay appeared; release it so nothing stays down.
                if case .heldMapping(let heldMapping)? = cleanupReleaseTimers(for: button) {
                    stopHeldAction(heldMapping)
                    inputLogService?.dismissHeldFeedback(action: heldMapping.feedbackString)
                }
                state.lock.withLock { _ = state.longHoldTriggered.remove(button) }
                return
            default:
                break
            }
        }

        if let releaseResult = cleanupReleaseTimers(for: button) {
			switch releaseResult {
			case .heldMapping(let heldMapping):
				stopHeldAction(heldMapping)
                inputLogService?.dismissHeldFeedback(action: heldMapping.feedbackString)
			case .smoothScrollMapping(let scrollMapping):
				inputLogService?.dismissHeldFeedback(action: scrollMapping.feedbackString)
			case .chordButton:
				break
            }
            return
        }

        guard let (mapping, profile, isLongHoldTriggered) = getReleaseContext(for: button) else { return }

        // Special-action mappings never execute on release. For gyro the primary
        // suppression is the pressConsumedByAction mark set at press intercept
        // (it survives mapping changes under held layers); this keycode guard is
        // the mechanism for the OTHER special actions (laser defaults to
        // isHoldModifier=false and would re-execute as a single-tap) plus a
        // backstop when the release-time mapping resolves to a special keycode
        // the press never was. Do not remove the press-time consumed mark in
        // favor of this guard — it cannot see press-time mappings.
        if let keyCode = mapping.keyCode, KeyCodeMapping.isSpecialAction(keyCode) {
            return
        }

        switch ButtonInteractionFlowPolicy.releaseDecision(
            mapping: mapping,
            holdDuration: holdDuration,
            isLongHoldTriggered: isLongHoldTriggered
        ) {
        case .skip:
            return

        case .executeLongHold(let longHoldMapping):
            clearTapState(for: button)
            if handleSpecialActionIntercept(keyCode: longHoldMapping.keyCode, buttons: [button], logType: .longPress) {
                return
            }
            mappingExecutor.executeAction(longHoldMapping, for: button, profile: profile, logType: .longPress)
            playActionHaptic(style: longHoldMapping.hapticStyle)
            return

        case .evaluateDoubleTap(let doubleTapMapping, let skipSingleTapFallback):
            let (pendingSingle, lastTap) = getPendingTapInfo(for: button)
            _ = handleDoubleTapIfReady(
                button,
                mapping: mapping,
                pendingSingle: pendingSingle,
                lastTap: lastTap,
                doubleTapMapping: doubleTapMapping,
                skipSingleTap: skipSingleTapFallback,
				profile: profile,
				tapTime: Self.usesPhysicalDoubleTapTiming(mapping) ? releasedAt : nil
            )

        case .executeSingleTap:
            handleSingleTap(button, mapping: mapping, profile: profile)
        }
    }

    // MARK: - Release Handler Helpers

    enum ReleaseCleanupResult {
        case heldMapping(KeyMapping)
		case smoothScrollMapping(KeyMapping)
        case chordButton
    }

    nonisolated private func getReleaseContext(for button: ControllerButton) -> (KeyMapping, Profile, Bool)? {
        guard let (profile, isLongHoldTriggered) = state.lock.withLock({ () -> (Profile, Bool)? in
            guard state.isEnabled, !state.isLocked, let profile = state.activeProfile else {
                return nil
            }

            let isLongHoldTriggered = state.longHoldTriggered.contains(button)
            if isLongHoldTriggered {
                state.longHoldTriggered.remove(button)
            }

            return (profile, isLongHoldTriggered)
        }) else {
            return nil
        }

        guard let mapping = effectiveMapping(for: button, in: profile) else { return nil }

        return (mapping, profile, isLongHoldTriggered)
    }

    /// Returns the effective mapping for a button, considering active layers.
    nonisolated func effectiveMapping(for button: ControllerButton, in profile: Profile) -> KeyMapping? {
        let (layerActivatorMap, activeLayerIds) = state.lock.withLock {
			(state.layerActivatorMap, state.effectiveActiveLayerIds)
        }

        return ButtonMappingResolutionPolicy.resolve(
            button: button,
            profile: profile,
            activeLayerIds: activeLayerIds,
            layerActivatorMap: layerActivatorMap
        )
    }

	/// Whether `button` currently resolves to a configured action (active
	/// layers included). Lets the MX Master wheel scroll natively in a
	/// direction that nothing is mapped to.
	nonisolated func hasEffectiveBinding(for button: ControllerButton) -> Bool {
		effectiveMappingInActiveProfile(for: button)?.hasConfiguredBehavior == true
	}

	/// The mapping `button` resolves to right now (active layers included).
	/// Lets the Surface Dial scroll smoothly for plain Scroll Up/Down mappings.
	nonisolated func effectiveMappingInActiveProfile(for button: ControllerButton) -> KeyMapping? {
		guard let profile = state.lock.withLock({ state.activeProfile }) else { return nil }
		return effectiveMapping(for: button, in: profile)
	}

    /// Get pending tap state for double-tap detection
    nonisolated func getPendingTapInfo(for button: ControllerButton) -> (DispatchWorkItem?, CFAbsoluteTime?) {
        state.lock.lock()
        defer { state.lock.unlock() }

        return (state.pendingSingleTap[button], state.lastTapTime[button])
    }

    /// Clear pending tap state
    nonisolated func clearTapState(for button: ControllerButton) {
        state.lock.withLock {
            state.pendingSingleTap[button]?.cancel()
            state.pendingSingleTap.removeValue(forKey: button)
            state.lastTapTime.removeValue(forKey: button)
			state.pendingDoubleTapPressTime.removeValue(forKey: button)
        }
    }

    /// Handle double-tap detection - returns true if double-tap was executed
    nonisolated func handleDoubleTapIfReady(
        _ button: ControllerButton,
        mapping: KeyMapping,
        pendingSingle: DispatchWorkItem?,
        lastTap: CFAbsoluteTime?,
        doubleTapMapping: DoubleTapMapping,
        skipSingleTap: Bool = false,
		profile: Profile? = nil,
		tapTime: CFAbsoluteTime? = nil
    ) -> Bool {
		let now = tapTime ?? CFAbsoluteTimeGetCurrent()

        if let lastTap = lastTap,
           now - lastTap <= doubleTapMapping.threshold {

            if let pending = pendingSingle {
                pending.cancel()
            }
            clearTapState(for: button)
            if handleSpecialActionIntercept(keyCode: doubleTapMapping.keyCode, buttons: [button], logType: .doubleTap) {
                playActionHaptic(style: doubleTapMapping.hapticStyle)
                return true
            }
            mappingExecutor.executeAction(doubleTapMapping, for: button, profile: profile, logType: .doubleTap)
            playActionHaptic(style: doubleTapMapping.hapticStyle)
            return true
        }

        let workItem = state.lock.withLock { () -> DispatchWorkItem? in
            state.lastTapTime[button] = now

            if skipSingleTap {
                return nil
            }

            let workItem = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
				// A cancelled fallback must never clear a later tap's state or
				// emit its action if it was already queued when cancelled.
				let canFire = self.state.lock.withLock { () -> Bool in
					guard self.state.lastTapTime[button] == now,
						self.state.pendingDoubleTapPressTime[button] == nil else { return false }
					self.state.pendingSingleTap.removeValue(forKey: button)
					self.state.lastTapTime.removeValue(forKey: button)
					return true
				}
				guard canFire else { return }

                let profile = self.state.lock.withLock { self.state.activeProfile }
                self.mappingExecutor.executeAction(mapping, for: button, profile: profile)
                self.playActionHaptic(style: mapping.hapticStyle)
            }
            state.pendingSingleTap[button] = workItem
			if Self.usesPhysicalDoubleTapTiming(mapping),
				let pressedAt = state.unresolvedPhysicalTapPresses[button],
				pressedAt > now, pressedAt - now <= doubleTapMapping.threshold {
				state.pendingDoubleTapPressTime[button] = pressedAt
				workItem.cancel()
			}
            return workItem
        }

        if let workItem {
			let remaining = max(0, now + doubleTapMapping.threshold - CFAbsoluteTimeGetCurrent())
			inputQueue.asyncAfter(deadline: .now() + remaining, execute: workItem)
        }
        return false
    }

    /// Handle single tap - either immediate or delayed if button is part of chord mapping
    nonisolated private func handleSingleTap(_ button: ControllerButton, mapping: KeyMapping, profile: Profile) {
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.state.lock.withLock {
                self.state.pendingReleaseActions.removeValue(forKey: button)
            }

            LatencyDiagnostics.mark("engine.singleTap \(button.rawValue) \(mapping.feedbackString)")
            self.mappingExecutor.executeAction(mapping, for: button, profile: profile)
            self.playActionHaptic(style: mapping.hapticStyle)
        }

        state.lock.withLock {
            state.pendingReleaseActions[button] = workItem
        }

        let isChordPart = isButtonUsedInChords(button, profile: profile)
        let delay = isChordPart ? Config.chordReleaseProcessingDelay : 0.0

        if delay > 0 {
            inputQueue.asyncAfter(deadline: .now() + delay, execute: workItem)
        } else {
            workItem.perform()
        }
    }

    private struct ChordLayerChange {
		let button: ControllerButton
		let layerId: UUID
		let isActive: Bool
		let cleanup: RoutingBoundaryCleanup?
    }

    private struct ChordStartState {
		let profile: Profile
		let chordButtons: Set<ControllerButton>
		let layerChanges: [ChordLayerChange]
		let controllerLockButtons: [ControllerButton]
    }

    /// - Precondition: Must be called on inputQueue
    nonisolated private func handleChord(_ buttons: Set<ControllerButton>) {
        dispatchPrecondition(condition: .onQueue(inputQueue))
		if UniversalControlMouseRelay.shared.shouldRouteControllerInputToRemote {
            if UniversalControlMouseRelay.shared.sendControllerChord(buttons) {
				state.lock.withLock { state.remoteRoutedButtons.formUnion(buttons) }
			}
            return
        }
		state.lock.withLock { state.remoteRoutedButtons.subtract(buttons) }
		let buttons = beginPhysicalButtonResolutions(for: buttons)

		guard let startState = state.lock.withLock({ () -> ChordStartState? in
            guard state.isEnabled, let profile = state.activeProfile else {
                #if DEBUG
                if state.isEnabled && state.activeProfile == nil {
                    print("⚠️ MappingEngine: Chord \(buttons) detected but no active profile — input ignored")
                }
                #endif
                return nil
            }

            var layerActivators: Set<ControllerButton> = []
			var layerChanges: [ChordLayerChange] = []
			var controllerLockButtons: [ControllerButton] = []
			var consumedLayerActivator = false
			for button in buttons.sorted(by: { $0.rawValue < $1.rawValue }) {
				guard state.layerActivatorMap[button] != nil, !consumedLayerActivator else {
					continue
				}

				switch applyLayerActivatorPress(button, profile: profile) {
				case .regular:
					continue
				case .controllerLock:
                    layerActivators.insert(button)
					controllerLockButtons.append(button)
					consumedLayerActivator = true
				case .held(let layerId):
					layerActivators.insert(button)
					layerChanges.append(
						ChordLayerChange(
							button: button,
							layerId: layerId,
							isActive: true,
							cleanup: nil
						)
					)
					consumedLayerActivator = true
				case .toggled(let layerId, let isActive, let cleanup):
					layerActivators.insert(button)
					layerChanges.append(
						ChordLayerChange(
							button: button,
							layerId: layerId,
							isActive: isActive,
							cleanup: cleanup
						)
					)
					consumedLayerActivator = true
                }
            }

            let chordButtons = buttons.subtracting(layerActivators)

            for button in buttons {
                state.pendingReleaseActions[button]?.cancel()
                state.pendingReleaseActions.removeValue(forKey: button)

                state.pendingSingleTap[button]?.cancel()
                state.pendingSingleTap.removeValue(forKey: button)
                state.lastTapTime.removeValue(forKey: button)
				state.pendingDoubleTapPressTime.removeValue(forKey: button)

				if let timer = state.smoothScrollTimers.removeValue(forKey: button) {
					timer.cancel()
				}
				state.smoothScrollMappings.removeValue(forKey: button)
            }

			return ChordStartState(
				profile: profile,
				chordButtons: chordButtons,
				layerChanges: layerChanges,
				controllerLockButtons: controllerLockButtons
			)
        }) else {
            return
        }

		for button in startState.controllerLockButtons {
			_ = performLockToggle()
			inputLogService?.log(buttons: [button], type: .singlePress, action: "Controller Lock")
		}

		for change in startState.layerChanges {
			if let cleanup = change.cleanup {
				performRoutingBoundaryCleanup(cleanup, resetMIDI: false)
			}
			if let layer = startState.profile.layers.first(where: { $0.id == change.layerId }) {
				#if DEBUG
				print("🔷 Layer \(change.isActive ? "activated" : "deactivated") via chord: \(layer.name)")
				#endif
				inputLogService?.log(
					buttons: [change.button],
					type: .singlePress,
					action: change.isActive ? "Layer: \(layer.name)" : "Layer Off: \(layer.name)"
				)
			}
		}
		if !startState.layerChanges.isEmpty {
			DispatchQueue.main.async { [weak self] in
				self?.refreshLayerPresentation()
			}
		}

		let profile = startState.profile
		let chordButtons = startState.chordButtons
        if chordButtons.isEmpty {
            return
        }

        if chordButtons.count == 1 {
            for button in chordButtons {
                handleButtonPressed(button)
            }
            return
        }

        // Try the captured set as-is first; if no chord matches, fall back to
        // an alias-substituted lookup so chords authored with `.touchpadButton`
        // continue to match when quadrants mode dispatches `.touchpadRegion*Click`
        // (and similarly for `.touchpadTap` ↔ `.touchpadRegion*Touch`).
        let matchingChord = state.lock.withLock { () -> ChordMapping? in
            if let direct = state.chordLookup[chordButtons] {
                return direct
            }
            let aliased = Set(chordButtons.map { $0.chordSequenceAlias ?? $0 })
            if aliased != chordButtons, let viaAlias = state.chordLookup[aliased] {
                return viaAlias
            }
            return nil
        }

        if let chord = matchingChord {
            state.lock.withLock {
                state.activeChordButtons = chordButtons
            }

            if handleSpecialActionIntercept(keyCode: chord.keyCode, buttons: Array(chordButtons), logType: .chord) {
                return
            }
            if chord.keyCode == nil, state.lock.withLock({ state.isLocked }) { return }

            mappingExecutor.executeAction(chord, for: Array(chordButtons), profile: profile, logType: .chord)
            playActionHaptic(style: chord.hapticStyle)
        } else {
            if state.lock.withLock({ state.isLocked }) { return }

            let sortedButtons = chordButtons.sorted { $0.rawValue < $1.rawValue }
            for button in sortedButtons {
                handleButtonPressed(button)
            }
        }
    }

	nonisolated private func enqueueControllerInputEvent(_ event: ControllerInputEvent, timing: ControllerInputTiming? = nil) {
		// Coalesce high-rate touchpad movement so a bursty transport can't backlog
		// the serial pollingQueue and replay the swipe path. All other events keep
		// their 1:1 routing.
		if case .touchpadMoved(let delta) = event {
			enqueueCoalescedTouchpadMovement(delta)
			return
		}
		switch ControllerInputEventRouting.queue(for: event) {
		case .input:
			let generation = state.lock.withLock { state.inputMuteGate.generation }
			inputQueue.async { [weak self] in
				guard let self else { return }
				let decision = self.state.lock.withLock {
					let decision = self.state.inputMuteGate.decision(for: event, generation: generation)
					if decision == .cancelRelease, case .buttonReleased(let button, _) = event {
						self.state.cancelledPhysicalButtonReleases.insert(button)
					}
					return decision
				}
				guard decision != .ignore else { return }
				guard !self.discardCancelledTimedPress(event, timing: timing) else { return }
				if case .physicalPressBegan(let time) = timing, case .buttonPressed(let button) = event {
					self.reservePhysicalDoubleTapPress(button, at: time)
					return
				}
				self.handleControllerInputEvent(event, eventTime: timing?.resolvedTime)
				if case .buttonPressed(let button) = event, let time = timing?.resolvedTime {
					self.finishPhysicalTapPress(button, at: time)
				}
				if case .chordResolved(let times) = timing {
					for (button, time) in times { self.finishPhysicalTapPress(button, at: time) }
				}
			}
		case .polling:
			pollingQueue.async { [weak self] in
				self?.handleControllerInputEvent(event)
			}
		}
	}

	/// Coalesces high-rate touchpad movement into a single net delta per drain.
	///
	/// Bursty transports — BT→USB bridge dongles, and even a wired DualSense at
	/// its native high report rate — deliver touchpad samples faster than the
	/// serial `pollingQueue` can post Quartz mouse-moves. Enqueuing one block per
	/// sample backlogs the queue, so the queued moves drain late and the cursor
	/// re-traces the swipe path ("laggy + repeating paths"). Summing the deltas
	/// and draining once per scheduled flush preserves total displacement,
	/// eliminates the backlog, and lowers latency. Under normal (non-bursty)
	/// input each sample drains before the next arrives, so per-sample behavior
	/// is unchanged.
	nonisolated private func enqueueCoalescedTouchpadMovement(_ delta: CGPoint) {
		let shouldSchedule: Bool = state.lock.withLock { () -> Bool in
			state.coalescedTouchpadDelta.x += delta.x
			state.coalescedTouchpadDelta.y += delta.y
			if state.touchpadFlushScheduled { return false }
			state.touchpadFlushScheduled = true
			return true
		}
		guard shouldSchedule else { return }
		pollingQueue.async { [weak self] in
			guard let self else { return }
			let summed: CGPoint = self.state.lock.withLock { () -> CGPoint in
				let accumulated = self.state.coalescedTouchpadDelta
				self.state.coalescedTouchpadDelta = .zero
				self.state.touchpadFlushScheduled = false
				return accumulated
			}
			self.processTouchpadMovement(summed)
		}
	}

	nonisolated private func handleControllerInputEvent(_ event: ControllerInputEvent, eventTime: CFAbsoluteTime? = nil) {
		switch event {
		case .controllerDisconnected:
			resetControllerInputState()
		case .buttonPressed(let button):
			handleButtonPressed(button, pressedAt: eventTime)
		case .buttonReleased(let button, let holdDuration):
			handleButtonReleased(button, holdDuration: holdDuration, releasedAt: eventTime)
		case .chordDetected(let buttons):
			handleChord(buttons)
		case .touchpadMoved(let delta):
			processTouchpadMovement(delta)
		case .steamLeftTouchpadMoved(let delta):
			processSteamLeftTouchpadScroll(delta)
		case .appleTVRemoteCircularScroll(let angleDelta):
			processAppleTVRemoteCircularScroll(angleDelta)
		case .touchpadGesture(let gesture):
			processTouchpadGesture(gesture)
		case .touchpadTap:
			processTouchpadTap()
		case .controllerButtonTap(let button):
			processTapGesture(button)
		case .touchpadTwoFingerTap:
			processTouchpadTwoFingerTap()
		case .touchpadLongTap:
			processTouchpadLongTap()
		case .touchpadTwoFingerLongTap:
			processTouchpadTwoFingerLongTap()
		case .touchpadRegionTap(let region):
			processTouchpadRegionEvent(region, trigger: .touch)
		case .motionGesture(let gestureType):
			processMotionGesture(gestureType)
		}
	}

    // MARK: - Control

    func enable() {
        isEnabled = true
    }

	/// Preview owns a scoped mute, not the user's enabled/locked preference.
	func beginInputPreview() -> UUID {
		triggerMIDIOutput.reset()
		let id = UUID()
		inputPreviewTokens.insert(id)
		waitingForNeutralInput = false
		inputPreviewCount = inputPreviewTokens.count
		return id
	}

	func endInputPreview(_ id: UUID) {
		guard inputPreviewTokens.contains(id) else { return }
		pendingPreviewReleases.insert(id)
		waitingForNeutralInput = pendingPreviewReleases.count == inputPreviewTokens.count
		finishNeutralPreviews()
		guard !pendingPreviewReleases.isEmpty, previewReleaseTask == nil else { return }
		previewReleaseTask = Task { [weak self] in
			while !Task.isCancelled {
				try? await Task.sleep(for: .milliseconds(30))
				guard !Task.isCancelled, let self else { return }
				self.finishNeutralPreviews()
				if self.pendingPreviewReleases.isEmpty { self.previewReleaseTask = nil; return }
			}
		}
	}

	private func finishNeutralPreviews() {
		let snapshot = controllerService.snapshot()
		let buttons = controllerService.storage.lock.withLock { controllerService.storage.activeButtons }
		let settings = profileManager.activeProfile?.joystickSettings ?? .default
		func isNeutral(_ stick: CGPoint, side: JoystickSide, tuning: StickTuning) -> Bool {
			let radius = max(0.2, max(tuning.mouseDeadzone, max(tuning.scrollDeadzone, tuning.customDeadzone)) * tuning.outerRange)
			guard hypot(stick.x, stick.y) < radius else { return false }
			guard tuning.mode == .custom, tuning.customDirectionLayout == .fourWay,
				  tuning.cardinalDeadzones?.isEmpty == false else { return true }
			// A sensitive direction must not make harmless drift on the opposite
			// side keep the entire controller paused after a preview or game.
			let normalized = StickCalibrationMeasurement.normalized(stick, outerRange: tuning.outerRange)
			let usesAxes = state.lock.withLock { customDirectionMappingsUseAxisMovement(side: side) }
			if usesAxes {
				return JoystickDirectionResolver.activeAxisButtons(stick: normalized, side: side, tuning: tuning).isEmpty
			}
			return JoystickDirectionResolver.activeButtons(stick: normalized, side: side, tuning: tuning).isEmpty
		}
		guard buttons.isEmpty, snapshot.leftTrigger < 0.1, snapshot.rightTrigger < 0.1,
			  isNeutral(snapshot.leftStick, side: .left, tuning: settings.leftStick),
			  isNeutral(snapshot.rightStick, side: .right, tuning: settings.rightStick) else { return }
		inputPreviewTokens.subtract(pendingPreviewReleases)
		pendingPreviewReleases.removeAll()
		waitingForNeutralInput = false
		inputPreviewCount = inputPreviewTokens.count
	}

    func disable() {
        releaseAllDirectionKeys()
        isEnabled = false
    }

    func toggle() {
        isEnabled.toggle()
    }

    // MARK: - Remote Controller Relay

    nonisolated func handleRemoteControllerButtonPressed(_ button: ControllerButton) {
		enqueueControllerInputEvent(.buttonPressed(button))
    }

    nonisolated func handleRemoteControllerButtonReleased(_ button: ControllerButton, holdDuration: TimeInterval) {
		enqueueControllerInputEvent(.buttonReleased(button, holdDuration: holdDuration))
    }

    nonisolated func handleRemoteControllerChord(_ buttons: Set<ControllerButton>) {
		enqueueControllerInputEvent(.chordDetected(buttons))
    }

    nonisolated func resetRemoteControllerInputState() {
		resetControllerInputState()
	}

	nonisolated private func resetControllerInputState() {
		let (cleanup, hadRemotePresses) = state.lock.withLock {
			state.inputMuteGate.resetForDisconnect()
			let cleanup = RoutingBoundaryCleanup(
				state: state,
				releaseAllModifiers: true
			)
			state.resetTransientInputState(consumingPendingButtonReleases: true)
			state.sequenceDetector.resetPhysical(initiallyHeld: [])
			let hadRemotePresses = !state.remoteRoutedButtons.isEmpty
			state.remoteRoutedButtons.removeAll()
			return (cleanup, hadRemotePresses)
        }

		// Their releases won't arrive, so let the peer drop them.
		if hadRemotePresses { _ = UniversalControlMouseRelay.shared.sendControllerInputReset() }
		performRoutingBoundaryCleanup(cleanup)
		DispatchQueue.main.async { [weak self] in
			self?.syncActiveManualLayerId()
		}
    }

    nonisolated func stopHeldAction(_ mapping: KeyMapping) {
		if let midiControlChange = mapping.midiControlChange {
			mappingExecutor.midiService.sendRelease(midiControlChange)
		} else {
			inputSimulator.stopHoldMapping(mapping)
		}
    }
}
