import SwiftUI

// MARK: - Chord Mapping Sheet

struct ChordMappingSheet: View, MappingControllerTypeProviding {
    @EnvironmentObject var profileManager: ProfileManager
    @EnvironmentObject var controllerService: ControllerService
	@EnvironmentObject var mappingEngine: MappingEngine
	@StateObject private var physicalCapture = PhysicalInputCaptureSession()
    @Environment(\.dismiss) private var dismiss
	@State private var editorScope = MappingEditorScope()

    var editingChord: ChordMapping?

    private var joystickSettings: JoystickSettings {
		profileManager.editingProfile?.joystickSettings ?? .default
    }

    private var leftJoystickDirectionButtons: [ControllerButton] {
        joystickSettings.chordSequenceJoystickDirectionButtons(side: .left)
    }

    private var rightJoystickDirectionButtons: [ControllerButton] {
        joystickSettings.chordSequenceJoystickDirectionButtons(side: .right)
    }

    @State private var selectedButtons: Set<ControllerButton> = []
    @State private var keyCode: CGKeyCode?
    @State private var modifiers = ModifierFlags()
    @State private var hint: String = ""
    @State private var hapticStyle: HapticStyle?
    @State private var showingKeyboard = false

    // Macro/Script support
    @State private var mappingType: MappingType = .singleKey
    @State private var selectedMacroId: UUID?
    @State private var selectedScriptId: UUID?
    @State private var midiControlChange = MIDIControlChange()

    // System command support
    @State private var systemCommandCategory: SystemCommandCategory = .shell
	@State private var profileCommand = ProfileCommandSelection()
    @State private var appBundleIdentifier: String = ""
    @State private var appNewWindow: Bool = false
	@State private var shortcutName = ""
    @State private var shellCommandText: String = ""
    @State private var shellRunInTerminal: Bool = true
    @State private var linkURL: String = ""
	@State private var ouraRingCommandOption: OuraRingSystemCommandOption = .centerRing
    @State private var webhookURL: String = ""
    @State private var webhookMethod: HTTPMethod = .POST
    @State private var webhookBody: String = ""
    @State private var webhookHeaders: [String: String] = [:]
    @State private var newWebhookHeaderKey: String = ""
    @State private var newWebhookHeaderValue: String = ""
    @State private var webhookShowNotification: Bool = false
    @State private var webhookMaxRetries: Int = 0
    @State private var webhookRetryDelay: Double = 1.0
    @State private var webhookOnSuccessCommand: String = ""
    @State private var webhookOnErrorCommand: String = ""
    @State private var webhookTimeout: Double = 10
    @State private var obsWebSocketURL: String = "ws://127.0.0.1:4455"
    @State private var obsWebSocketPassword: String = ""
    @State private var obsRequestType: String = ""
    @State private var obsRequestData: String = ""
    @State private var showingAppPicker = false
    @State private var showingBookmarkPicker = false
    @State private var showingMacroCreation = false
    @State private var showingScriptCreation = false

    enum MappingType: Int {
        case singleKey = 0
        case macro = 1
        case systemCommand = 2
        case script = 3
		case midiControlChange = 4
    }

    private var isEditing: Bool { editingChord != nil }

    /// Whether the current button combination already exists as a chord (excluding the one being edited)
    private var chordAlreadyExists: Bool {
        guard selectedButtons.count >= 2,
			  let profile = profileManager.editingProfile else { return false }
        return profile.chordMappings.contains { chord in
            chord.buttons == selectedButtons && chord.id != editingChord?.id
        }
    }

    /// Mapping of buttons that would create a duplicate chord to the chord they conflict with
    private var buttonConflicts: [ControllerButton: ChordMapping] {
		guard let profile = profileManager.editingProfile else { return [:] }
        return ChordMapping.conflictedButtonsWithChords(
            selectedButtons: selectedButtons,
            existingChords: profile.chordMappings,
            editingChordId: editingChord?.id
        )
    }

    private var canSave: Bool {
		selectedButtons.count >= 2 && !chordAlreadyExists &&
        (mappingType != .singleKey || keyCode != nil || modifiers.hasAny) &&
        (mappingType != .macro || selectedMacroId != nil) &&
        (mappingType != .script || selectedScriptId != nil) &&
        (mappingType != .systemCommand || buildChordSystemCommand() != nil)
    }

    private func saveChord() {
		guard editorScope.canSave(to: profileManager.editingProfileID) else { return }
        guard canSave else { return }

        let hintValue = hint.isEmpty ? nil : hint
        let finalKeyCode = mappingType == .singleKey ? keyCode : nil
        let finalModifiers = mappingType == .singleKey ? modifiers : ModifierFlags()
        let finalMacroId = mappingType == .macro ? selectedMacroId : nil
        let finalScriptId = mappingType == .script ? selectedScriptId : nil
        let finalSystemCommand: SystemCommand? = mappingType == .systemCommand ? buildChordSystemCommand() : nil
		let finalMIDIControlChange = mappingType == .midiControlChange ? midiControlChange : nil

        if let existingChord = editingChord {
            var updatedChord = existingChord
            updatedChord.buttons = selectedButtons
            updatedChord.keyCode = finalKeyCode
            updatedChord.modifiers = finalModifiers
            updatedChord.macroId = finalMacroId
            updatedChord.scriptId = finalScriptId
            updatedChord.systemCommand = finalSystemCommand
			updatedChord.midiControlChange = finalMIDIControlChange
            updatedChord.hint = hintValue
            updatedChord.hapticStyle = hapticStyle
			profileManager.updateChord(updatedChord, in: profileManager.editingProfile)
        } else {
            let chord = ChordMapping(
                buttons: selectedButtons,
                keyCode: finalKeyCode,
                modifiers: finalModifiers,
                macroId: finalMacroId,
                scriptId: finalScriptId,
                systemCommand: finalSystemCommand,
				midiControlChange: finalMIDIControlChange,
                hint: hintValue,
                hapticStyle: hapticStyle
            )
			profileManager.addChord(chord, in: profileManager.editingProfile)
        }
        dismiss()
    }

	var body: some View {
		let presentationState = controllerPresentationState

		ScrollView {
            VStack(spacing: 20) {
                Text(isEditing ? "Edit Chord" : "Add Chord")
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                Text("Select buttons (2 or more):")
                    .font(.subheadline)

				PhysicalInputCaptureBar(session: physicalCapture, mode: .chord)
				if chordAlreadyExists {
					Text("This chord already has a mapping. Edit it from the chord list or capture a different combination.")
						.font(.caption).foregroundStyle(.orange)
				}

				if presentationState.usesCompactMappingButtonGrid {
					DeviceMappingButtonGrid(descriptor: presentationState, joystickSettings: joystickSettings) { button in
						toggleButton(button, presentationState: presentationState)
					}
				} else {
                // Visual Controller Layout
                VStack(spacing: 10) {
						// Top Row: Triggers & Bumpers
							if !presentationState.isAppleTVRemote {
								HStack(spacing: 120) {
									VStack(spacing: 8) {
										toggleButton(.leftTrigger, presentationState: presentationState)
										toggleButton(.leftBumper, presentationState: presentationState)
									}

									VStack(spacing: 8) {
										toggleButton(.rightTrigger, presentationState: presentationState)
										toggleButton(.rightBumper, presentationState: presentationState)
									}
								}
							}

                    // Middle Row: D-Pad, System, Face Buttons, Sticks
                    HStack(alignment: .top, spacing: 40) {
                        // Left Column: D-Pad & L3 Stick
                        VStack(spacing: 25) {
                            // D-Pad Cross (aligned with face buttons)
								VStack(spacing: 2) {
									toggleButton(.dpadUp, presentationState: presentationState)
									HStack(spacing: 25) {
										toggleButton(.dpadLeft, presentationState: presentationState)
										toggleButton(.dpadRight, presentationState: presentationState)
									}
									toggleButton(.dpadDown, presentationState: presentationState)
								}

									if !presentationState.isAppleTVRemote {
										toggleButton(.leftThumbstick, presentationState: presentationState)
									}

									if !presentationState.isAppleTVRemote && !leftJoystickDirectionButtons.isEmpty {
										JoystickDirectionSelectionGrid(
											side: .left,
											mode: joystickSettings.leftStick.mode,
											layout: joystickSettings.leftStick.customDirectionLayout
										) { button in
											toggleButton(button, presentationState: presentationState)
										}
								}
							}

								// Center Column: System Buttons
								VStack(spacing: 15) {
									toggleButton(.xbox, presentationState: presentationState)
									if presentationState.isAppleTVRemote {
										HStack(spacing: 25) {
											toggleButton(.view, presentationState: presentationState)
											toggleButton(.menu, presentationState: presentationState)
											toggleButton(.siri, presentationState: presentationState)
										}
											VStack(spacing: 8) {
												HStack(spacing: 14) {
													toggleButton(.appleTVRemotePower, presentationState: presentationState)
													toggleButton(.appleTVRemoteVolumeUp, presentationState: presentationState)
												}
												HStack(spacing: 14) {
													toggleButton(.appleTVRemoteVolumeDown, presentationState: presentationState)
													toggleButton(.appleTVRemoteMute, presentationState: presentationState)
												}
											}
										} else {
										HStack(spacing: 25) {
											toggleButton(.view, presentationState: presentationState)
											toggleButton(.menu, presentationState: presentationState)
										}
										// Show mic mute for DualSense, share for Xbox only
										// DualShock 4's physical Share button maps to .view (buttonOptions), not .share
										if presentationState.isDualSense {
											toggleButton(.micMute, presentationState: presentationState)
										} else if !presentationState.isDualShock {
											toggleButton(.share, presentationState: presentationState)
										}
										// Touchpad button for PlayStation controllers (DualSense/DualShock)
										if presentationState.isPlayStation {
											toggleButton(.touchpadButton, presentationState: presentationState)
										}
									}
								}
							.padding(.top, 15)

								// Right Column: Face Buttons & Stick
								VStack(spacing: 25) {
									// Face Buttons Diamond
									if presentationState.isAppleTVRemote {
										VStack(spacing: 12) {
											toggleButton(.touchpadButton, presentationState: presentationState)
											toggleButton(.touchpadTap, presentationState: presentationState)
										}
									} else {
										VStack(spacing: 2) {
											toggleButton(.y, presentationState: presentationState)
											HStack(spacing: 25) {
												toggleButton(.x, presentationState: presentationState)
												toggleButton(.b, presentationState: presentationState)
											}
											toggleButton(.a, presentationState: presentationState)
										}
									}

									if !presentationState.isAppleTVRemote {
										toggleButton(.rightThumbstick, presentationState: presentationState)
									}

									if !presentationState.isAppleTVRemote && !rightJoystickDirectionButtons.isEmpty {
										JoystickDirectionSelectionGrid(
											side: .right,
											mode: joystickSettings.rightStick.mode,
											layout: joystickSettings.rightStick.customDirectionLayout
										) { button in
											toggleButton(button, presentationState: presentationState)
										}
								}
							}
						}

						// Edge Controls (function buttons and paddles)
						if presentationState.isDualSenseEdge {
							VStack(spacing: 8) {
                            Text("EDGE CONTROLS")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.secondary)

								// Function buttons row (above touchpad area)
								HStack(spacing: 40) {
									toggleButton(.leftFunction, presentationState: presentationState)
									Text("Fn")
										.font(.system(size: 10, weight: .medium))
										.foregroundColor(.secondary)
									toggleButton(.rightFunction, presentationState: presentationState)
								}

								// Paddles row (back of controller)
								HStack(spacing: 40) {
									toggleButton(.leftPaddle, presentationState: presentationState)
									Text("Paddles")
										.font(.system(size: 10, weight: .medium))
										.foregroundColor(.secondary)
									toggleButton(.rightPaddle, presentationState: presentationState)
								}
							}
                        .padding(.top, 20)
                    }

						// Xbox Elite Controls (back paddles)
						if presentationState.isXboxElite {
							VStack(spacing: 12) {
								Text(presentationState.isSteamController ? "STEAM GRIP BUTTONS" : "ELITE PADDLES")
									.font(.system(size: 10, weight: .bold))
									.foregroundColor(.secondary)

								HStack(spacing: 40) {
									toggleButton(.xboxPaddle1, presentationState: presentationState)
									Text("Upper")
										.font(.system(size: 10, weight: .medium))
										.foregroundColor(.secondary)
									toggleButton(.xboxPaddle2, presentationState: presentationState)
								}

								HStack(spacing: 40) {
									toggleButton(.xboxPaddle3, presentationState: presentationState)
									Text("Lower")
										.font(.system(size: 10, weight: .medium))
										.foregroundColor(.secondary)
									toggleButton(.xboxPaddle4, presentationState: presentationState)
								}
							}
                        .padding(.top, 20)
                    }

						if presentationState.isSteamController {
							VStack(spacing: 12) {
                            Text("STEAM TOUCHPADS")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.secondary)

								HStack(spacing: 40) {
									VStack(spacing: 8) {
										toggleButton(.leftTouchpadButton, presentationState: presentationState)
										toggleButton(.leftTouchpadTap, presentationState: presentationState)
									}
									Text("Pads")
										.font(.system(size: 10, weight: .medium))
										.foregroundColor(.secondary)
									VStack(spacing: 8) {
										toggleButton(.rightTouchpadButton, presentationState: presentationState)
										toggleButton(.rightTouchpadTap, presentationState: presentationState)
									}
								}
                        }
                        .padding(.top, 20)
                    }
                }
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
				}
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Action:")
                        .font(.subheadline)

                    Spacer()

                    Picker("Action type", selection: $mappingType) {
                        Text("Key").tag(MappingType.singleKey)
                        Text("Macro").tag(MappingType.macro)
                        Text("Script").tag(MappingType.script)
                        Text("System").tag(MappingType.systemCommand)
						Text("MIDI").tag(MappingType.midiControlChange)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
					.frame(width: 350)
                    .padding(.trailing, 8)

                    if mappingType == .singleKey {
                        Button(action: { showingKeyboard.toggle() }) {
                            HStack(spacing: 6) {
                                Image(systemName: showingKeyboard ? "keyboard.chevron.compact.down" : "keyboard")
                                Text(showingKeyboard ? "Hide Keyboard" : "Show Keyboard")
                            }
                            .font(.callout)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.accentColor.opacity(0.1))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.accentColor)
                    }
                }

                if mappingType == .singleKey {
                    if showingKeyboard {
                        KeyboardVisualView(selectedKeyCode: $keyCode, modifiers: $modifiers)
                    } else {
                        KeyCaptureField(keyCode: $keyCode, modifiers: $modifiers)

                        Text("Click to type a shortcut, or show keyboard to select visually")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } else if mappingType == .macro {
                    // MACRO SELECTION
					if let profile = profileManager.editingProfile,
                       !profile.macros.isEmpty || !profileManager.sharedLibraryMacros.isEmpty {
                        Picker("Select Macro", selection: $selectedMacroId) {
                            Text("Select a Macro...").tag(nil as UUID?)
                            MacroPickerSections(
                                profileMacros: profile.macros,
                                sharedMacros: profileManager.sharedLibraryMacros
                            )
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)

                        Button { showingMacroCreation = true } label: {
                            Label("Create New Macro...", systemImage: "plus.circle")
                                .font(.subheadline)
                        }
                    } else {
                        VStack(spacing: 8) {
                            Text("No macros defined in this profile.")
                                .foregroundColor(.secondary)
                                .italic()

                            Button { showingMacroCreation = true } label: {
                                Label("Create New Macro...", systemImage: "plus.circle")
                                    .font(.subheadline)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.black.opacity(0.05))
                        .cornerRadius(8)
                    }
                } else if mappingType == .script {
                    // SCRIPT SELECTION
					if let profile = profileManager.editingProfile, !profile.scripts.isEmpty {
                        Picker("Select Script", selection: $selectedScriptId) {
                            Text("Select a Script...").tag(nil as UUID?)
                            ForEach(profile.scripts) { script in
                                Text(script.name).tag(script.id as UUID?)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)

                        Button { showingScriptCreation = true } label: {
                            Label("Create New Script...", systemImage: "plus.circle")
                                .font(.subheadline)
                        }
                    } else {
                        VStack(spacing: 8) {
                            Text("No scripts defined in this profile.")
                                .foregroundColor(.secondary)
                                .italic()

                            Button { showingScriptCreation = true } label: {
                                Label("Create New Script...", systemImage: "plus.circle")
                                    .font(.subheadline)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.black.opacity(0.05))
                        .cornerRadius(8)
                    }
				} else if mappingType == .midiControlChange {
					MIDIControlChangeEditor(message: $midiControlChange)
                } else {
                    // SYSTEM COMMAND SELECTION
                    chordSystemCommandContent
                }

                // Hint field
                HStack {
                    Text("Hint:")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    TextField("e.g. Copy, Paste, Switch App...", text: $hint)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)
                }

                HapticStylePicker(hapticStyle: $hapticStyle)
            }

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(isEditing ? "Save" : "Add") {
                    saveChord()
                }
                .disabled(!canSave)
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
    }
    .onSubmit { saveChord() }
		.onChange(of: physicalCapture.result) { _, buttons in
		if let buttons { selectedButtons = buttons }
	}
	.onDisappear { physicalCapture.cancel() }
    .frame(width: 850)
		.mappingEditorScope($editorScope, profileId: profileManager.editingProfileID)
        .onAppear {
            if let chord = editingChord {
                selectedButtons = chord.buttons
                keyCode = chord.keyCode
                modifiers = chord.modifiers
                hint = chord.hint ?? ""
                hapticStyle = chord.hapticStyle

                if let systemCommand = chord.systemCommand {
                    mappingType = .systemCommand
                    loadChordSystemCommandState(systemCommand)
                } else if let macroId = chord.macroId {
                    mappingType = .macro
                    selectedMacroId = macroId
                } else if let scriptId = chord.scriptId {
                    mappingType = .script
                    selectedScriptId = scriptId
				} else if let midiControlChange = chord.midiControlChange {
					mappingType = .midiControlChange
					self.midiControlChange = midiControlChange
                } else {
                    mappingType = .singleKey
                }
            }
        }
		.onChange(of: physicalCapture.interrupted) { _, interrupted in
			if interrupted { dismiss() }
		}
        .sheet(isPresented: $showingMacroCreation) {
            MacroEditorSheet(macro: nil, onSave: { newMacro in
                selectedMacroId = newMacro.id
            })
        }
        .sheet(isPresented: $showingScriptCreation) {
            ScriptEditorSheet(script: nil, onSave: { newScript in
                selectedScriptId = newScript.id
            })
        }
    }

    // MARK: - System Command Helpers

    @ViewBuilder
    private var chordSystemCommandContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Category", selection: $systemCommandCategory) {
                ForEach(SystemCommandCategory.allCases, id: \.self) { category in
					Text(category.displayName).tag(category)
                }
            }
            .pickerStyle(.segmented)

            switch systemCommandCategory {
			case .shortcut: ShortcutActionPicker(name: $shortcutName)
			case .profile:
				ProfileCommandPicker(selection: $profileCommand)
            case .app:
                AppSelectionButton(bundleId: appBundleIdentifier, showingPicker: $showingAppPicker)
                    .sheet(isPresented: $showingAppPicker) {
                        SystemActionAppPickerSheet(
                            currentBundleIdentifier: appBundleIdentifier.isEmpty ? nil : appBundleIdentifier
                        ) { app in
                            appBundleIdentifier = app.bundleIdentifier
                        }
                    }
                Toggle("Open in new window (Cmd+N)", isOn: $appNewWindow)
                    .font(.caption)
            case .shell:
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Command (e.g. say \"Hello\")", text: $shellCommandText)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)

                    Toggle("Run silently (no terminal window)", isOn: Binding(
                        get: { !shellRunInTerminal },
                        set: { shellRunInTerminal = !$0 }
                    ))
                        .font(.caption)

                    Text(shellRunInTerminal
                        ? "Opens a terminal window and executes the command"
                        : "Runs silently in the background (no visible output)")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if shellRunInTerminal {
                        Divider()
                        TerminalAppPickerRow()
                    }
                }
            case .link:
                VStack(alignment: .leading, spacing: 8) {
                    TextField("URL (e.g. https://google.com)", text: $linkURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)

                    Button {
                        showingBookmarkPicker = true
                    } label: {
                        Label("Browse Bookmarks", systemImage: "book")
                            .font(.subheadline)
                    }
                    .sheet(isPresented: $showingBookmarkPicker) {
                        BookmarkPickerSheet { url in
                            linkURL = url
                        }
                    }

                    Text("Opens the URL in your default browser")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
			case .ring:
				OuraRingSystemCommandPicker(selection: $ouraRingCommandOption)
            case .webhook:
                VStack(alignment: .leading, spacing: 8) {
                    TextField("URL (e.g. https://api.example.com/webhook)", text: $webhookURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)

                    Picker("Method", selection: $webhookMethod) {
                        ForEach(HTTPMethod.allCases) { method in
                            Text(method.rawValue).tag(method)
                        }
                    }
                    .pickerStyle(.segmented)

                    if [.POST, .PUT, .PATCH].contains(webhookMethod) {
                        TextField("Body (JSON)", text: $webhookBody, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .font(.subheadline)
                            .lineLimit(3...6)
                    }

                    DisclosureGroup("Headers") {
                        ForEach(Array(webhookHeaders.keys.sorted()), id: \.self) { key in
                            HStack {
                                Text(key)
                                    .font(.caption)
                                Spacer()
                                Text(webhookHeaders[key] ?? "")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Button {
                                    webhookHeaders.removeValue(forKey: key)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(.plain)
                                .help("Remove \(key) header")
                                .accessibilityLabel("Remove \(key) header")
                            }
                        }

                        HStack {
                            TextField("Header", text: $newWebhookHeaderKey)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                            TextField("Value", text: $newWebhookHeaderValue)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                            Button {
                                if !newWebhookHeaderKey.isEmpty {
                                    webhookHeaders[newWebhookHeaderKey] = newWebhookHeaderValue
                                    newWebhookHeaderKey = ""
                                    newWebhookHeaderValue = ""
                                }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundColor(.green)
                            }
                            .buttonStyle(.plain)
                            .help("Add header")
                            .accessibilityLabel("Add header")
                            .disabled(newWebhookHeaderKey.isEmpty)
                        }
                    }

                    Text("Fires an HTTP request when triggered. Use for webhooks, APIs, home automation, etc.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            case .obs:
                VStack(alignment: .leading, spacing: 8) {
                    TextField("WebSocket URL (e.g. ws://127.0.0.1:4455)", text: $obsWebSocketURL)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)

                    SecureField("Password (optional)", text: $obsWebSocketPassword)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)

                    TextField("Request Type (e.g. StartRecord)", text: $obsRequestType)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)

                    TextField("Request Data (JSON object, optional)", text: $obsRequestData, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .font(.subheadline)
                        .lineLimit(3...6)

                    Text("Sends any OBS WebSocket v5 request type with optional requestData JSON.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func buildChordSystemCommand() -> SystemCommand? {
        switch systemCommandCategory {
		case .shortcut: return shortcutName.isEmpty ? nil : .runShortcut(name: shortcutName)
		case .profile:
			return profileCommand.systemCommand
        case .app:
            guard !appBundleIdentifier.isEmpty else { return nil }
            return .launchApp(bundleIdentifier: appBundleIdentifier, newWindow: appNewWindow)
        case .shell:
            guard !shellCommandText.isEmpty else { return nil }
            return .shellCommand(command: shellCommandText, inTerminal: shellRunInTerminal)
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

    private func loadChordSystemCommandState(_ command: SystemCommand) {
        systemCommandCategory = command.category
        switch command {
		case .runShortcut(let name): shortcutName = name
		case .switchProfile, .navigateProfile, .toggleLayer:
			profileCommand.load(command)
        case .launchApp(let bundleId, let newWindow):
            appBundleIdentifier = bundleId
            appNewWindow = newWindow
        case .shellCommand(let cmd, let inTerminal):
            shellCommandText = cmd
            shellRunInTerminal = inTerminal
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
            obsRequestType = requestType
            obsRequestData = requestData ?? ""
        }
    }

	@ViewBuilder
	private func toggleButton(
		_ button: ControllerButton,
		presentationState: ControllerVisualDescriptor
	) -> some View {
		let scale: CGFloat = 1.3
		let conflictingChord = buttonConflicts[button]
		let isConflicted = conflictingChord != nil
		let isSelected = selectedButtons.contains(button)
		let buttonName = button.displayName(
			forDualSense: presentationState.isPlayStation,
			forNintendo: presentationState.isNintendo,
			forAppleTVRemote: presentationState.isAppleTVRemote,
			forWiimote: presentationState.isWiimote
		)

		VStack(spacing: 2) {
			Button(action: {
                if isSelected {
                    selectedButtons.remove(button)
                } else if !isConflicted {
                    selectedButtons.insert(button)
                }
			}) {
				ButtonIconView(
					button: button,
					isPressed: isSelected,
					isDualSense: presentationState.isPlayStation,
					isNintendo: presentationState.isNintendo,
					isSteamController: presentationState.isSteamController,
					isAppleTVRemote: presentationState.isAppleTVRemote,
					isEightBitDo: presentationState.eightBitDoModel != nil,
					isXiaomiRemote: presentationState.isXiaomiRemote,
					isWiimote: presentationState.isWiimote
				)
					.scaleEffect(scale)
					.frame(width: buttonWidth(for: button) * scale, height: buttonHeight(for: button) * scale)
                    .opacity(isConflicted ? 0.3 : (isSelected ? 1.0 : 0.7))
                    .overlay {
                        if isSelected {
                            selectionBorder(for: button)
                                .scaleEffect(scale)
                        }
                    }
            }
            .buttonStyle(.plain)
            .disabled(isConflicted)
            .help(buttonName)
            .accessibilityLabel(buttonName)
            .accessibilityValue(isConflicted ? "Unavailable, conflicts with existing chord" : (isSelected ? "Selected" : "Not selected"))
            .accessibilityAddTraits(.isToggle)

            // Show conflicting chord pill below the button
            if let chord = conflictingChord {
                conflictChordPill(chord: chord)
            }
        }
    }

    /// Small pill showing the chord that conflicts with this button
    @ViewBuilder
    private func conflictChordPill(chord: ChordMapping) -> some View {
        Text(chord.buttonsDisplayString)
            .font(.system(size: 8, weight: .medium))
            .foregroundColor(.secondary)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color.secondary.opacity(0.2))
            .cornerRadius(4)
    }

    private enum SelectionShape {
        case circle, square, roundedRect
    }

    @ViewBuilder
    private func selectionBorder(for button: ControllerButton) -> some View {
        let borderColor: Color = chordAlreadyExists ? .gray : .accentColor
        let shape: SelectionShape = {
            switch button {
            case .micMute:
                return .circle  // Mic mute is circular
            case .touchpadButton:
                return .square  // Touchpad click is square
            default:
                switch button.category {
                case .face, .special, .thumbstick, .dpad:
                    return .circle
                default:
                    return .roundedRect
                }
            }
        }()

        switch shape {
        case .circle:
            Circle()
                .stroke(borderColor, lineWidth: 3)
                .shadow(color: borderColor.opacity(0.8), radius: 4)
        case .square:
            RoundedRectangle(cornerRadius: 4)
                .stroke(borderColor, lineWidth: 3)
                .shadow(color: borderColor.opacity(0.8), radius: 4)
                .aspectRatio(1, contentMode: .fit)
        case .roundedRect:
            RoundedRectangle(cornerRadius: 5)
                .stroke(borderColor, lineWidth: 3)
                .shadow(color: borderColor.opacity(0.8), radius: 4)
        }
    }

    private func buttonWidth(for button: ControllerButton) -> CGFloat {
        switch button.category {
        case .face, .special, .thumbstick, .dpad: return 28
        case .bumper, .trigger: return 42
        case .touchpad: return 48
        case .paddle: return 36
        }
    }

    private func buttonHeight(for button: ControllerButton) -> CGFloat {
        switch button.category {
        case .face, .special, .thumbstick, .dpad: return 28
        case .bumper, .trigger: return 22
        case .touchpad: return 24
        case .paddle: return 24
        }
    }
}
