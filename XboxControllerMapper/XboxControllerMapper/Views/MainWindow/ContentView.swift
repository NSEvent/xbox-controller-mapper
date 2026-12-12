import SwiftUI
import UniformTypeIdentifiers

private struct LayerConfigurationSelection: Identifiable {
	let profileId: UUID
	let layerId: UUID
	var id: UUID { layerId }
}

/// Main window content view
struct ContentView: View {
    @EnvironmentObject var controllerService: ControllerService
    @EnvironmentObject var profileManager: ProfileManager
    @EnvironmentObject var appMonitor: AppMonitor
    @EnvironmentObject var mappingEngine: MappingEngine
    @EnvironmentObject var inputLogService: InputLogService
    @EnvironmentObject var usageStatsService: UsageStatsService
    @State private var selectedButton: ControllerButton?
    @State private var configuringButton: ControllerButton?
	@StateObject private var physicalCapture = PhysicalInputCaptureSession()
    @State private var showingChordSheet = false
    @State private var editingChord: ChordMapping?
    @State private var showingSequenceSheet = false
    @State private var editingSequence: SequenceMapping?
    @State private var showingSettingsSheet = false
    @State private var showingCommandPalette = false
	@State private var profileForLinkedApps: Profile?
	@State private var profileForLinkedControllers: Profile?
	@State private var layerLinkedAppsSelection: LayerConfigurationSelection?
	@State private var layerLEDSettingsSelection: LayerConfigurationSelection?
    @AppStorage("hasSeenConfigurationOverview") private var hasSeenConfigurationOverview = false
    @AppStorage("hasShownTrialWelcome") private var hasShownTrialWelcome = false
    // Automatic presentations of the trial-expired sheet (expiry transition,
    // or window open while expired) happen at most once per week. Seconds
    // since the reference date; 0 = never shown (a one-time migration seeds
    // this for installs that saw the pre-cadence one-shot sheet). The clock
    // stamps only for expired-state presentations, at both present and
    // dismiss, so pre-expiry prompts can't suppress the at-expiry one.
    @AppStorage("lastExpiryPromptAt") private var lastExpiryPromptAt = 0.0
    @ObservedObject private var license = LicenseManager.shared
    @State private var showingWelcome = false
    // Which surface asked for the welcome/license sheet — telemetry dimension.
    @State private var welcomeSurface = "expired_sheet"
    // True when the sheet was opened from a purchase-intent surface (locked
    // toggle, menu bar, notification click) rather than the first-run flow —
    // the sheet then leads with the buy button even while the trial is live.
    @State private var welcomeIsPurchaseIntent = false
    // One-time, dismissible "leave a review" nudge for long-time licensed users.
    // Timing/one-shot logic lives in ReviewRequestManager; this only drives the
    // sheet.
    @State private var showingReviewRequest = false
    @AppStorage("hasCompletedPermissionsOnboarding") private var hasCompletedOnboarding = false
    // Decoupled from the permissions wizard: tracks whether the user has seen the
    // one-time interactive controller intro. Lets existing users who already
    // finished the old permissions-only wizard still get the intro once.
    @AppStorage("hasSeenControllerIntro") private var hasSeenControllerIntro = false
    @State private var showingOnboarding = false
    @State private var onboardingStartStep: OnboardingStep = .welcome
    @ObservedObject private var permissions = PermissionsManager.shared
    @State private var selectedTab = 0
	@State private var temporarilyRevealedSection: MainWindowSection?
	@State private var joystickNavigationSide: JoystickSide?
    @State private var isMagnifying = false // Track active magnification to prevent tap conflicts
    @State private var selectedLayerId: UUID? = nil // nil = base layer
    @State private var showingAddLayerSheet = false
    @State private var editingLayerId: UUID? = nil
    @State private var isSwapMode: Bool = false
    @State private var swapFirstButton: ControllerButton? = nil
	@AppStorage("profileSidebarVisible") private var profileSidebarVisible = true

	private var controllerPreviewLayout: ControllerPreviewLayout {
		Self.effectivePreviewLayout(
			pinned: profileManager.editingProfile?.controllerPreviewLayout,
			screenshotVariant: AppRuntime.screenshotVariant
		)
	}

	/// `--screenshot-variant` stages a specific device, so captures follow it
	/// instead of whatever preview the live profile has pinned (the pin is
	/// left untouched on disk).
	static func effectivePreviewLayout(
		pinned: ControllerPreviewLayout?,
		screenshotVariant: String?
	) -> ControllerPreviewLayout {
		screenshotVariant == nil ? (pinned ?? .active) : .active
	}

	private var controllerPresentationState: ControllerPresentationState {
		controllerService.threadSafeControllerPresentationState
	}

	private var controllerVisualDescriptor: ControllerVisualDescriptor {
		ControllerVisualDescriptor.resolved(previewLayout: controllerPreviewLayout, using: controllerService)
	}

	private var controllerPreviewLayoutBinding: Binding<ControllerPreviewLayout> {
		Binding(
			get: { controllerPreviewLayout },
			set: { profileManager.setControllerPreviewLayout($0, in: profileManager.editingProfile) }
		)
	}
    @State private var showingGestureSheet = false
    @State private var editingGestureType: MotionGestureType?
    @State private var scrollKeyMonitor: Any?
    @AppStorage(MainWindowSection.hiddenDefaultsKey) private var hiddenSectionTags = ""
    @AppStorage(WindowBackgroundDefaults.opacityKey) private var windowBackgroundOpacity: Double = WindowBackgroundDefaults.defaultOpacity
    private var clampedWindowBackgroundOpacity: Double {
        min(max(windowBackgroundOpacity, 0.0), 1.0)
    }
    // Observable mirrors of the UserDefaults-backed flags so the toggle
    // highlights in LayerTabBar re-render whenever these change — whether from
    // the button, the menu bar, or the overlay's own close button. The matching
    // ActionFeedbackIndicator / StreamOverlayManager getters read the same keys,
    // so they stay in sync. Stream show/hide is driven by .onChange below.
    @AppStorage(ActionFeedbackDefaults.enabledKey) private var actionFeedbackEnabled = true
    @AppStorage("streamOverlayEnabled") private var streamOverlayEnabled = false
    var body: some View {
        HSplitView {
            // Sidebar: Profile management
			if profileSidebarVisible {
				ProfileSidebar()
					.frame(minWidth: 200, idealWidth: 220, maxWidth: 260)
					.background(Color.black.opacity(0.2)) // Subtle darkening for sidebar
			}

            // Main content
            VStack(spacing: 0) {
                // Toolbar
				ContentToolbar(
					showingSettingsSheet: $showingSettingsSheet,
					profileSidebarVisible: $profileSidebarVisible,
					showingCommandPalette: $showingCommandPalette,
					onLockedMappingTap: { presentLicensePrompt(surface: "locked_toggle") }
				)
                    .zIndex(1) // Keep above content

                permissionBanner
				InputPreviewStatusBanner()

				if let profile = profileManager.editingProfile, profile.id != profileManager.activeProfileId {
					Label("Editing \(profile.name)", systemImage: "pencil")
						.font(.caption.weight(.medium))
						.foregroundStyle(.secondary)
						.lineLimit(1)
						.frame(maxWidth: .infinity, alignment: .leading)
						.padding(.horizontal, 16)
						.padding(.vertical, 4)
				}

                // Custom tab bar + content
                CustomTabBar(selectedTab: $selectedTab, tabs: customTabs)

                // Tab content (driven by custom tab bar, no native TabView)
                Group {
					switch selectedTab {
					case 16:
						ConfigurationOverviewView(
							selectedLayerId: $selectedLayerId,
							presentation: ConfigurationOverviewPresentation(
								isPlayStation: controllerVisualDescriptor.isPlayStation,
								isDualSense: controllerVisualDescriptor.isDualSense,
								isDualSenseEdge: controllerVisualDescriptor.isDualSenseEdge,
								isDualShock: controllerVisualDescriptor.isDualShock,
								isXboxElite: controllerVisualDescriptor.isXboxElite,
								isSteamController: controllerVisualDescriptor.isSteamController,
								isNintendo: controllerVisualDescriptor.isNintendo,
								isAppleTVRemote: controllerVisualDescriptor.isAppleTVRemote,
								isEightBitDo: controllerVisualDescriptor.eightBitDoModel != nil,
								isOuraRing: controllerVisualDescriptor.isOuraRing,
								isBeamdeskHands: controllerVisualDescriptor.isBeamdeskHands,
								isStickless: controllerVisualDescriptor.isStickless,
								hasTriggers: controllerVisualDescriptor.hasTriggers,
								hasMotion: controllerVisualDescriptor.supportsMotionGestures,
								supportsCommandWheel: controllerVisualDescriptor.supportsCommandWheel,
								supportsPlayerAndMuteLEDs: ControllerLEDPresentationPolicy.supportsPlayerAndMuteLEDs(
									descriptor: controllerVisualDescriptor,
									previewLayout: profileManager.editingProfile?.controllerPreviewLayout ?? .active,
									activeConnectionIsBluetooth: controllerService.isBluetoothConnection
								),
								supportedButtons: controllerVisualDescriptor.supportedButtons,
								deviceName: controllerVisualDescriptor.displayName
							),
							onOpenVisualEditor: {
								selectedTab = MainWindowSection.buttons.rawValue
							},
							onSelect: applyOverviewNavigation
						)
                    case 0:
                        ButtonMappingsTab(
                            selectedButton: $selectedButton,
                            configuringButton: $configuringButton,
                            selectedLayerId: $selectedLayerId,
                            isSwapMode: $isSwapMode,
                            swapFirstButton: $swapFirstButton,
							controllerPreviewLayout: controllerPreviewLayoutBinding,
                            showingAddLayerSheet: $showingAddLayerSheet,
                            editingLayerId: $editingLayerId,
                            editingChord: $editingChord,
                            editingSequence: $editingSequence,
                            isMagnifying: $isMagnifying,
                            actionFeedbackEnabled: $actionFeedbackEnabled,
							streamOverlayEnabled: $streamOverlayEnabled,
							physicalCapture: physicalCapture
                        )
                    case 1:
                        ChordsTab(
                            showingChordSheet: $showingChordSheet,
                            editingChord: $editingChord
                        )
                    case 9:
                        SequencesTab(
                            showingSequenceSheet: $showingSequenceSheet,
                            editingSequence: $editingSequence
                        )
                    case 11:
                        GesturesTab(editingGestureType: $editingGestureType)
                    case 7:
                        MacroListView()
                            .scrollContentBackground(.hidden)
                    case 10:
                        ScriptListView()
                            .scrollContentBackground(.hidden)
					case 12:
						CommandWheelSettingsView(initialLayerId: selectedLayerId)
                            .scrollContentBackground(.hidden)
                    case 14:
                        InputSettingsView()
                            .scrollContentBackground(.hidden)
					case 15:
						RingSettingsView()
							.scrollContentBackground(.hidden)
					case 17:
						TriggerSettingsView().scrollContentBackground(.hidden)
					case 18:
						WiimoteSettingsView()
							.scrollContentBackground(.hidden)
					case 19:
						MXMasterSettingsView()
							.scrollContentBackground(.hidden)
					case 2:
						JoystickSettingsView(
							initialOverrideLayerId: selectedLayerId,
							initialSide: joystickNavigationSide,
							onConsumeInitialNavigation: { joystickNavigationSide = nil }
						)
                            .scrollContentBackground(.hidden)
                    case 4:
                        TouchpadSettingsView()
                            .scrollContentBackground(.hidden)
                    case 5:
                        LEDSettingsView()
                            .scrollContentBackground(.hidden)
                    case 6:
                        MicrophoneSettingsView()
                            .scrollContentBackground(.hidden)
                    case 3:
                        OnScreenKeyboardSettingsView()
                            .scrollContentBackground(.hidden)
                    case 8:
                        StatsView()
                    case 13:
                        HistoryView()
                    default:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 900, minHeight: 650)
        // Global Glass Background
        //
        // NSVisualEffectView with `.behindWindow` blending samples desktop/app
        // content behind the window. To let the user dampen how much of that
        // bleeds through, layer a dark tint ON TOP of the visual effect — its
        // opacity is user-configurable. 0.0 = pure liquid glass, 1.0 = fully
        // opaque dark background.
        .background(
            ZStack {
                GlassVisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                Color(white: 0.2).opacity(clampedWindowBackgroundOpacity)
            }
            .ignoresSafeArea()
        )
        // NOTE: each sheet is hosted on its OWN view via `isolatedSheet` rather
        // than chained directly here. SwiftUI supports only one sheet
        // presentation per view; chaining several on one host makes their
        // presentation states contend, so asking to present one while another
        // is still dismissing silently drops the request and leaves its
        // trigger binding stuck "set" (e.g. the Settings button stops opening
        // Settings until something resets the flag). See `isolatedSheet`.
        .isolatedSheet(item: $configuringButton) { button in
			let isRemote = button.isXiaomiRemoteOnly || controllerVisualDescriptor.isXiaomiRemote || controllerVisualDescriptor.isAppleTVRemote
			let bindingButton = isRemote ? RemoteButtonEquivalence.bindingButton(for: button,
				profile: profileManager.editingProfile, layerId: selectedLayerId) : button
			let physicalButton = selectedButton.flatMap {
				RemoteButtonEquivalence.bindingButton(for: $0, profile: profileManager.editingProfile,
					layerId: selectedLayerId) == bindingButton ? $0 : nil
			} ?? button
            ButtonMappingSheet(
				button: bindingButton,
                mapping: Binding(
                    get: {
                        // Get mapping from layer if editing a layer, otherwise from base
                        if let layerId = selectedLayerId,
						   let layer = profileManager.editingProfile?.layers.first(where: { $0.id == layerId }) {
							return layer.buttonMappings[bindingButton]
								?? profileManager.editingProfile?.buttonMappings[bindingButton]
                        }
						return profileManager.editingProfile?.buttonMappings[bindingButton]
                    },
                    set: { _ in } // Read-only: ButtonMappingSheet saves directly via ProfileManager (see saveMapping())
                ),
					presentationButton: isRemote ? physicalButton : nil,
					isDualSense: controllerVisualDescriptor.isPlayStation,
					isNintendo: controllerVisualDescriptor.isNintendo,
					isSteamController: controllerVisualDescriptor.isSteamController,
					isAppleTVRemote: controllerVisualDescriptor.isAppleTVRemote,
					isWiimote: controllerVisualDescriptor.isWiimote,
					selectedLayerId: selectedLayerId
				)
        }
		.modifier(PhysicalInputCaptureRouting(session: physicalCapture, selectedButton: $selectedButton,
				  configuringButton: $configuringButton, isSwapMode: $isSwapMode, swapFirstButton: $swapFirstButton,
				  profileManager: profileManager, swapDescriptor: controllerVisualDescriptor,
				  selectedLayerId: selectedLayerId, selectedTab: selectedTab))
		.modifier(RuntimeLayerSelectionModifier(mappingEngine: mappingEngine, selectedLayerId: $selectedLayerId))
        .isolatedSheet(isPresented: $showingChordSheet) {
            ChordMappingSheet()
        }
        .isolatedSheet(item: $editingChord) { chord in
            ChordMappingSheet(editingChord: chord)
        }
        .isolatedSheet(isPresented: $showingSequenceSheet) {
            SequenceMappingSheet()
        }
        .isolatedSheet(item: $editingSequence) { sequence in
            SequenceMappingSheet(editingSequence: sequence)
        }
        .isolatedSheet(item: $editingGestureType) { gestureType in
            GestureMappingSheet(
                gestureType: gestureType,
				existingMapping: profileManager.gestureMapping(for: gestureType, in: profileManager.editingProfile)
            )
        }
        .isolatedSheet(isPresented: $showingSettingsSheet) {
            SettingsSheet()
        }
        .isolatedSheet(isPresented: $showingCommandPalette) {
            CommandPaletteView(destinations: paletteDestinations) { destination in
                applyPaletteNavigation(destination)
            }
        }
		.isolatedSheet(item: $profileForLinkedApps) { profile in
			LinkedAppsSheet(profile: profile)
		}
		.isolatedSheet(item: $profileForLinkedControllers) { profile in
			LinkedControllersSheet(profile: profile)
		}
		.isolatedSheet(item: $layerLinkedAppsSelection) { selection in
			LayerLinkedAppsSheet(profileId: selection.profileId, layerId: selection.layerId)
		}
		.isolatedSheet(item: $layerLEDSettingsSelection) { selection in
			LayerLEDSettingsSheet(profileId: selection.profileId, layerId: selection.layerId)
		}
        .isolatedSheet(isPresented: $showingWelcome) {
            TrialWelcomeSheet(onDone: {
                hasShownTrialWelcome = true
                showingWelcome = false
                // Stamp at dismissal so every presentation path — including
                // the first-run flow, which doesn't go through
                // presentLicensePrompt — starts the weekly auto-prompt clock.
                stampExpiryPromptClockIfExpired()
				scheduleConfigurationOverviewIntroduction()
            }, paywallSurface: welcomeSurface, emphasizeBuy: welcomeIsPurchaseIntent)
            .interactiveDismissDisabled()
        }
        .isolatedSheet(isPresented: $showingReviewRequest) {
            ReviewRequestSheet(
                onLeaveReview: {
                    ReviewRequestManager.shared.apply(.leaveReview)
                    if let url = URL(string: Config.updateCheckGumroadURL) {
                        NSWorkspace.shared.open(url)
                    }
                    showingReviewRequest = false
                },
                onNotNow: {
                    ReviewRequestManager.shared.apply(.notNow)
                    showingReviewRequest = false
                },
                onDontAskAgain: {
                    ReviewRequestManager.shared.apply(.dontAskAgain)
                    showingReviewRequest = false
                }
            )
        }
        .isolatedSheet(isPresented: $showingOnboarding) {
            OnboardingView(startStep: onboardingStartStep) {
                hasCompletedOnboarding = true
                hasSeenControllerIntro = true
                showingOnboarding = false
                // Chain into the trial welcome for brand-new users so the two
                // first-run sheets don't fight over presentation.
                if !hasShownTrialWelcome, AppRuntime.screenshotVariant == nil {
                    showingWelcome = true
				} else {
					scheduleConfigurationOverviewIntroduction()
                }
            }
            // The interactive controller-test step needs these to show the live
            // controller and mute the engine for safe preview. Re-injected here
            // because sheet content doesn't inherit the presenter's environment.
            .environmentObject(controllerService)
            .environmentObject(profileManager)
            .environmentObject(mappingEngine)
            .interactiveDismissDisabled()
        }
        // Add keyboard shortcuts for scaling
        .background(
            Button("Zoom In") { profileManager.setUiScale(min(profileManager.uiScale + 0.1, 2.0)) }
                .keyboardShortcut("+", modifiers: .command)
                .hidden()
                .accessibilityHidden(true)
        )
        .background(
            Button("Zoom Out") { profileManager.setUiScale(max(profileManager.uiScale - 0.1, 0.5)) }
                .keyboardShortcut("-", modifiers: .command)
                .hidden()
                .accessibilityHidden(true)
        )
        .background(
            Button("Reset Zoom") {
                profileManager.setUiScale(1.0)
                NotificationCenter.default.post(name: ButtonMappingsTab.resetCanvasNotification, object: nil)
            }
                .keyboardShortcut("0", modifiers: .command)
                .hidden()
                .accessibilityHidden(true)
        )
        .background(
            Button("Previous Tab") { switchTab(direction: -1) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .hidden()
                .accessibilityHidden(true)
        )
        .background(
            Button("Next Tab") { switchTab(direction: 1) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .hidden()
                .accessibilityHidden(true)
        )
        .background(
            Button("Previous Tab Alt") { switchTab(direction: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .hidden()
                .accessibilityHidden(true)
        )
        .background(
            Button("Next Tab Alt") { switchTab(direction: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .hidden()
                .accessibilityHidden(true)
        )
        // ⌘B toggles the profile sidebar (VS Code-style). The profile menu
        // item in ContentToolbar carries the same shortcut so the hint shows
        // next to it, but a menu-content shortcut only fires while the menu is
        // open — this hidden button is what makes ⌘B work globally.
        .background(
            Button("Toggle Profile Sidebar") { profileSidebarVisible.toggle() }
                .keyboardShortcut("b", modifiers: .command)
                .hidden()
                .accessibilityHidden(true)
        )
        // ⌘K opens the command palette — a Spotlight-style jump bar to any
        // section, controller button, or bound shortcut. Hidden button so the
        // shortcut fires globally while the main window is key (same pattern as
        // the tab/zoom shortcuts above).
        .background(
            Button("Command Palette") { showingCommandPalette = true }
                .keyboardShortcut("k", modifiers: .command)
                .hidden()
                .accessibilityHidden(true)
        )
        // Pinch zoom now lives on the Buttons-tab canvas itself
        // (ButtonMappingsTab), anchored at the gesture location.
        .onAppear { installScrollKeyMonitor() }
        .onAppear { selectFirstVisibleTabIfNeeded() }
		.onAppear { scheduleConfigurationOverviewIntroduction() }
        .onAppear {
            // One-time migration from the pre-cadence one-shot expiry sheet:
            // seed the weekly clock so an upgrader who dismissed that sheet
            // recently isn't re-prompted immediately — and "0 = never shown"
            // holds for everyone afterward.
            if lastExpiryPromptAt == 0,
               UserDefaults.standard.bool(forKey: "hasShownExpirySheet") {
                lastExpiryPromptAt = Date().timeIntervalSinceReferenceDate
                UserDefaults.standard.removeObject(forKey: "hasShownExpirySheet")
            }
            // First run: guided permissions onboarding, then the trial welcome.
            // Both are suppressed in screenshot mode so marketing captures aren't
            // blocked. Onboarding's onComplete chains into the trial welcome.
            guard AppRuntime.screenshotVariant == nil else { return }
            if !hasCompletedOnboarding {
                // Existing users updating from a prior version already granted the
                // required permission — skip the permission prompts, but still
                // show the one-time interactive controller intro. Accessibility
                // alone qualifies: Input Monitoring is optional (GCController
                // pads don't need it), so its absence shouldn't re-trigger the
                // full wizard for an established install.
                if SystemPermission.accessibilityGranted {
                    hasCompletedOnboarding = true
                    onboardingStartStep = .controllerTest
                    showingOnboarding = true
                } else {
                    onboardingStartStep = .welcome
                    showingOnboarding = true
                }
            } else if !hasSeenControllerIntro {
                // Finished the old permissions-only wizard in a prior version but
                // never saw the interactive intro — show it once, on its own.
                onboardingStartStep = .controllerTest
                showingOnboarding = true
            } else if !hasShownTrialWelcome {
                showingWelcome = true
            }
        }
        // Re-present the wizard from Settings ▸ Permissions ▸ "Set Up Permissions…".
        // This is the permissions path — open at the start, not wherever a prior
        // controller-intro left the start step.
        .onReceive(NotificationCenter.default.publisher(for: .reopenPermissionsOnboarding)) { _ in
            onboardingStartStep = .welcome
            showingOnboarding = true
        }
		// Menu-bar Settings/Buy/Enter License → settings sheet.
		.onReceive(NotificationCenter.default.publisher(for: .openSettingsSheet)) { _ in
			SettingsUIRequest.consumePending()
            showingSettingsSheet = true
        }
        .onAppear {
			// The menu bar may have requested settings while this window
            // was still opening — the notification fires before we subscribe.
			if SettingsUIRequest.consumePending() {
                showingSettingsSheet = true
            }
            if let surface = LicenseUIRequest.consumePending() {
                presentLicensePrompt(surface: surface)
            }
        }
        // Trial expiry is the peak-intent moment: surface the license sheet on
        // the transition, whether it happens live (hourly refresh while the
        // window is open) or is discovered at the next window open — then at
        // most weekly thereafter, so late deciders get re-asked without the
        // sheet becoming wallpaper. First-run users are excluded — the
        // onboarding → trial-welcome chain already shows the same sheet with
        // the expired headline. An open Settings sheet also blocks the auto
        // prompt: its license section is already showing, and yanking it
        // closed would discard a half-typed license key.
        .onReceive(license.$status) { status in
            guard case .expired = status,
                  hasShownTrialWelcome,
                  !showingWelcome, !showingOnboarding, !showingSettingsSheet,
                  AppRuntime.screenshotVariant == nil
            else { return }
            let now = Date().timeIntervalSinceReferenceDate
            // Heal a stamp written under a forward-jumped clock — otherwise
            // the negative delta mutes the auto-prompt until real time
            // catches up to the stamp plus a week.
            if lastExpiryPromptAt > now { lastExpiryPromptAt = 0 }
            guard now - lastExpiryPromptAt >= Self.expiryPromptRepeatInterval else { return }
            presentLicensePrompt(surface: "expired_sheet")
        }
        // Menu-bar expired row / trial-notification click → license sheet.
        .onReceive(NotificationCenter.default.publisher(for: .openLicensePrompt)) { _ in
            if let surface = LicenseUIRequest.consumePending() {
                presentLicensePrompt(surface: surface)
            }
        }
        // Start the review-request clock the moment the app becomes licensed, so
        // the 7-day wait is anchored to activation rather than the next relaunch.
        .onReceive(license.$status) { status in
            guard case .licensed = status, AppRuntime.screenshotVariant == nil else { return }
            ReviewRequestManager.shared.recordLicensedSightingIfNeeded()
        }
        // One-time review nudge for established licensed users. Evaluated on
        // window open (no timer), and only when no first-run/expiry sheet is
        // contending — those take precedence over the ask.
        .onAppear {
            guard AppRuntime.screenshotVariant == nil,
                  license.isLicensed,
                  !showingOnboarding, !showingWelcome, !showingReviewRequest else { return }
            if ReviewRequestManager.shared.evaluateForLicensedLaunch() {
                ReviewRequestManager.shared.markShown()
                showingReviewRequest = true
            }
        }
        // Returning from System Settings re-activates the window; refresh so the
        // revoked-permission banner clears (and grant hooks fire) without a relaunch.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.refresh()
        }
        // Drive the stream overlay panel from the (now observable) flag, so the
        // toggle and the panel stay in lockstep no matter what flipped the flag.
        .onChange(of: streamOverlayEnabled) { _, isOn in
            if isOn {
                StreamOverlayManager.shared.show(
                    controllerService: controllerService,
					inputLogService: inputLogService,
					profileManager: profileManager
                )
            } else {
                StreamOverlayManager.shared.hide()
            }
        }
        .onChange(of: hiddenSectionTags) { _, _ in
            selectFirstVisibleTabIfNeeded()
        }
		.onChange(of: profileManager.editingProfileID) { _, _ in
			selectedLayerId = nil
			selectedButton = nil
			swapFirstButton = nil
			isSwapMode = false
			physicalCapture.cancel()
		}
		.onChange(of: showingSettingsSheet) { _, isShowing in
			if !isShowing { scheduleConfigurationOverviewIntroduction() }
		}
		.onChange(of: showingCommandPalette) { _, isShowing in
			if !isShowing { scheduleConfigurationOverviewIntroduction() }
		}
		.onChange(of: showingReviewRequest) { _, isShowing in
			if !isShowing { scheduleConfigurationOverviewIntroduction() }
		}
		.onChange(of: controllerPresentationState) { _, _ in
			selectFirstVisibleTabIfNeeded()
		}
        .onDisappear {
            if let monitor = scrollKeyMonitor {
                NSEvent.removeMonitor(monitor)
                scrollKeyMonitor = nil
            }
        }
    }

    // MARK: - Permission Banner

    /// Inline warning shown when the user has finished onboarding but
    /// Accessibility is no longer granted (commonly after a macOS update
    /// invalidates the TCC entry). Without Accessibility the app is inert, so we
    /// surface a one-tap path back into the setup wizard. Hidden during
    /// onboarding/screenshots and once accessibility is healthy.
    @ViewBuilder
    private var permissionBanner: some View {
        if hasCompletedOnboarding,
           !showingOnboarding,
           AppRuntime.screenshotVariant == nil,
           !permissions.accessibilityGranted {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Accessibility permission is off")
                        .font(.callout.weight(.semibold))
                    Text("ControllerKeys can't control the mouse or keyboard until you turn it back on.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Fix") { showingOnboarding = true }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.orange.opacity(0.12))
            .overlay(alignment: .bottom) { Divider() }
            .zIndex(1)
        }
    }

    // MARK: - Tab Navigation

	/// Tab definitions for the custom tab bar.
	private var customTabs: [CustomTabItem] {
		let hiddenSections = MainWindowSection.hiddenSections(from: hiddenSectionTags)
		let presentationState = controllerPresentationState
		var sections = MainWindowSection.visibleSections(
			hiddenSections: hiddenSections,
			isPlayStation: presentationState.isPlayStation,
			isDualSense: presentationState.isDualSense,
			isSteamController: presentationState.isSteamController,
			isAppleTVRemote: presentationState.isAppleTVRemote,
			hasMotion: presentationState.hasMotion
		)
		if let temporarilyRevealedSection,
		   selectedTab == temporarilyRevealedSection.rawValue,
		   !sections.contains(temporarilyRevealedSection) {
			sections.append(temporarilyRevealedSection)
			sections.sort { lhs, rhs in
				(MainWindowSection.displayOrder.firstIndex(of: lhs) ?? .max)
					< (MainWindowSection.displayOrder.firstIndex(of: rhs) ?? .max)
			}
		}
		return sections.map(\.tabItem)
	}

    /// Ordered list of visible tab tags matching the TabView order.
    private var orderedTabTags: [Int] {
        customTabs.map(\.tag)
    }

    private func switchTab(direction: Int) {
        let tags = orderedTabTags
        guard let currentIndex = tags.firstIndex(of: selectedTab) else {
            selectFirstVisibleTabIfNeeded()
            return
        }
        let nextIndex = (currentIndex + direction + tags.count) % tags.count
        selectedTab = tags[nextIndex]
    }

    private func selectFirstVisibleTabIfNeeded() {
        let tabs = customTabs
        guard !tabs.contains(where: { $0.tag == selectedTab }),
              let firstVisibleTag = tabs.first?.tag else {
            return
        }
        selectedTab = firstVisibleTag
    }

    // MARK: - Command Palette (⌘K)

    /// Jump-targets for the ⌘K palette: every visible section, every mapped
    /// button (plus the always-present core buttons), and Settings. Built fresh
    /// each time the palette opens so it reflects the current controller and the
    /// active profile's bindings.
    private var paletteDestinations: [CommandPaletteDestination] {
        CommandPaletteDestinationProvider.destinations(
            visibleTabs: customTabs,
			mappings: profileManager.editingProfile?.buttonMappings ?? [:],
            descriptor: controllerVisualDescriptor
        )
    }

    /// Performs the navigation for a palette selection. Section switches happen
    /// immediately; anything that opens another sheet is deferred briefly so the
    /// palette sheet has finished dismissing first (avoids the sheet-contention
    /// described on `isolatedSheet`).
    private func applyPaletteNavigation(_ destination: CommandPaletteDestination) {
        switch destination.target {
        case .section(let tag):
            withAnimation(.easeInOut(duration: 0.16)) { selectedTab = tag }
		case .button(let button):
			// Palette button destinations are currently built from Base
			// mappings, so make the editing scope explicit instead of reusing
			// whichever layer happened to be selected before the search.
			selectedLayerId = nil
            selectedTab = MainWindowSection.buttons.rawValue
			let profileID = profileManager.editingProfileID
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
				guard profileManager.editingProfileID == profileID else { return }
                configuringButton = button
            }
        case .settings:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                showingSettingsSheet = true
            }
        }
    }

    /// Routes Overview rows back into the existing canonical editors. The
    /// overview is intentionally read-only; editing logic remains single-source.
	private func applyOverviewNavigation(_ target: ConfigurationOverviewTarget) {
		let profileID = profileManager.editingProfileID
		switch target {
		case .button(let button, let layerId):
			selectOverviewSection(.buttons)
			DispatchQueue.main.async {
				guard profileManager.editingProfileID == profileID else { return }
				selectedLayerId = layerId
				configuringButton = button
			}
		case .chord(let id):
			if let chord = profileManager.editingProfile?.chordMappings.first(where: { $0.id == id }) {
				editingChord = chord
			}
		case .sequence(let id):
			if let sequence = profileManager.editingProfile?.sequenceMappings.first(where: { $0.id == id }) {
				editingSequence = sequence
			}
		case .gesture(let gestureType):
			editingGestureType = gestureType
		case .layer(let id):
			selectOverviewSection(.buttons)
			DispatchQueue.main.async {
				guard profileManager.editingProfileID == profileID else { return }
				editingLayerId = id
			}
		case .layerLED(let layerId):
			guard let profileId = profileManager.editingProfile?.id else { return }
			layerLEDSettingsSelection = LayerConfigurationSelection(
				profileId: profileId,
				layerId: layerId
			)
		case .layerLinkedApps(let profileId, let layerId):
			layerLinkedAppsSelection = LayerConfigurationSelection(
				profileId: profileId,
				layerId: layerId
			)
		case .wheel(let layerId):
			selectedLayerId = layerId
			selectOverviewSection(.wheel)
		case .joysticks(let layerId, let side):
			selectedLayerId = layerId
			joystickNavigationSide = side
			selectOverviewSection(.joysticks)
		case .linkedApps(let profileId):
			profileForLinkedApps = profileManager.profiles.first { $0.id == profileId }
		case .linkedControllers(let profileId):
			profileForLinkedControllers = profileManager.profiles.first { $0.id == profileId }
		case .section(let tag):
			guard let section = MainWindowSection(rawValue: tag) else { return }
			selectOverviewSection(section)
		}
	}

	private func selectOverviewSection(_ section: MainWindowSection) {
		if !customTabs.contains(where: { $0.tag == section.rawValue }) {
			temporarilyRevealedSection = section
		}
		withAnimation(.easeInOut(duration: 0.16)) {
			selectedTab = section.rawValue
		}
	}

	/// Minimum spacing between *automatic* presentations of the expired sheet.
	private static let expiryPromptRepeatInterval: TimeInterval = 7 * 86_400

	/// Shows the trial/license sheet for a purchase-intent surface. `surface`
	/// flows into paywall/checkout telemetry so each entry point's conversion
	/// is separately measurable.
	///
	/// The guards keep this from contending with the quasi-modal first-run
	/// sheets, showing a paywall to a licensed user (stale notification click),
	/// or clobbering an open Settings session — Settings has its own license
	/// section, and closing it would discard a half-typed license key.
	private func presentLicensePrompt(surface: String) {
		guard !license.isLicensed,
		      !showingOnboarding,
		      !showingWelcome,
		      !showingSettingsSheet,
		      AppRuntime.screenshotVariant == nil
		else { return }
		welcomeSurface = surface
		welcomeIsPurchaseIntent = true
		stampExpiryPromptClockIfExpired()
		showingWelcome = true
	}

	/// Stamps the weekly auto-prompt clock — only for expired-state
	/// presentations, so a pre-expiry prompt (last-day notification click)
	/// can't suppress the guaranteed at-expiry presentation.
	private func stampExpiryPromptClockIfExpired() {
		if case .expired = license.status {
			lastExpiryPromptAt = Date().timeIntervalSinceReferenceDate
		}
	}

	private func scheduleConfigurationOverviewIntroduction() {
		DispatchQueue.main.async {
			guard ConfigurationOverviewIntroductionPolicy.shouldIntroduce(
				isRunningTests: AppRuntime.isRunningTests,
				isScreenshotCapture: AppRuntime.screenshotVariant != nil,
				hasSeenOverview: hasSeenConfigurationOverview,
				hasCompletedOnboarding: hasCompletedOnboarding,
				hasSeenControllerIntro: hasSeenControllerIntro,
				hasShownTrialWelcome: hasShownTrialWelcome,
				isShowingOnboarding: showingOnboarding,
				isShowingWelcome: showingWelcome,
				hasOtherBlockingPresentation: showingSettingsSheet
					|| showingCommandPalette
					|| showingReviewRequest
					|| profileForLinkedApps != nil
					|| profileForLinkedControllers != nil
					|| layerLinkedAppsSelection != nil
					|| layerLEDSettingsSelection != nil
			) else { return }
			selectedTab = MainWindowSection.overview.rawValue
			hasSeenConfigurationOverview = true
		}
	}

    // MARK: - Scroll Key Navigation (Home/End/PageUp/PageDown)

    private func installScrollKeyMonitor() {
        scrollKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Don't intercept when text is being edited or keys are being captured
            if let firstResponder = NSApp.keyWindow?.firstResponder,
               firstResponder is NSTextView || firstResponder is KeyCaptureNSView {
                return event
            }

            switch event.keyCode {
            case KeyCodeMapping.home:
                Self.scrollToEdge(top: true)
                return nil
            case KeyCodeMapping.end:
                Self.scrollToEdge(top: false)
                return nil
            case KeyCodeMapping.pageUp:
                Self.scrollByPage(up: true)
                return nil
            case KeyCodeMapping.pageDown:
                Self.scrollByPage(up: false)
                return nil
            default:
                return event
            }
        }
    }

    private static func scrollToEdge(top: Bool) {
        guard let scrollView = findMainScrollView() else { return }
        let clipView = scrollView.contentView

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.allowsImplicitAnimation = true
            if top {
                clipView.scroll(to: .zero)
            } else {
                let maxY = max(0, (scrollView.documentView?.frame.height ?? 0) - clipView.bounds.height)
                clipView.scroll(to: NSPoint(x: clipView.bounds.origin.x, y: maxY))
            }
            scrollView.reflectScrolledClipView(clipView)
        }
    }

    private static func scrollByPage(up: Bool) {
        guard let scrollView = findMainScrollView() else { return }
        let clipView = scrollView.contentView
        let pageHeight = clipView.bounds.height * 0.9

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            context.allowsImplicitAnimation = true
            var newOrigin = clipView.bounds.origin
            if up {
                newOrigin.y = max(0, newOrigin.y - pageHeight)
            } else {
                let maxY = max(0, (scrollView.documentView?.frame.height ?? 0) - clipView.bounds.height)
                newOrigin.y = min(maxY, newOrigin.y + pageHeight)
            }
            clipView.scroll(to: newOrigin)
            scrollView.reflectScrolledClipView(clipView)
        }
    }

    /// Finds the largest visible, scrollable NSScrollView in the key window.
    private static func findMainScrollView() -> NSScrollView? {
        guard let contentView = NSApp.keyWindow?.contentView else { return nil }
        var best: NSScrollView?
        var bestArea: CGFloat = 0

        func search(_ view: NSView) {
            if let sv = view as? NSScrollView,
               !sv.isHidden,
               sv.visibleRect.width > 100, sv.visibleRect.height > 100,
               let docView = sv.documentView,
               docView.frame.height > sv.contentView.bounds.height + 1 {
                let area = sv.visibleRect.width * sv.visibleRect.height
                if area > bestArea {
                    best = sv
                    bestArea = area
                }
            }
            for child in view.subviews {
                search(child)
            }
        }

        search(contentView)
        return best
    }
}

// MARK: - Isolated Sheet Hosting

extension View {
    /// Presents a sheet on a dedicated background host view rather than on the
    /// view this is called on.
    ///
    /// SwiftUI allows only ONE sheet presentation per view. When several
    /// `.sheet` modifiers are chained on the same view, their presentation
    /// states contend: triggering one sheet while another on that host is
    /// still finishing its dismiss transition causes the new present request
    /// to be silently dropped, and the trigger binding stays set — so tapping
    /// the control again is a no-op and the sheet appears "stuck". Hosting
    /// each sheet on its own `Color.clear` background view removes the
    /// contention so every present request is honored.
    func isolatedSheet<Content: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        background(Color.clear.sheet(isPresented: isPresented, content: content))
    }

    /// Item-driven variant of `isolatedSheet(isPresented:content:)`.
    func isolatedSheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        background(Color.clear.sheet(item: item, content: content))
    }
}

// MARK: - Mapping Active Toggle

struct MappingActiveToggle: View {
    @Binding var isEnabled: Bool
    @ObservedObject private var license = LicenseManager.shared
    /// Called when the user taps the toggle while the trial has expired —
    /// opens the license UI instead of toggling.
    var onLockedTap: () -> Void = {}
    @State private var isHovered = false

    private var locked: Bool { !license.isActive }

    private var iconName: String {
        if locked { return "lock.fill" }
        return isEnabled ? "bolt.fill" : "bolt.slash.fill"
    }

    private var label: String {
        if locked { return String(localized: "Trial ended") }
        return isEnabled
            ? String(localized: "Mapping On")
            : String(localized: "Mapping Off")
    }

    // White on a filled capsule reads clearly against the glass toolbar —
    // unlike the old accent-text-on-gray, which was low contrast. Colors are
    // pulled out as properties so the view body stays type-checkable.
    private var fillColor: Color {
        if locked {
            return Color.orange.opacity(isHovered ? 1.0 : 0.9)
        }
        if isEnabled {
            return Color.green.opacity(isHovered ? 1.0 : 0.9)
        }
        return Color.white.opacity(isHovered ? 0.16 : 0.1)
    }

    private var strokeColor: Color {
        if locked { return Color.white.opacity(0.3) }
        return Color.white.opacity(isEnabled ? 0.3 : 0.14)
    }

    private var textColor: Color {
        if locked { return Color.white }
        return isEnabled ? Color.white : Color.white.opacity(0.55)
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName)
                .font(.system(size: 10, weight: .bold))
            Text(label)
                .font(.caption.bold())
        }
        .foregroundStyle(textColor)
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background(Capsule(style: .continuous).fill(fillColor))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(strokeColor, lineWidth: 1)
        )
        .contentShape(Capsule(style: .continuous))
        .onTapGesture {
            if locked {
                onLockedTap()
            } else {
                isEnabled.toggle()
            }
        }
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
        .help(locked ? String(localized: "Your free trial has ended — click to enter a license") : "")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(locked ? String(localized: "Trial ended") : String(localized: "Mapping"))
        .accessibilityValue(
            locked
                ? String(localized: "Locked")
                : (isEnabled ? String(localized: "Active") : String(localized: "Disabled"))
        )
        .accessibilityAddTraits(.isToggle)
    }
}

// MARK: - Legend Item

struct LegendItem: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .shadow(color: color.opacity(0.5), radius: 2)
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - Glass Aesthetic Components

enum WindowBackgroundDefaults {
    static let opacityKey = "windowBackgroundOpacity"
    static let defaultOpacity: Double = 0.6
}

/// A view that wraps NSVisualEffectView for SwiftUI
struct GlassVisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = .active
        return visualEffectView
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// A standardized glass tile background for cards and rows
struct GlassCardBackground: View {
    var isActive: Bool = false
    var isHovered: Bool = false
    var isMuted: Bool = false
    var cornerRadius: CGFloat = 10
    /// Cards whose text uses semantic colors (`.primary`, `.secondary`) turn
    /// light in Light Mode; dark text on the dark card was unreadable. Cards
    /// with hard-coded white text keep the default dark look.
    var adaptsToLightMode = false

    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { adaptsToLightMode && colorScheme == .light }

    var body: some View {
        ZStack {
            if isActive {
                Color.accentColor.opacity(0.2)
            } else if isHovered {
                Color.accentColor.opacity(0.08)
            } else if isMuted {
                Color.black.opacity(isLight ? 0.035 : 0.16)
            } else if isLight {
                Color.white.opacity(0.75)
            } else {
                Color.black.opacity(0.4)
            }

            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(borderColor, lineWidth: isActive ? 1.5 : 1)
        }
        .cornerRadius(cornerRadius)
        .shadow(
            color: isActive ? Color.accentColor.opacity(0.3) : Color.black.opacity(isMuted ? 0.08 : 0.2),
            radius: isActive ? 8 : (isMuted ? 1 : 4)
        )
    }

    private var borderColor: Color {
        if isActive { return Color.accentColor.opacity(0.8) }
        let edge = isLight ? Color.black : Color.white
        if isHovered { return edge.opacity(isLight ? 0.2 : 0.3) }
        if isMuted { return edge.opacity(isLight ? 0.08 : 0.06) }
        return edge.opacity(isLight ? 0.12 : 0.1)
    }
}

// MARK: - UUID Identifiable Extension

extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}

#Preview {
    let controllerService = ControllerService()
    let profileManager = ProfileManager()
    let appMonitor = AppMonitor()
    let inputLogService = InputLogService()
    let ouraRingInputService = OuraRingInputService(
		controllerService: controllerService,
		profileManager: profileManager
    )
    let mappingEngine = MappingEngine(
        controllerService: controllerService,
        profileManager: profileManager,
        appMonitor: appMonitor,
        inputLogService: inputLogService
    )

    return ContentView()
        .environmentObject(controllerService)
        .environmentObject(profileManager)
        .environmentObject(appMonitor)
        .environmentObject(mappingEngine)
        .environmentObject(inputLogService)
		.environmentObject(ouraRingInputService)
}

// MARK: - Main Window Sections

enum MainWindowSection: Int, CaseIterable, Identifiable {
    case overview = 16
    case buttons = 0
    case chords = 1
    case joysticks = 2
    case keyboard = 3
    case touchpad = 4
    case leds = 5
    case microphone = 6
    case macros = 7
    case stats = 8
    case sequences = 9
    case scripts = 10
    case gestures = 11
    case wheel = 12
    case history = 13
    case input = 14
	case ring = 15
	case triggers = 17
	case wiimote = 18
	case mouse = 19

    static let hiddenDefaultsKey = "hiddenMainWindowSectionTags"

    static let displayOrder: [MainWindowSection] = [
		.overview,
        .buttons,
        .chords,
        .sequences,
        .gestures,
        .macros,
        .scripts,
        .wheel,
        .input,
		.ring,
		.wiimote,
		.mouse,
        .joysticks,
		.triggers,
        .touchpad,
        .leds,
        .microphone,
        .keyboard,
        .stats,
        .history
    ]

    var id: Int { rawValue }

    var label: String {
        switch self {
		case .overview: return "Overview"
        case .buttons: return "Buttons"
        case .chords: return "Chords"
        case .joysticks: return "Joysticks"
		case .triggers: return "Triggers"
        case .keyboard: return "Keyboard"
        case .touchpad: return "Touchpad"
        case .leds: return "LEDs"
        case .microphone: return "Microphone"
        case .macros: return "Macros"
        case .stats: return "Stats"
        case .sequences: return "Sequences"
        case .scripts: return "Scripts"
        case .gestures: return "Gestures"
        case .wheel: return "Wheel"
        case .history: return "History"
        case .input: return "Input"
		case .ring: return "Ring"
		case .wiimote: return "Wii Remote"
		case .mouse: return "Mouse"
        }
    }

    var isGlobal: Bool {
        switch self {
        case .keyboard, .stats, .history:
            return true
        default:
            return false
        }
    }

    var navGroup: MainWindowNavGroup {
        switch self {
		case .overview, .buttons, .chords, .sequences, .gestures:
            return .map
        case .macros, .scripts, .wheel, .keyboard:
            return .automate
		case .input, .ring, .wiimote, .mouse, .joysticks, .triggers, .touchpad, .leds, .microphone:
            return .hardware
        case .stats, .history:
            return .activity
        }
    }

    var systemImage: String {
        switch self {
		case .overview: return "list.bullet.rectangle"
        case .buttons: return "gamecontroller.fill"
        case .chords: return "link"
        case .sequences: return "point.3.connected.trianglepath.dotted"
        case .gestures: return "gyroscope"
        case .macros: return "play.rectangle.on.rectangle"
        case .scripts: return "curlybraces"
        case .wheel: return "circle.grid.cross"
        case .input: return "speedometer"
		case .ring: return "circle.dashed"
		case .wiimote: return "av.remote"
		case .mouse: return "computermouse"
        case .keyboard: return "keyboard"
        case .joysticks: return "circle.circle"
		case .triggers: return "slider.horizontal.3"
        case .touchpad: return "rectangle.and.hand.point.up.left"
        case .leds: return "lightbulb.fill"
        case .microphone: return "mic.fill"
        case .stats: return "chart.bar.xaxis"
        case .history: return "clock.arrow.circlepath"
        }
    }

    /// Extra search terms for the ⌘K palette so a section is findable by what it
    /// does, not just its label (e.g. "javascript" → Scripts, "latency" → Input).
    var searchKeywords: [String] {
        switch self {
		case .overview: return ["configuration", "summary", "all mappings", "bindings", "layers"]
        case .buttons: return ["mappings", "bindings", "keys", "remap"]
        case .chords: return ["combo", "combination", "simultaneous"]
        case .sequences: return ["combo", "order", "series", "fighting"]
        case .gestures: return ["motion", "gyro", "tilt", "aim"]
        case .macros: return ["automation", "record", "replay", "sequence"]
        case .scripts: return ["javascript", "js", "code", "automation", "engine"]
        case .wheel: return ["radial", "menu", "command", "pie"]
        case .input: return ["latency", "realtime", "timing", "mode"]
		case .ring: return ["oura", "motion", "tilt", "tap", "flick", "bluetooth", "pairing", "calibration", "recenter"]
		case .wiimote: return ["wii", "wiimote", "nintendo", "pairing", "sync", "tilt", "ir", "pointer", "sensor bar", "sensitivity"]
		case .mouse: return ["mx master", "logitech", "dpi", "scroll", "wheel", "reverse", "thumb wheel", "smartshift", "sensitivity"]
        case .joysticks: return ["sticks", "deadzone", "sensitivity", "curve", "analog"]
		case .triggers: return ["MIDI", "CC", "pressure", "continuous", "analog", "music"]
        case .touchpad: return ["trackpad", "gyro", "regions", "quadrants", "pad"]
        case .leds: return ["lightbar", "color", "lighting", "rgb"]
        case .microphone: return ["mic", "mute", "audio"]
        case .keyboard: return ["on-screen", "osk", "swipe", "typing"]
        case .stats: return ["usage", "wrapped", "analytics", "metrics"]
        case .history: return ["snapshots", "undo", "versions", "restore"]
        }
    }

    var tabItem: CustomTabItem {
        CustomTabItem(
            tag: rawValue,
            label: label,
            group: navGroup,
            systemImage: systemImage,
            isGlobal: isGlobal
        )
    }

    func isAvailable(
        isPlayStation: Bool,
        isDualSense: Bool,
        isSteamController: Bool,
		isAppleTVRemote: Bool,
        hasMotion: Bool
    ) -> Bool {
        switch self {
        case .touchpad:
			return isPlayStation || isSteamController || isAppleTVRemote
        case .leds:
            return isPlayStation
        case .gestures:
            return hasMotion
        case .microphone:
            return isDualSense
        default:
            return true
        }
    }

    static func hiddenSections(from rawValue: String) -> Set<MainWindowSection> {
        Set(rawValue
            .split(separator: ",")
            .compactMap { Int(String($0).trimmingCharacters(in: .whitespacesAndNewlines)) }
            .compactMap(MainWindowSection.init(rawValue:))
        )
    }

    static func encodedHiddenSections(_ sections: Set<MainWindowSection>) -> String {
        sections
            .map(\.rawValue)
            .sorted()
            .map { String($0) }
            .joined(separator: ",")
    }

    static func visibleSections(
        hiddenSections: Set<MainWindowSection>,
        isPlayStation: Bool,
        isDualSense: Bool,
        isSteamController: Bool,
		isAppleTVRemote: Bool,
        hasMotion: Bool
    ) -> [MainWindowSection] {
        displayOrder.filter { section in
            section.isAvailable(
                isPlayStation: isPlayStation,
                isDualSense: isDualSense,
                isSteamController: isSteamController,
				isAppleTVRemote: isAppleTVRemote,
                hasMotion: hasMotion
            )
                && !hiddenSections.contains(section)
        }
    }
}

// MARK: - Custom Tab Bar

enum MainWindowNavGroup: String, CaseIterable, Identifiable {
    case map = "Map"
    case automate = "Automate"
    case hardware = "Hardware"
    case activity = "Activity"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .map: return "slider.horizontal.3"
        case .automate: return "bolt.fill"
        case .hardware: return "switch.2"
        case .activity: return "waveform.path.ecg"
        }
    }
}

struct CustomTabItem: Identifiable {
    let tag: Int
    let label: String
    let group: MainWindowNavGroup
    let systemImage: String
    var isGlobal: Bool = false
    var id: Int { tag }
}

struct CustomTabBar: View {
    @Binding var selectedTab: Int
    let tabs: [CustomTabItem]

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                ForEach(availableGroups) { group in
                    groupButton(group)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                ForEach(tabsForActiveGroup) { tab in
                    tabButton(tab)
                }
                Spacer(minLength: 0)
            }
            .padding(3)
            .background(Color.black.opacity(0.22))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .background(Color.black.opacity(0.08))
    }

    private var activeGroup: MainWindowNavGroup? {
        tabs.first(where: { $0.tag == selectedTab })?.group ?? tabs.first?.group
    }

    private var availableGroups: [MainWindowNavGroup] {
        MainWindowNavGroup.allCases.filter { group in
            tabs.contains { $0.group == group }
        }
    }

    private var tabsForActiveGroup: [CustomTabItem] {
        guard let activeGroup else { return [] }
        return tabs.filter { $0.group == activeGroup }
    }

    @ViewBuilder
    private func groupButton(_ group: MainWindowNavGroup) -> some View {
        let isSelected = activeGroup == group
        let count = tabs.filter { $0.group == group }.count

        Button {
            guard let firstTab = tabs.first(where: { $0.group == group }) else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                selectedTab = firstTab.tag
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: group.systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 15)
				Text(LocalizedStringKey(group.rawValue))
                    .font(.system(size: 12, weight: .semibold))
                Text("\(count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(isSelected ? .white.opacity(0.85) : .white.opacity(0.45))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.white.opacity(isSelected ? 0.16 : 0.08))
                    .clipShape(Capsule())
            }
            .foregroundColor(isSelected ? .white : .white.opacity(0.54))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.11) : Color.clear)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? Color.white.opacity(0.12) : Color.clear, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func tabButton(_ tab: CustomTabItem) -> some View {
        let isSelected = selectedTab == tab.tag

        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedTab = tab.tag
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 14)
				Text(LocalizedStringKey(tab.label))
            }
                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? .white : .white.opacity(0.5))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Group {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.accentColor.opacity(tab.isGlobal ? 0.28 : 0.62))
                        }
                    }
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
