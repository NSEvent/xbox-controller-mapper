import Foundation

/// Global configuration constants for ControllerKeys
struct Config {

	// MARK: - Event Tagging
	static let controllerKeysSyntheticMediaEventUserData: Int64 = 0x434B4D45444941

	// MARK: - Cursor State
	/// UserDefaults flag set while on-screen-keyboard navigation mode has hidden the
	/// cursor. Read by InputSimulator so pointer-lock auto-detection doesn't mistake
	/// the app's own cursor hide for a game's pointer lock.
	static let onScreenKeyboardCursorHiddenDefaultsKey = "onScreenKeyboardCursorHidden"

    // MARK: - Chord Detection
    /// Time window for detecting simultaneous button presses as a chord (seconds)
    static let chordDetectionWindow: TimeInterval = 0.15

    // MARK: - Sequence Detection
    /// Default max time between consecutive button presses in a sequence (seconds)
    static let defaultSequenceStepTimeout: TimeInterval = 0.4
    /// Maximum steps allowed in a sequence
    static let maxSequenceSteps: Int = 8

    // MARK: - Long Hold Detection
    /// Default time threshold for distinguishing long hold from regular press (seconds)
    static let defaultLongHoldThreshold: TimeInterval = 0.5

    // MARK: - Double Tap Detection
    /// Default time window for double-tap detection (seconds)
    static let defaultDoubleTapThreshold: TimeInterval = 0.3

    // MARK: - Joystick Configuration
    /// Polling frequency for joystick input (Hz)
    static let joystickPollFrequency: Double = 120.0
    static let joystickPollInterval: TimeInterval = 1.0 / joystickPollFrequency

    /// Low-pass filter frequency range for joystick smoothing (Hz)
    static let joystickMinCutoffFrequency: Double = 4.0
    static let joystickMaxCutoffFrequency: Double = 14.0

    /// Joystick scrolling double-tap window (seconds)
    static let scrollDoubleTapWindow: TimeInterval = 0.4

    /// Threshold for scroll tap detection (0-1 range)
    static let scrollTapThreshold: Double = 0.45

    /// Direction ratio for scroll tap detection
    static let scrollTapDirectionRatio: Double = 0.8

    /// Horizontal scroll threshold ratio - prevents accidental panning when scrolling vertically
    /// When |y| > |x| (vertical dominant), horizontal scroll is suppressed unless |x| >= |y| * ratio
    /// Higher values = harder to accidentally pan (0.5 means horizontal must be 50% of vertical)
    static let scrollHorizontalThresholdRatio: Double = 0.7

    // MARK: - UI Display Updates
    /// Display refresh rate for UI updates (Hz, much slower than input processing)
    static let displayRefreshFrequency: Double = 15.0
    static let displayRefreshInterval: TimeInterval = 1.0 / displayRefreshFrequency

    /// Display update deadzone threshold - only update UI if value changes this much
    static let displayUpdateDeadzone: Double = 0.01

    /// Throttle display updates to avoid UI blocking with high-frequency joystick data
    static let displayUpdateThrottleMs: Int = Int(1000.0 / displayRefreshFrequency)

    // MARK: - Focus Mode
    /// Pause duration after exiting focus mode to allow joystick adjustment (seconds)
    static let focusExitPauseDuration: TimeInterval = 0.1

    /// Exponential smoothing constant for focus mode multiplier transitions
    static let focusMultiplierSmoothingAlpha: Double = 0.08

    /// Haptic feedback intensity for focus mode (0.0-1.0)
    static let focusEntryHapticIntensity: Float = 0.5
    static let focusEntryHapticSharpness: Float = 1.0
    static let focusEntryHapticDuration: TimeInterval = 0.12

    static let focusExitHapticIntensity: Float = 0.5
    static let focusExitHapticSharpness: Float = 0.3
    static let focusExitHapticDuration: TimeInterval = 0.15

    /// Haptic feedback for command wheel segment changes (crisp light tick)
    static let wheelSegmentHapticIntensity: Float = 0.12
    static let wheelSegmentHapticSharpness: Float = 1.0

    /// Haptic feedback for crossing the command wheel perimeter boundary (deep thud)
    static let wheelPerimeterHapticIntensity: Float = 0.35
    static let wheelPerimeterHapticSharpness: Float = 0.15

    /// Haptic feedback for force quit ready (light double-tap confirmation)
    static let wheelForceQuitHapticIntensity: Float = 0.15
    static let wheelForceQuitHapticSharpness: Float = 1.0
    static let wheelForceQuitHapticGap: TimeInterval = 0.05
    /// Haptic feedback for command wheel activation (selection confirmed)
    static let wheelActivateHapticIntensity: Float = 0.18
    static let wheelActivateHapticSharpness: Float = 0.7
    static let wheelActivateHapticDuration: TimeInterval = 0.08
    /// Haptic feedback for command wheel secondary action (force quit / incognito)
    static let wheelSecondaryHapticIntensity: Float = 0.3
    static let wheelSecondaryHapticSharpness: Float = 0.9
    static let wheelSecondaryHapticDuration: TimeInterval = 0.1
    /// Haptic feedback for switching command wheel item sets (primary/secondary)
    static let wheelSetEnterHapticIntensity: Float = 0.22
    static let wheelSetEnterHapticSharpness: Float = 0.9
    static let wheelSetEnterHapticDuration: TimeInterval = 0.06
    static let wheelSetExitHapticIntensity: Float = 0.16
    static let wheelSetExitHapticSharpness: Float = 0.4
    static let wheelSetExitHapticDuration: TimeInterval = 0.07
    /// Minimum time between command wheel haptic ticks
    static let wheelSegmentHapticCooldown: TimeInterval = 0.06
    static let wheelPerimeterHapticCooldown: TimeInterval = 0.08

    /// Haptic feedback for on-screen keyboard visibility
    static let keyboardShowHapticIntensity: Float = 0.2
    static let keyboardShowHapticSharpness: Float = 0.6
    static let keyboardShowHapticDuration: TimeInterval = 0.08
    static let keyboardHideHapticIntensity: Float = 0.15
    static let keyboardHideHapticSharpness: Float = 0.3
    static let keyboardHideHapticDuration: TimeInterval = 0.08
    /// Haptic feedback for on-screen keyboard actions (key/app/quick text)
    static let keyboardActionHapticIntensity: Float = 0.12
    static let keyboardActionHapticSharpness: Float = 0.8
    static let keyboardActionHapticDuration: TimeInterval = 0.06

    /// Haptic feedback for webhook/HTTP request success (crisp confirmation)
    static let webhookSuccessHapticIntensity: Float = 0.25
    static let webhookSuccessHapticSharpness: Float = 0.9
    static let webhookSuccessHapticDuration: TimeInterval = 0.08

    /// Haptic feedback for webhook/HTTP request failure (double pulse, more intense)
    static let webhookFailureHapticIntensity: Float = 0.5
    static let webhookFailureHapticSharpness: Float = 0.3
    static let webhookFailureHapticDuration: TimeInterval = 0.15
    static let webhookFailureHapticGap: TimeInterval = 0.1  // Gap between double pulses

    /// Haptic feedback for controller lock (descending double-pulse: sharp strike → deep settle)
    static let lockHapticIntensity1: Float = 0.7
    static let lockHapticSharpness1: Float = 0.8
    static let lockHapticDuration1: TimeInterval = 0.06
    static let lockHapticGap: TimeInterval = 0.04
    static let lockHapticIntensity2: Float = 0.4
    static let lockHapticSharpness2: Float = 0.2
    static let lockHapticDuration2: TimeInterval = 0.10

    /// Haptic feedback for controller unlock (single crisp spring-release pulse)
    static let unlockHapticIntensity: Float = 0.5
    static let unlockHapticSharpness: Float = 0.9
    static let unlockHapticDuration: TimeInterval = 0.08

    // MARK: - Input Simulation Timing
    /// Delay between modifier key presses (milliseconds)
    static let modifierPressDelay: useconds_t = 20000  // 20ms

    /// Delay before main key press after modifiers are held (milliseconds)
    static let postModifierDelay: useconds_t = 20000  // 20ms

    /// Duration to hold main key down (milliseconds)
    static let keyPressDuration: useconds_t = 50000  // 50ms

    /// Hold and gap for presses that queued up behind an identical one (a
    /// fast Dial turn or wheel spin), sent together under one modifier hold
    static let burstKeyPressDuration: useconds_t = 15000  // 15ms
    static let burstKeyGap: useconds_t = 10000  // 10ms

    /// Delay before releasing modifiers (milliseconds)
    static let preReleaseDelay: useconds_t = 20000  // 20ms
    
    /// Delay between keystrokes when typing text (milliseconds)
    static let typingDelay: useconds_t = 10000  // 10ms

    // MARK: - Mouse Input
    /// Time threshold for distinguishing multi-clicks (seconds)
    static let multiClickThreshold: TimeInterval = 0.5
    /// Max age for tracked controller cursor position to be used for click placement under Accessibility Zoom
    static let zoomTrackedClickMaxAge: TimeInterval = 2.0

    // MARK: - DualSense Touchpad
    /// Base scale for converting touchpad normalized deltas to mouse counts.
    /// DualSense touchpad is ~41mm wide, normalized to -1..1 (2.0 range).
    /// This converts to mouse counts that macOS native acceleration can work with.
    /// Value tuned so that default sensitivity feels like a regular Mac trackpad.
    static let touchpadNativeScale: Double = 650.0
    /// Steam Controller pads report more small idle motion than DualSense.
    /// Keep a higher movement floor so resting/clicking a thumb does not drag windows.
    static let steamTouchpadDeadzoneFloor: Double = 0.005
    /// Legacy sensitivity multiplier (kept for non-native code paths)
    static let touchpadSensitivityMultiplier: Double = 15.0
    /// Touchpad delta magnitude used to normalize acceleration curve
    static let touchpadAccelerationMaxDelta: Double = 0.12
    /// Maximum boost applied by touchpad acceleration
    static let touchpadAccelerationMaxBoost: Double = 2.0
    /// Minimum smoothing alpha to prevent freezing at max smoothing
    static let touchpadMinSmoothingAlpha: Double = 0.1
    /// Reset smoothing if touchpad events pause longer than this
    static let touchpadSmoothingResetInterval: TimeInterval = 0.12
    /// Movement threshold to ignore click-induced touchpad jitter and tap drift
    /// DualSense touchpad has inherent drift of ~0.02-0.03 even when holding still
    static let touchpadClickMovementThreshold: Double = 0.04
    /// Steam Controller touchpad clicks push the thumb across the pad surface
    /// more than DualSense. Keep normal click movement quiet until the user
    /// moves far enough to look like an intentional drag.
    static let steamTouchpadClickMovementThreshold: Double = 0.10
    /// Time after touch starts before movement is allowed (prevents tap-induced drift)
    /// Increased to 150ms to cover most tap durations
    static let touchpadTouchSettleInterval: TimeInterval = 0.15
    /// Maximum duration for a touch to be recognized as a tap (for tap-to-click gesture)
    static let touchpadTapMaxDuration: TimeInterval = 0.5
    /// Maximum movement during a tap for it to still be recognized as a tap
    /// DualSense touchpad has significant inherent jitter, so this needs to be fairly high
    static let touchpadTapMaxMovement: Double = 0.35
    /// Duration for a touch to trigger long tap (uses same threshold as button long hold)
    static let touchpadLongTapThreshold: TimeInterval = 0.5
    /// Maximum movement during a long tap (tighter than regular tap since user is holding still)
    static let touchpadLongTapMaxMovement: Double = 0.05
    /// Maximum movement for secondary finger in two-finger tap (more lenient due to touchpad noise)
    /// DualSense secondary finger tracking is very noisy, needs high threshold
    static let touchpadTwoFingerTapMaxMovement: Double = 0.9
    /// Maximum cumulative gesture (center) movement for two-finger tap
    /// If the gesture center moved more than this, it's a scroll/pan, not a tap
    static let touchpadTwoFingerTapMaxGestureDistance: Double = 0.05
    /// Maximum cumulative pinch (finger distance change) for two-finger tap
    /// If fingers moved apart/together more than this, it's a pinch/zoom, not a tap
    static let touchpadTwoFingerTapMaxPinchDistance: Double = 0.05
    /// Minimum pinch (distance change) to trigger zoom gesture
    /// Higher = requires more deliberate pinch to trigger zoom
    static let touchpadPinchDeadzone: Double = 0.05
    /// Steam two-pad pinch should require a more deliberate spread/pinch than
    /// DualSense so ordinary two-pad resting or small opposing drift does not zoom.
    static let steamTouchpadPinchDeadzone: Double = 0.075
    /// Brief lock to prevent pinch direction flips on quick releases (prevents snap-back)
    static let touchpadPinchDirectionLockInterval: TimeInterval = 0.1
    /// Sensitivity multiplier for pinch-to-zoom (distance delta -> scroll amount)
    static let touchpadPinchSensitivityMultiplier: Double = 12000.0
    /// Steam Controller two-pad pinch distance is normalized across a wider
    /// virtual surface, so it needs more gain than a single physical touchpad.
    static let steamTouchpadPinchSensitivityMultiplier: Double = 48000.0
    /// Steam two-pad gestures should only take over when both pads are moving.
    static let steamTouchpadTwoPadGestureMovementDeadzone: Double = 0.015
    /// Keep two-pad gesture suppression alive briefly between alternating
    /// left/right HID reports so cursor movement cannot leak during pinch.
    static let steamTouchpadTwoPadGestureContinuationInterval: TimeInterval = 0.16
    /// Some Steam Controller touchpad click reports bounce a second press shortly
    /// after release. Ignore that bounce so a single physical click stays single.
    static let steamTouchpadClickDebounceInterval: TimeInterval = 0.035
    /// Delay every Steam touchpad click release. The pressure switch can
    /// flicker during click wobble, sometimes even while touch reports briefly
    /// drop to false, and posting mouseUp immediately turns one physical click
    /// into two.
    static let steamTouchpadClickReleaseSettleInterval: TimeInterval = 0.12
    /// Delay tap dispatch briefly so a late physical click packet can cancel it.
    static let steamTouchpadTapClickSuppressionWindow: TimeInterval = 0.09
    /// Suppress Steam touchpad tap actions right after a physical click on the
    /// same pad. Click wobble can look like a tiny tap/lift after mouseUp.
    static let steamTouchpadPostClickTapSuppressionInterval: TimeInterval = 0.2
    /// Explicit click tick used when Steam Controller lizard mode is suppressed.
    static let steamTouchpadClickHapticIntensity: Float = 0.9
    static let steamTouchpadClickHapticSharpness: Float = 1.0
    static let steamTouchpadClickHapticDuration: TimeInterval = 0.03
    /// Light texture ticks while sliding on either Steam Controller pad.
    static let steamTouchpadMovementHapticIntensity: Float = 0.16
    static let steamTouchpadMovementHapticSharpness: Float = 1.0
    static let steamTouchpadMovementHapticDuration: TimeInterval = 0.018
    static let steamTouchpadMovementHapticDistanceStep: Double = 0.05
    static let steamTouchpadMovementHapticSampleDeadzone: Double = 0.003
    static let steamTouchpadMovementHapticMinInterval: TimeInterval = 0.04
    /// Ratio threshold: if pinch/pan ratio exceeds this, treat as pinch gesture
    /// Higher = pinch must be more dominant over pan to trigger zoom
    static let touchpadPinchVsPanRatio: Double = 1.8
    /// Cooldown period after a tap where movement is suppressed (prevents double-tap drift)
    static let touchpadTapCooldown: TimeInterval = 0.2
    /// Two-finger pan scaling (normalized delta -> pixel scroll)
    static let touchpadPanSensitivityMultiplier: Double = 3000.0
    /// Apple TV Remote clickpad outer-ring threshold for circular scrolling.
    static let appleTVRemoteCircularScrollMinRadius: Double = 0.62
    /// Minimum per-sample angle change, in radians, to count as circular scroll.
    static let appleTVRemoteCircularScrollMinAngleDelta: Double = 0.01
    /// Minimum tangential travel along the ring before circular scroll activates.
    static let appleTVRemoteCircularScrollMinTangentialTravel: Double = 0.008
    /// Tangential motion must dominate radial drift by this ratio.
    static let appleTVRemoteCircularScrollTangentialDominanceRatio: Double = 1.25
    /// Angle delta to scroll-pixel scale for Apple TV Remote circular scroll.
    static let appleTVRemoteCircularScrollSensitivityMultiplier: Double = 520.0
    /// Minimum pan movement to start scrolling
    static let touchpadPanDeadzone: Double = 0.002
    /// Minimum distance between fingers to treat as two-finger gesture
    static let touchpadTwoFingerMinDistance: Double = 0.06
    /// How long to consider secondary touch valid without updates (also blocks mouse movement after gestures)
    static let touchpadSecondaryStaleInterval: TimeInterval = 0.04
    /// Momentum tick frequency (Hz)
    static let touchpadMomentumFrequency: Double = 120.0
    /// Momentum tick interval (seconds)
    static let touchpadMomentumTickInterval: TimeInterval = 1.0 / touchpadMomentumFrequency
    /// Minimum time delta used for momentum calculations
    static let touchpadMomentumMinDeltaTime: TimeInterval = 1.0 / 240.0
    /// Max idle time before momentum is suppressed
    static let touchpadMomentumMaxIdleInterval: TimeInterval = 1.5
    /// Exponential decay rate for momentum velocity (per second)
    static let touchpadMomentumDecay: Double = 0.95
    /// Minimum velocity to start momentum after lift (pixels/second)
    static let touchpadMomentumStartVelocity: Double = 1100.0
    /// Minimum duration velocity must exceed threshold before momentum is triggered (seconds)
    static let touchpadMomentumSustainedDuration: TimeInterval = 0.03
    /// Minimum velocity to keep momentum running (pixels/second)
    static let touchpadMomentumStopVelocity: Double = 30.0
    /// Maximum time since last fast pan sample to start momentum after lift (seconds)
    static let touchpadMomentumReleaseWindow: TimeInterval = 0.1
    /// Clamp momentum velocity to avoid spikes (pixels/second)
    static let touchpadMomentumMaxVelocity: Double = 20000.0
    /// Smoothing for gesture velocity estimation (0-1)
    static let touchpadMomentumVelocitySmoothingAlpha: Double = 0.35
    /// Minimum boost applied at threshold velocity
    static let touchpadMomentumBoostMin: Double = 0.4
    /// Maximum boost applied at high velocities
    static let touchpadMomentumBoostMax: Double = 1.4
    /// Velocity at which max boost is reached (pixels/second)
    static let touchpadMomentumBoostMaxVelocity: Double = 5000.0
    /// UserDefaults key for remembering last connected controller type (DualSense/PS5)
    static let lastControllerWasDualSenseKey: String = "lastControllerWasDualSense"
    /// UserDefaults key for remembering if last DualSense was an Edge controller
    static let lastControllerWasDualSenseEdgeKey: String = "lastControllerWasDualSenseEdge"
    /// UserDefaults key for remembering last connected controller type (DualShock/PS4)
    static let lastControllerWasDualShockKey: String = "lastControllerWasDualShock"
    /// UserDefaults key for remembering last connected controller type (Nintendo Joy-Con/Pro Controller)
    static let lastControllerWasNintendoKey: String = "lastControllerWasNintendo"
    /// UserDefaults key for remembering if last Xbox controller was an Elite Series 2
    static let lastControllerWasXboxEliteKey: String = "lastControllerWasXboxElite"
    /// UserDefaults key for remembering if last connected controller was a Steam Controller
    static let lastControllerWasSteamControllerKey: String = "lastControllerWasSteamController"
    /// UserDefaults key for remembering if last connected controller was an Apple TV/Siri Remote
    static let lastControllerWasAppleTVRemoteKey: String = "lastControllerWasAppleTVRemote"
    /// UserDefaults key for remembering if last connected controller was a Wii Remote
    static let lastControllerWasWiimoteKey: String = "lastControllerWasWiimote"
    /// Wii Remote pointer tuning (read live by the Wiimote HID backend)
    static let wiimoteTiltRollSpeedKey: String = "wiimoteTiltRollSpeed"
    static let wiimoteTiltPitchSpeedKey: String = "wiimoteTiltPitchSpeed"
    static let wiimoteTiltDeadzoneKey: String = "wiimoteTiltDeadzone"
    static let wiimoteIRSpeedKey: String = "wiimoteIRSpeed"
    static let wiimoteIRSmoothingKey: String = "wiimoteIRSmoothing"
    static let wiimoteTiltEnabledKey: String = "wiimoteTiltEnabled"
    static let wiimoteIREnabledKey: String = "wiimoteIREnabled"
    /// MX Master device settings (applied over HID++ by MXMasterInputService)
    static let mxMasterDPIKey: String = "mxMasterDPI"
    static let mxMasterInvertVerticalWheelKey: String = "mxMasterInvertVerticalWheel"
    static let mxMasterInvertThumbWheelKey: String = "mxMasterInvertThumbWheel"
    static let mxMasterSmartShiftKey: String = "mxMasterSmartShift"
    /// Surface Dial: haptic click on every rotation step (default on)
    static let surfaceDialHapticDetentsKey: String = "surfaceDialHapticDetents"
    /// UserDefaults key to enable touchpad debug logging
    static let touchpadDebugLoggingKey: String = "touchpad.debug"
    /// Env var to enable touchpad debug logging
    static let touchpadDebugEnvKey: String = "XCM_TOUCHPAD_DEBUG"
    /// Minimum interval between touchpad debug logs
    static let touchpadDebugLogInterval: TimeInterval = 0.05
    /// Env var to enable runtime performance probe logging
    static let performanceProbeEnvKey: String = "XCM_PERF_PROBE"
    /// Env var label included in performance probe logs
    static let performanceScenarioEnvKey: String = "XCM_PERF_SCENARIO"
    /// Env var to force legacy idle display publishing behavior for perf comparison
    static let performanceLegacyDisplayEnvKey: String = "XCM_PERF_FORCE_LEGACY_DISPLAY_PUBLISHING"
    /// Env var to force legacy always-on motion behavior for perf comparison
    static let performanceLegacyMotionEnvKey: String = "XCM_PERF_FORCE_LEGACY_ALWAYS_ON_MOTION"
    /// Env var to force motion sensors off regardless of profile for perf comparison
    static let performanceForceMotionDisabledEnvKey: String = "XCM_PERF_FORCE_MOTION_DISABLED"
    static let performanceProbeEnabled: Bool = ProcessInfo.processInfo.environment[performanceProbeEnvKey] == "1"
    static let performanceScenarioLabel: String = ProcessInfo.processInfo.environment[performanceScenarioEnvKey] ?? "default"
    static let performanceForceLegacyDisplayPublishing: Bool = ProcessInfo.processInfo.environment[performanceLegacyDisplayEnvKey] == "1"
    static let performanceForceLegacyAlwaysOnMotion: Bool = ProcessInfo.processInfo.environment[performanceLegacyMotionEnvKey] == "1"
    static let performanceForceMotionDisabled: Bool = ProcessInfo.processInfo.environment[performanceForceMotionDisabledEnvKey] == "1"

    // MARK: - D-Pad Navigation Repeat
    /// Initial delay before D-pad repeat starts, similar to keyboard repeat delay (seconds)
    static let dpadRepeatInitialDelay: TimeInterval = 0.4
    /// Interval between D-pad repeats once started (seconds)
    static let dpadRepeatInterval: TimeInterval = 0.08

    // MARK: - Button Processing
    /// Delay for chord button release processing (seconds)
    static let chordReleaseProcessingDelay: TimeInterval = 0.18

    /// Modifier key check delay (milliseconds)
    static let modifierReleaseCheckDelay: TimeInterval = 0.05

    // MARK: - Profile Management
    /// Configuration directory (preferred)
    static let configDirectory: String = {
        let homeDir = NSHomeDirectory()
	return (homeDir as NSString).appendingPathComponent(".config/controllerkeys")
    }()

    /// Previous ControllerKeys configuration directory (for migration)
    static let previousConfigDirectory: String = {
	let homeDir = NSHomeDirectory()
        return (homeDir as NSString).appendingPathComponent(".controllerkeys")
    }()

    /// Legacy configuration directory (for migration)
    static let legacyConfigDirectory: String = {
        let homeDir = NSHomeDirectory()
        return (homeDir as NSString).appendingPathComponent(".xbox-controller-mapper")
    }()

    /// Configuration file name
    static let configFileName: String = "config.json"

    static var configFilePath: String {
        (configDirectory as NSString).appendingPathComponent(configFileName)
    }

    static var legacyConfigFilePath: String {
        (legacyConfigDirectory as NSString).appendingPathComponent(configFileName)
    }

    static var previousConfigFilePath: String {
	(previousConfigDirectory as NSString).appendingPathComponent(configFileName)
    }

    // MARK: - Scripting
    /// Maximum execution time for a single script invocation (milliseconds)
    static let scriptExecutionTimeoutMs: Int = 2000
    /// JavaScript run time after which JavaScriptCore stops a script (seconds).
    /// Time blocked in delay()/hold()/shell() doesn't count; it exists to end
    /// runaway loops.
    static let scriptTerminationSeconds: Double = 5
    /// Maximum execution time for shell() commands within scripts (seconds)
    static let shellCommandTimeoutSeconds: Int = 5

    // MARK: - Swipe Typing
    /// Left trigger threshold to begin a swipe gesture
    static let swipeTriggerThreshold: Float = 0.5
    /// Left trigger threshold to end a swipe gesture (hysteresis)
    static let swipeTriggerReleaseThreshold: Float = 0.4
    /// Minimum samples required before running inference
    static let swipeMinimumSamples: Int = 5
    /// Maximum samples collected per swipe gesture
    static let swipeMaximumSamples: Int = 256
    /// Maximum sample rate for swipe path collection (Hz)
    static let swipeSampleRateLimit: Double = 60.0
    /// Haptic feedback when starting a swipe gesture (soft thump)
    static let swipeBeginHapticIntensity: Float = 0.15
    static let swipeBeginHapticSharpness: Float = 0.3
    static let swipeBeginHapticDuration: TimeInterval = 0.06
    /// Haptic feedback when ending a swipe gesture (sharper click)
    static let swipeEndHapticIntensity: Float = 0.25
    static let swipeEndHapticSharpness: Float = 0.8
    static let swipeEndHapticDuration: TimeInterval = 0.06

    // MARK: - Motion Gesture Detection
    /// Minimum rotation rate to begin tracking a gesture (rad/s)
    static let gestureActivationThreshold: Double = 5.0
    /// Cooldown between consecutive gesture detections in the same direction (seconds)
    static let gestureCooldown: TimeInterval = 0.5
    /// Cooldown before the opposite direction gesture can fire (seconds).
    /// Prevents the return/recoil motion from accidentally triggering the reverse gesture.
    static let gestureOppositeDirectionCooldown: TimeInterval = 1.5
    /// Rotation rate must drop below this before a new gesture can be detected (rad/s).
    /// Prevents the return/recoil motion from triggering the opposite gesture.
    static let gestureSettlingThreshold: Double = 2.0
    /// Ratio of peak velocity at which gesture is considered complete
    static let gestureCompletionRatio: Double = 0.4
    /// Minimum peak velocity for a valid gesture (rad/s)
    static let gestureMinPeakVelocity: Double = 7.0
    /// Minimum rotation rate to begin tracking a roll (steer) gesture (rad/s).
    /// Lower than pitch because sideways rolls produce less angular velocity.
    static let gestureRollActivationThreshold: Double = 3.5
    /// Minimum peak velocity for a valid roll (steer) gesture (rad/s)
    static let gestureRollMinPeakVelocity: Double = 5.0
    /// Maximum duration for a gesture before it's discarded as too slow (seconds)
    static let gestureMaxDuration: TimeInterval = 1.0
    // MARK: - Gyro Aiming (Focus Mode)
    /// Horizontal (roll) axis boost factor to compensate for lower angular velocity
    /// compared to pitch for the same physical effort.
    static let gyroAimingRollBoost: Double = 2.2
    /// Steam Controller cursor aiming uses the same raw sensor units as gestures,
    /// but a lower cursor scale keeps focus-mode aim usable for small UI targets.
    static let steamGyroAimingSensitivityMultiplier: Double = 2.4
    /// Steam Controller motion gestures should use the controller's raw 2000 deg/s
    /// gyro scale, independent of the lower cursor-aiming scale above.
    static let steamGyroGestureSensitivityMultiplier: Double = 2000.0 / 180.0
    /// Steam Controller horizontal aim can land on either the roll or yaw gyro
    /// axis depending on how the controller is held. Blend yaw in, but avoid
    /// canceling the current roll axis when signs disagree.
    static let steamGyroAimingYawBlend: Double = 0.75
    /// Steam already blends roll/yaw before entering the cursor pipeline, so do
    /// not apply the generic roll boost a second time.
    static let steamGyroAimingRollBoost: Double = 1.0

    /// Haptic feedback for gesture detection
    static let gestureHapticIntensity: Float = 0.3
    static let gestureHapticSharpness: Float = 0.8
    static let gestureHapticDuration: TimeInterval = 0.1

    // MARK: - Update Checking
    /// GitHub repo for checking releases
    static let updateCheckGitHubRepo: String = "NSEvent/xbox-controller-mapper"
    /// Gumroad purchase URL
    static let updateCheckGumroadURL: String = "https://thekevintang.gumroad.com/l/xbox-controller-mapper"
    /// List price shown on in-app buy buttons, so the ask is concrete before
    /// the checkout page loads. A price change must update this, the Gumroad
    /// listing, AND TelemetryModels.offerVersion together — offerVersion
    /// stamps the price into every telemetry event for offer attribution.
    static let licensePriceDisplay: String = "$19.99"
    /// Minimum interval between update checks (24 hours)
    static let updateCheckInterval: TimeInterval = 86400
    /// Suppress notifications for "remind later" duration (3 days)
    static let updateCheckRemindLaterInterval: TimeInterval = 259200
    /// UserDefaults key for last update check timestamp
    static let updateCheckLastCheckedKey: String = "updateCheck.lastChecked"
    /// UserDefaults key for version the user chose to skip
    static let updateCheckSkippedVersionKey: String = "updateCheck.skippedVersion"
    /// UserDefaults key for "remind me later" timestamp
    static let updateCheckRemindLaterDateKey: String = "updateCheck.remindLaterDate"

    // MARK: - Battery Monitoring
    /// Interval between battery info updates (seconds)
    static let batteryUpdateInterval: TimeInterval = 10.0

    // MARK: - Bluetooth Keep-Alive
    /// Timer fires every 30s to check idle state
    static let keepAliveCheckInterval: TimeInterval = 30.0
    /// Only send tickle after 60s of no HID input
    static let keepAliveIdleThreshold: TimeInterval = 60.0
    /// UserDefaults key for the keep-alive toggle
    static let keepAliveEnabledKey: String = "bluetoothKeepAliveEnabled"

    // MARK: - Battery Light Bar
    /// Battery percentage at or below which the light bar blinks red
    static let batteryBlinkThreshold: Float = 0.05
    /// Blink interval (seconds) — on/off cycle
    static let batteryBlinkInterval: TimeInterval = 0.5
    /// Charging animation tick rate (Hz)
    static let chargingAnimFrequency: Double = 30.0
    /// Charging animation: one full pulse cycle duration (seconds)
    static let chargingAnimCycleDuration: Double = 2.0
}

// MARK: - Button Colors

import SwiftUI

/// Centralized color definitions for controller face buttons
enum ButtonColors {
    // MARK: - Xbox Face Button Colors
    static let xboxA = Color(red: 0.4, green: 0.8, blue: 0.2)   // Vibrant Green
    static let xboxB = Color(red: 0.9, green: 0.2, blue: 0.2)   // Jewel Red
    static let xboxX = Color(red: 0.1, green: 0.4, blue: 0.9)   // Deep Blue
    static let xboxY = Color(red: 1.0, green: 0.7, blue: 0.0)   // Amber/Gold

    // MARK: - PlayStation Face Button Colors
    static let psCross = Color(red: 0.55, green: 0.70, blue: 0.95)    // Light Blue
    static let psCircle = Color(red: 1.0, green: 0.45, blue: 0.50)    // Red/Pink
    static let psSquare = Color(red: 0.90, green: 0.55, blue: 0.75)   // Pink/Magenta
    static let psTriangle = Color(red: 0.45, green: 0.85, blue: 0.75) // Teal/Cyan

    /// Get Xbox face button color for a button
    static func xbox(_ button: ControllerButton) -> Color? {
        switch button {
        case .a: return xboxA
        case .b: return xboxB
        case .x: return xboxX
        case .y: return xboxY
        default: return nil
        }
    }

    /// Get PlayStation face button color for a button
    static func playStation(_ button: ControllerButton) -> Color? {
        switch button {
        case .a: return psCross     // Cross
        case .b: return psCircle    // Circle
        case .x: return psSquare    // Square
        case .y: return psTriangle  // Triangle
        default: return nil
        }
    }
}
