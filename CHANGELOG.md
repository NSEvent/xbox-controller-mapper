# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [2.12.7] - 2026-12-23

### Added

- **Custom button labels.** Add `"label": "L2"` to a control in your layout JSON to match the name printed on the button. Other buttons keep the layout's style.
- **Trial reminder.** If you allow notifications, some new trial users get up to 2 reminders to come back, the next day and 3 days later. They stop once you return, buy a license or turn off usage analytics.

### Fixed

- **Launch at Login now works.** The switch saved your choice but never told macOS, so ControllerKeys only came back after a restart if macOS happened to reopen it. If you had it on, it takes effect the next time you open the app.
- **One update prompt instead of two.** ControllerKeys could show 2 update windows at launch, and the older one sent you to Gumroad to download by hand. Only the built-in updater remains.
- **Buttons used in the on-screen keyboard, folder navigator and swipe typing no longer also send their own shortcut.** Letting go of a button after it picked a folder, closed the navigator, pressed a highlighted key or cancelled a swipe could still run its normal mapping.
- **Macros now finish pasting before the next step.** A macro that pasted text and then pressed Return sent Return first, and 2 pastes in a row could both paste the second text.
- **Stick keys no longer stay held down.** If you pushed a stick that sends keys and then switched to a layer with another stick mode, or opened the command wheel or folder navigator, the key could stay down.
- **Locking and unlocking.** Letting go of a button you were holding when the controller locked or unlocked no longer runs its shortcut.
- **Slow shell commands no longer hold up other buttons.** A command that keeps running stops blocking later commands, webhooks and OBS actions after 1 second. Steps in a macro still wait for each other.
- **OBS passwords survive a locked Keychain.** If macOS couldn't read a saved password at launch, the next change to any setting erased it. Some OBS addresses could also share one saved password.

## [2.12.6] - 2026-12-22

### Added

- **Mapping Overlay position.** Under **Hardware → Input**, enable Cheat Sheet or Active Layer and choose one of 9 positions per profile. Top Center sits below the menu bar or camera notch.
- **Custom controller layouts.** Show a grouped D-pad as a cross and pin the printed button style to Xbox, PlayStation or Nintendo, even when you connect a different controller. [Guide and example](https://github.com/NSEvent/xbox-controller-mapper/tree/v2.12.6/docs/controller-layouts)

### Fixed

- **DualShock 4 Bluetooth reconnect.** ControllerKeys refreshes its touchpad connection and requests full Bluetooth reports if they are missing. Controller Support Dump now includes a short DS4 status summary to help diagnose remaining reconnect issues.
- **8BitDo Micro.** Star appears on the left with a star icon in Switch mode and stays editable in the offline Micro layout. In D-input mode, the controller reserves Star for Turbo.
- **Layer release.** If a chord timer runs late, a button pressed after the window closes no longer joins a released layer button.

- **Swipe typing now types the word when you finish a swipe.** Previously nothing was typed until you pressed A. Click another prediction, or pick it with the D-pad and A, to replace the word. Press B to remove it.
- **Swipe typing survives profile switches.** Returning from a profile with swipe typing off, such as one linked to a game, no longer leaves it off until you restart ControllerKeys.
- **Steadier swipe trail.** The line you've already drawn no longer shimmers as you keep swiping.
- **Clicking a swipe prediction works.** With the left trigger held, the click started a new swipe and hid the predictions.

## [2.12.5] - 2026-12-21

### Fixed

- **DualShock 4 over Bluetooth.** ControllerKeys can read trackpad quadrant taps and clicks directly after a background reconnect, even when macOS delays touch events until you open the app.
- **Azeron Cyborg.** A physical Cyborg now takes priority over VirtualHID at launch and when you plug it back in.

### Added

- **Custom layouts.** Choose **Delete Layout…** to review affected profiles before removing a layout. Import a revision with the same ID to replace it. Layout authors can position and group mapping panels beside their controls. [Guide and example](https://github.com/NSEvent/xbox-controller-mapper/tree/v2.12.5/docs/controller-layouts)
- **Layer shortcuts.** Choose **Run on** in the sequence editor to limit a sequence to one layer. Keep that layer active through the last release. Use **Toggle Layer** to switch layers with a chord or double tap. Scripts can call `toggleLayer("Editing")` with a layer name or ID.
- **Mapping Overlay.** In **Hardware → Input**, show a cheat sheet of the active profile’s button actions or just the active layer name. Both views let clicks pass through.
- **Stream Overlay.** Adjust size and opacity, turn off **Keep on Top**, or choose **Text Only** for a small, movable action display in **Settings → Appearance**. Commands and links show a generic label unless you set a hint.
- **Mouse Orientation.** Swap axes or rotate pointer movement for a sideways controller under **Hardware → Joysticks**. Scrolling keeps its own direction settings.
- **Jump to Control.** Map each D-pad direction to a jump arrow in the mouse picker. The pointer moves without clicking to a nearby control in the focused window. This works with controls the app exposes to macOS Accessibility.
- **Folder entries for native gamepad input.** In `~/.config/controllerkeys/native-controller-paths.txt`, a line that ends in `/` covers every program inside that folder. Use it for emulators that start each game as its own program, such as SharpEmu, so new games pause desktop mappings without a new line. An exact path line still takes precedence.

## [2.12.4] - 2026-12-14

### Added

- **PCsensor 3-key keypad support.** Map the Left, Middle and Right keys on the wired MK321U to actions, holds, double taps, chords, sequences and layers. With mapping on, the keypad stops typing A, B and C. Turn mapping off to type again. If you use Karabiner-Elements, add the keypad to its ignored devices first.
- **Pinned controller layouts.** Choose **Pin This Layout to Profile** in the Buttons layout menu to keep that diagram when you switch controllers or disconnect. Choose **Follow Controller** to resume automatic selection.
- **Mapping labels.** On the Buttons tab, choose **Hints**, **Actions**, or **Both** to show your labels, the mapped keys or actions, or both together.
- **Per-direction joystick deadzones.** In **Hardware → Joysticks**, open **Direction Deadzones** in 4-direction Custom mode to set how far you need to move the stick up, down, left or right. Each direction can also use the shared center deadzone.
- **Custom controller layouts.** Choose **Import Controller Layout…** from the Buttons layout menu to add your own controller image with clickable regions for recognized inputs. [Layout guide and example](https://github.com/NSEvent/xbox-controller-mapper/tree/v2.12.4/docs/controller-layouts)
- **Native gamepad input for standalone games.** List game executable paths in `~/.config/controllerkeys/native-controller-paths.txt` and restart ControllerKeys to pause desktop mappings while those games have focus. You can also link a game to its launcher’s profile. [Setup instructions](https://github.com/NSEvent/xbox-controller-mapper/blob/v2.12.4/README.md)

### Changed

- **Separate editing and active profiles.** Select a profile in the sidebar to edit it while the current profile keeps handling input. Use the toolbar’s **Active** menu to switch the running profile or choose **Edit Active Profile** to follow it.

### Fixed

- **8BitDo Micro in S mode.** ControllerKeys now reads Star (Capture) directly from compatible Bluetooth reports to avoid the macOS screenshot delay. This also applies to Nintendo Pro Controller Capture. The standard controller input path remains available when direct input is unavailable.
- **Profile editing.** Gesture and touchpad drafts, input capture, MIDI conflicts and binding recommendations stay with the selected profile. Activating a profile preserves its latest saved mappings, and empty profiles stay empty after reopening.
- **Joystick input.** Slight drift in one direction no longer keeps mappings paused after a game or preview when the opposite direction has a smaller deadzone.

## [2.12.3] - 2026-12-08

### Changed

- **Azeron Cyborg Buttons tab follows your hand**: after calibration, the finger columns run Index, Middle, Ring, Pinky in the order your fingers sit, with each tower's keys on the same row, and Thumb and Other Buttons sit beside the thumbstick and D-pad. A left-hand unit shows the mirror image.

### Fixed

- **Buttons tab in Light Mode**: mapping tiles, including the D-pad, are now light with dark text instead of dark text on dark gray cards.
- **Azeron Cyborg and Generic Joystick thumbstick** no longer shows the Xbox stick-click mapping, which those devices don't have. Their stick press is one of the numbered buttons.

## [2.12.2] - 2026-12-04

### Added

- **Logitech MX Master 3 / 3S support**: map left and right click, the middle, back, forward, gesture, and mode-shift buttons, and each direction of the main wheel and thumb wheel to any ControllerKeys action, including holds, double taps, chords, sequences, and layers. The pointer is never taken over, and every unmapped button or wheel direction keeps working normally. A new **Hardware → Mouse** tab sets pointer sensitivity (DPI), reverses each wheel independently of macOS natural scrolling, and tunes SmartShift. Works over Bluetooth or a Unifying/Bolt receiver; quit Logi Options+ first.
- **Microsoft Surface Dial support**: map Press, Rotate Clockwise, and Rotate Counterclockwise to any ControllerKeys action, including holds, chords, sequences, and layers. Each 10° click is one step. Pick a rotation preset (Scroll, Scroll Reversed, Zoom, Zoom Reversed, Volume, Brightness) from the Dial's map, or map each direction yourself. Scrolling moves one step per click when turned slowly and glides smoothly with acceleration on a quick spin, even a short 15° flick; the slightest turn back (1°) or a press stops a glide dead. Rotation actions like Volume, Brightness, and Zoom fire on every click with no chord wait, and a quick turn sends its shortcut steps as one fast burst, so it keeps up. Mapped MX Master scroll and thumb wheel notches skip the chord wait too. An unmapped direction scrolls too. Optional haptic clicks on every rotation step. Includes a three-quarter-view preview and a pairing guide.
- **Nintendo Switch Joy-Con support**: use a single Joy-Con held vertically or a left/right pair as one controller. Each half shows its own battery, the SL/SR rail buttons are mappable, and a pair keeps working on the remaining half when one powers off.
- **Azeron Cyborg support**: a drawing of the one-handed keypad that lights up as you press, a **Calibrate Keys** walkthrough that learns which button number each key sends, and left-hand and thumbstick options. Nothing changes until you press Done.
- **Generic Joystick mode**: button boxes, flight sticks, and other HID joysticks without a known layout connect with their buttons shown by their real numbers (up to 32). Unknown gamepads with more than 12 buttons keep the normal gamepad layout and show the rest under **Extra Buttons**.

### Changed

- **Gyro Aiming is easier to find**: it now sits at the top of the Gestures tab, and the help text explains that the focus-mode modifier must come from a controller button mapping.
- **Accessibility labels** for list item actions in on-screen keyboard and swipe-typing settings.

### Fixed

- **Apple TV Remote touch surface** now comes back after a Bluetooth reconnect instead of staying dead until relaunch.
- **Touchpad tap then drag**: a quick swipe right after a tap moves the cursor instead of freezing until you lift (#219).
- **Foot pedals holding a modifier** no longer trigger gamepad focus mode, so the DualSense doesn't buzz or slow its stick (#218).
- **Modifier-clicks**: a quick ⌘-click mapping always carries ⌘.
- **Microphone level meter** puts the system input back the way it was when it stops.
- **Universal Control**: keys and modifiers released on the other Mac no longer send stray key-ups when the cursor returns.
- **Clipboard restore**: every paste feature, including instant Type Text and script `paste()`, now restores your clipboard, and overlapping pastes can't paste each other's text.
- **Connection Guides in Light Mode**: card text is readable again instead of black on the dark cards.

## [2.12.1] - 2026-11-08

### Added

- **Chords inside sequences**: in **Map → Sequences**, each step can be one button or a chord. Record the whole sequence, or select buttons together and add each step manually; edit, duplicate, and reorder steps afterward. Recording uses a separate draft with Undo, Retry Step, and Cancel. **Try Sequence** checks your input without running actions. New sequences require a full release between steps; existing sequences keep their press-based timing until you add a chord or accept a recording. Mixed sequences currently use local controller input; Universal Control peer support requires a future update. Profiles containing the new sequence format require this version or later.
- **VEC Infinity USB foot pedal support**: map the left, middle, and right pedals, with a dedicated Buttons preview and pedal controls in chord, sequence, and layer editors.

### Changed

- **One controller selection across mapping tools**: Buttons follows the most recently connected controller or fresh button press, including auxiliary devices used alongside a gamepad. Chord, sequence, layer, capture, preset-review, recommendation, and stream-overlay displays follow that selection. Manual selection lasts until the next connection or press; releases, held-button repeats, and stick noise leave it alone. Profile switches keep the selected controller.
- **Compatible chords and sequences first**: each tab groups mappings for the controller selected in Buttons above Other mappings. Relative order is preserved in both sections. Dragging within a section reorders its saved entries without disturbing the other section.
- **Less disruptive configuration backups**: bursts of saves, such as dragging a slider, create at most one backup per minute so older recovery points remain available.

### Fixed

- **AppleScript string handling**: terminal commands and Command Wheel links opened in Safari private windows now share consistent escaping, including tabs.
- **Simultaneous controllers**: pedal, remote, Wii Remote, and forwarded gamepad input keeps its device identity instead of borrowing the primary controller's labels. Changing the displayed controller no longer releases held modifiers or resets sequence progress. Xiaomi TV-key events display as TV in the timeline.
- **Mapping editors and layers**: held and toggled layers show their mappings in Buttons again. Physical capture can complete a button swap and resumes mapped output afterward. Editors close safely when their profile changes, rather than saving a draft into another profile. Hover Copy/Paste controls no longer cover mapping labels.
- **Configuration recovery**: an unreadable configuration is preserved instead of being replaced by a bootstrap profile, including during automatic controller selection. Fresh installations save their default profile, and backup-name collisions no longer discard an earlier backup.
- **Held input and handoff**: keys, modifiers, and chords finish on the Mac where their press started. Lost peer input is cleared, controller takeovers release old held buttons, and a waking Steam controller retains its first press. Auxiliary devices no longer clear a live Wii Remote's hardware state.
- **Touch and gesture cleanup**: touchpad clicks release the button originally pressed after mode changes; two-finger taps fire once per lift; a new touch stops momentum; an old pinch reset cannot end a newer pinch. Overlapping Oura gestures release independently, and MIDI double taps no longer produce an extra single-tap action.
- **Overlays and text input**: reopening an overlay during fade-out keeps it visible, locking clears the command wheel and held D-pad input, and hidden on-screen keyboards ignore queued presses. Overlapping quick-text pastes restore the original clipboard, including formatted text, images, multiple items, and an empty clipboard.
- **Script lifecycle**: script state survives settings edits, asynchronous callbacks retain their original script state and trigger, and callbacks from a previous profile cannot emit input or restore cleared state. Runaway JavaScript is stopped when the execution limit is available; timeout messages distinguish an actual stop from a slow native operation.
- **Late callbacks**: stopping microphone monitoring cancels pending startup and ignores old meter samples. Telemetry responses arriving after opt-out cannot alter a newer send, and license activation reports success only after the confirmed license is saved to Keychain.

## [2.12.0] - 2026-11-06

### Added

- **Release actions**: turn on **Enable Release Action** in a button's settings to send a second action when you let go. It starts as a copy of the press action, so a key such as C fires once on press and once on release, which suits apps like Clip Studio Paint that toggle a tool on each keypress. You can change it to a different key, macro, system command or MIDI message. Release actions can't be combined with long hold, double tap or repeat on the same button. A disconnect or profile switch while the button is held skips the release action, so nothing fires late. Buttons with a release action show a ↑ badge.
- **Copy controller mappings to another profile**: copy one controller's button mappings into another profile from the button beside the Buttons-tab layout menu, or from a profile's right-click menu. Choose Replace or Fill empty only, and optionally include layers matched by name. A preview shows what will be copied and cleared, with the buttons it will overwrite highlighted on a controller map, before anything changes. Macros and scripts the mappings use come along, and a snapshot is saved first so you can undo the copy from History.

## [2.11.0] - 2026-11-06

### Added

- **Wii Remote support (experimental)**: pair an original Wii Remote from **Hardware → Wii Remote**, since macOS Bluetooth settings reject its legacy PIN. All eleven buttons are mappable, with a Wii-styled preview and 1, 2, +, − and Home labels, plus battery level. Pairing and input are verified on a physical RVL-CNT-01; the automatic reconnect after a fresh pairing hasn't been re-tested end to end yet.
- **Sensor-bar pointing**: map **Pointer (Toggle)** to aim the cursor by pointing the remote at the screen. The bundled Wii Sensor Bar community profile toggles with B and clicks or drags with A. Aiming is absolute, as on a Wii: the cursor goes where you point, and every screen edge is reachable while the bar is in view. One end of the bar dropping out or a tilted grip doesn't throw the cursor, and losing the bar holds it still. Without a sensor bar, tilt steering moves the pointer instead. Power the bar from a wall USB adapter: TV USB ports often underpower it, which makes the cursor jumpy. Verified with a physical remote and sensor bar.

### Changed

- **Copy/Paste on hover**: hovering a button mapping on the Buttons tab now shows Copy and Paste buttons, so you no longer need the right-click menu. Clear stays in the right-click menu.

## [2.10.1] - 2026-11-05

### Fixed

- **Complete community-profile submissions**: sharing now copies the description and reviewed profile together for one paste into GitHub. Larger profiles show an explicit attachment step with a draggable file card. Clearer instructions and a “not submitted yet” reminder prevent mistaking a prepared draft for a shared profile.
- **Responsive sharing review**: checking long profile labels for private data no longer stalls the sharing sheet.

## [2.10.0] - 2026-10-29

### Added

- **Optional "Tell me more" note on first launch**: the welcome screen now has an optional free-text box for describing what you want to control, with a reply email field if you'd like an answer. It's sent once, only if you type something and press Get Started, through the same channel as Settings → Send Feedback—it is not telemetry, and Skip discards it.

### Changed

- **Tooltips and VoiceOver labels on icon-only buttons**: icon-only buttons across the app now carry matching hover help and screen-reader labels.

### Fixed

- **8BitDo Micro D-pad in D mode**: the D-pad now works. macOS lists a Direction Pad for the Micro but never reports its presses, so ControllerKeys now reads the D-pad straight from the controller's own reports—the same way it already recovers the Home button. Directions follow the Micro's D-pad menu (Arrow Keys, WASD, Custom, Mouse, Scroll or Off), diagonals included, and a disconnect never leaves a direction stuck. Verified on a physical Micro.

## [2.9.1] - 2026-10-26

### Added

- **Xiaomi Remote 2 Pro support**: map the RC003 remote’s directional and function buttons, with a dedicated preview and shared Apple TV Remote bindings. Native keyboard actions are suppressed while ControllerKeys handles the remote, preventing duplicate actions.
- **Steam Deck and Quest gamepad input**: compatible ScreenShell Steam Deck input uses the active Steam profile, including touchpads, paddles and system buttons. Gamepads forwarded by Beamdesk on Quest use the active ControllerKeys profile and layers, with cleanup when the stream disconnects or expires.
- **Reviewed community-profile sharing**: prepare a separate, reviewable profile copy and a GitHub submission draft from the app. Credentials and local identifiers are omitted; custom actions require explicit inclusion. New and updated community profiles cover Photo Mechanic culling, AeroSpace & Codex, and iMovie timeline editing.

- **S29 Bluetooth button ring support (experimental)**: the inexpensive S29 "scroller" ring now works as a mappable controller. Swipes and holds land on Up/Down/Left/Right (the d-pad buttons, so existing d-pad mappings just work), plus dedicated **Camera** and **Home** buttons — including Camera double-tap and Down hold, which the ring's firmware sends as the same volume-down code. ControllerKeys takes exclusive control of the ring while mapping is on so its built-in swipe and volume actions stop, and hands it back to macOS when mapping is turned off. Built from hardware captures and not yet verified on a physical ring — reports welcome.
- **8BitDo Ultimate 2 Wireless support (experimental)**: the Ultimate 2 now connects with a dedicated Elite-style preview showing all four back paddles. Home and the extra back buttons — which macOS's GameController framework drops — are read straight from the controller, so every button is mappable, and the bundled SDL mapping covers the pad when macOS doesn't claim it at all. Not yet verified on physical hardware — reports welcome.
- **Guided workflow presets**: create a separate starting profile for Anki review, Photo Mechanic photo culling, Final Cut Pro timeline review, or one-hand Mac control from **Set Up → Set Up a Workflow**. Choose an app link or default activation explicitly; one-hand presets offer left- and right-hand layouts.
- **Physical input capture**: **Press to Edit** opens the mapping editor for the next controller control you press. **Capture Chord** selects buttons held together, and **Capture Sequence** records presses in order, including repeated taps. Mapped actions stay paused while capturing and editing.
- **Native Shortcuts actions**: choose an installed macOS Shortcut directly, test it deliberately, and see running, success, or failure feedback. Repeated presses cannot start overlapping runs of the same shortcut.
- **Live stick calibration**: measure rest drift and directional travel, compare current and proposed settings, and preview raw input before applying changes. Save the deadzone for the current stick mode or explicitly apply it to all modes.
- **Continuous trigger MIDI**: map left or right trigger pressure to configurable MIDI channel/CC output under **Hardware → Triggers**, with range, inversion, and deadzone controls. Includes live pressure/CC meters, a muted preview, conflict warnings with editor links, and a Logic Pro setup guide.

### Changed

- **Purpose-led onboarding**: choose an optional starting workflow during setup; mapped output stays muted while choosing and testing. New profiles and community templates use consistent, calibrated touchpad defaults.

- **Clearer trigger precision settings**: a separate Trigger Cursor Slowdown section explains how trigger pressure affects joystick and touchpad mouse speed, displays full-pull speed as a percentage, and calls out overlap with the on-screen keyboard and other mapped actions.
- **Interactive preset review**: prompts suggest which controller button to try next and highlight every held button's row, including several buttons held together. Exploratory presses do not execute mapped actions.
- **Compact setup and capture controls**: the Set Up menu lives in the toolbar, and Press to Edit fits inside **Map → Buttons**. Preset verification is optional and can be revisited through **Set Up → Test This Preset** for the selected guided profile, with permission and connection checks.

### Fixed

- **Reliable double taps**: a second press inside the configured interval claims the double tap immediately. Physical press timing survives chord buffering and delayed queues, while chords retain priority.
- **Remote Mac handoff**: pairing connects to the Mac selected by its displayed code, and returning from remote control restores the local cursor.
- **Steam Deck pointer precision**: already-filtered Deck input respects the profile deadzone instead of applying an additional physical-controller threshold.
- **Automation safety and accessibility**: hardened terminal-path quoting and AppleScript argument handling in Terminal and Safari actions, improved subprocess error handling, and clearer labels and tooltips throughout mapping and script controls.

- **8BitDo Micro direction routing and Switch-mode Star (candidate)**: physical-profile D-pad input now follows the Micro's Mouse, Scroll, Off and key-preset menu without also firing direct button mappings. The Micro preview exposes the Nintendo Capture mapping when connected in Switch mode; D-input Star remains unavailable. Mock-output regression tests pass; physical confirmation pending.
- **Held controller modifiers reach physical keyboards**: Command, Option, Control and Shift held on a controller now apply to concurrent keyboard input, including Bluetooth chatpads such as the MoKo/P5 Plus. ControllerKeys-generated keys and modifier releases retain their original flags. Transient tap-creation failures retry on the next hold, and stopping during startup reliably releases the tap without late re-enabling.
- **DS4 background/reconnect light-bar recovery (candidate)**: on macOS 27, reapply the current Bluetooth color after backgrounding and HID setup, using three delayed raw-only writes. Retries use the latest layer/brightness/light-off settings and cancel on foregrounding or disconnect. Physical confirmation pending.
- **Bluetooth light-bar report framing**: corrected the truncated raw DS4/DualSense packets used by the macOS 27 fallback and keep-alive. DS4 writes also clear flashing to match ds4color. Background color retention still needs verification on the affected hardware.
- **DualSense touchpad recovery after connecting**: an unused second-finger position could remain stuck after connection and suppress mouse movement until restart. ControllerKeys now uses fresh USB/Bluetooth contact reports to clear that phantom touch and end its gesture state, while preserving real stationary fingers and held-click releases.
- **Guided setup layout and activation**: the profile-name field no longer clips at its edges, and testing uses the preset you created without replacing your intended activation choices.
- **Calibration preserves existing settings**: opening and saving unchanged calibration retains the current values, and mode-specific settings survive calibration in another mode. Replacing or disconnecting the controller invalidates measurements and offers a fresh start.
- **Responsive trigger MIDI preview**: native meters sample raw pressure at 60 Hz without interpolated progress-bar lag or repeated SwiftUI layout.
- **Trigger MIDI continuity and cleanup**: unchanged streams continue across layer changes; pausing, disconnecting, or changing profiles returns output to its configured neutral value.
- **Capture recovery and sequence editing**: profile or controller changes cancel capture, initially held controls must be released before recording, and ambiguous simultaneous sequence presses ask for a retry. Manual step edits and saving are disabled until recording finishes.

## [2.9.0] - 2026-09-21

### Added

- **Trial expiry notifications and clearer purchase points**: the trial now sends a heads-up notification before it expires and one at expiry, with a weekly re-prompt cadence afterward instead of a single one-shot. Buy buttons show the actual price everywhere they appear — menu bar, locked toggles, and notification clicks — including during an active trial. Notification permission is requested from the trial welcome sheet, at the moment you're looking at trial UI, never from a background timer.

### Fixed

- **DS4/DualSense light bar survives backgrounding on macOS 27**: macOS 27 scopes the GameController framework's light control to the foreground app, so the light bar reverted to white whenever ControllerKeys went to the background — losing per-layer colors. ControllerKeys now also sends the raw Bluetooth HID light-bar report on macOS 27, re-applies your colors when returning to the foreground, and routes the DualSense keep-alive through the raw report so controllers don't idle-sleep mid-game. Behavior on macOS 26 and earlier is unchanged.
- **Notification reliability**: trial, battery, and webhook notifications now share one authorization-aware delivery path — foreground banners for battery/webhook events are no longer silently muted, expiry notifications are no longer permanently lost when permission was initially denied, and license prompts no longer interrupt an open Settings sheet.

## [2.8.0] - 2026-09-15

### Added

- **Cursor Hints controls in Settings**: the on-cursor hint that shows which action just fired can now be turned off in Settings → Appearance — previously the toggle existed only as a toolbar button on the Buttons tab, where several users couldn't find it. A new duration slider (0.3–3.0s) controls how long the hint stays on screen; short durations are no longer overridden by the quick-tap minimum.

### Fixed

- **Media keys work in Realtime mode**: Next Track, Previous Track, and Play/Pause mapped under Settings → Input → Realtime were held for the whole button press, which macOS treats as scrubbing rather than a skip — so "next track" appeared to do nothing. These keys now tap exactly like standard mode. Fast Forward and Rewind deliberately keep their hold-to-seek behavior, as do volume and brightness keys.
- **"Repeat action while held" is honored on d-pad preset directions**: with the Arrows or WASD preset, the repeat checkbox appeared pre-checked but was silently bypassed — the preset always forced held keys, and setting the fourth direction made the whole d-pad look stuck in hold mode. Presets now leave repeat unchecked by default, checking it genuinely repeats that direction, and existing profiles are migrated so held-diagonal movement is unchanged after updating.

## [2.7.3] - 2026-09-08

### Fixed

- Fully release Apple TV Remote and held-modifier pointer input hooks when stopping them, including startup/stop races, preventing stale hooks from accumulating during long sessions and contributing to system-wide input lag.
- Local source installs preserve the Developer ID signing identity and verify the installed bundle, keeping macOS permission grants stable across rebuilds.

## [2.7.2] - 2026-09-06

### Added

- Browse Starter Profiles shortcut for new profile libraries, with an Anki setup and recovery guide.

### Fixed

- First-run setup now shows the missing permission or controller connection, with a direct next step and an option to finish later.
- Added a Bluetooth settings shortcut during controller setup; optional permissions no longer appear as required in the summary.
- Anonymous first-use and daily-use reporting now includes cursor movement and scrolling, with bounded sampling and the existing opt-out.
- Accessibility Zoom shortcuts now check Accessibility permission before posting keys.
- Buttons pressed during controller preview no longer fire when mapping resumes, including delayed chord and queued input.
- Anki starter profiles recognize both the current Anki app and its legacy launcher.
- Fixed cases where switching apps or relaunching replaced the selected Anki profile variant. Explicit menu-bar and controller-command choices now take precedence over stale editor selections.
- Community profile downloads show failures and support retry without duplicating successful imports. Closing the gallery cancels pending imports.
- Profile previews show retryable errors and ignore stale download results.
- Developer Anki verification rejects invalid traces before launch and cleans up after failed checks.

## [2.7.1] - 2026-09-04

### Added

- **Configuration Overview**: a searchable, filterable inventory shows every configured control, automation, wheel item, and relevant hardware setting in one place, with direct links back to each editor
- **Flexible gyro activation**: motion aiming can stay always on, run while a mapped gyro button is held, pause while held, or toggle on and off, with matching virtual gyro actions for any controller button
- **Privacy-safe product analytics**: optional telemetry now measures feature discovery and reliability without collecting controller input or mapping contents
- **Review prompt**: a one-time, dismissible sheet invites long-time licensed users to leave a Gumroad review, with "Not Now" and "Don't Ask Again" options

### Changed

- **Configuration stays responsive**: overview snapshots and other configuration-derived UI avoid repeated main-thread work while profiles are changing
- **Clearer profile navigation**: localized Switch Profile, Next/Previous Profile, and Last Used Profile actions now identify their behavior more precisely

### Fixed

- **Configuration Overview accessibility and empty states**: rows expose native button semantics, usage analytics has a spoken label, counts include layer activators, and filters with only unavailable mappings explain what is preserved and how to add a compatible mapping
- **Gyro activation is stable across release, focus, settings, and DualShock 4 paths**: release events no longer execute activation actions twice, toggle state survives harmless settings republishes, and controller capability gates stay accurate
- **Telemetry delivery is reliable**: queued events and funnel progress survive retries without duplicating or dropping state
- **Menu-bar Settings works again**: the popover now opens the Settings window reliably
- **Automation output cannot deadlock**: shell actions drain process output before waiting for completion

## [2.7.0] - 2026-08-27

### Added

- **Profile navigation actions**: map any button to Switch to a specific profile, Next/Previous Profile (sidebar order), or Last Used Profile
- **Trial status in the menu bar**: the popover now shows days remaining with a Buy shortcut, and when the trial ends it shows a clear "Trial ended" row with a license path instead of stopping silently
- **Trial-expiry reminder**: a one-time sheet appears when the trial ends, with direct buy and activate-license paths

### Changed

- **Faster first-run setup**: Input Monitoring is now optional — standard Xbox, PlayStation, and Switch controllers work without it, so most users make one System Settings trip instead of two. It remains one click away for the controllers that need it (Steam Controller, generic HID gamepads, Apple TV Remote).
- **First-run and licensing screens localized**: the setup wizard, trial welcome, license settings, and profile-import safety sheet now appear in German, Japanese, and Simplified/Traditional Chinese

### Fixed

- **Profile order stability**: sidebar profile order is preserved reliably across profile-navigation actions and relaunches

## [2.6.5] - 2026-08-15

### Fixed

- **Media keys work in Realtime mode**: Controller button mappings such as Next Track now emit macOS media-key events on both press and release instead of treating their internal marker values as keyboard virtual keys.

## [2.6.4] - 2026-08-13

### Changed

- **Controller-free Steam receiver verification**: Expanded automated coverage now pins the Nereid report format and wireless lifecycle, composite-interface activation, disconnect-before-reconnect queue ordering, complete cached-input reset, support-dump identity and JSON output, and cleanup of held mouse, MIDI, stick-direction, scrolling, modifier, and layer state without requiring connected hardware.

### Fixed

- **New Steam Controller wireless receiver support**: ControllerKeys now recognizes the Nereid 2.4 GHz receiver (`28DE:1305`), accepts the timestamped `0x47` input reports used by newer firmware, and includes every known Valve Steam Controller product ID in Controller Support Dump discovery when macOS exposes it through HID.

- **Steam receiver power cycles are race-free**: ControllerKeys now handles the wireless connect/disconnect reports emitted by Proteus and Nereid receivers, activates only the composite HID interface that actually carries controller state, and synchronizes its periodic lizard-mode writes with connection changes. Disconnect cleanup enters the same serial input queue before any later reconnect packet, so a quick reconnect cancels only stale UI teardown and the first new press is never cleared or swallowed.

- **Steam disconnects fully release physical and mapped state**: Powering off the controller now clears cached buttons and chords, sticks, triggers, both touchpads, click and gesture latches, pending timers and deltas, and gyro calibration samples while preserving the profile's motion-input setting. The mapping engine also releases held keys, modifiers, mouse buttons, MIDI controls, stick directions, smooth scrolling, and active layers.

- **Composite receiver interfaces stay distinct in support dumps**: Controller Support Dump now records and exports HID interface number, primary usage, and IORegistry entry identity, uses them for stable deduplication, and labels each interface separately instead of collapsing the several interfaces exposed by one Steam wireless receiver into a single diagnostic entry.

## [2.6.3] - 2026-08-05

### Added

- **Toggleable layers**: Each layer can now use momentary Hold activation or latch on with Toggle activation. Toggle layers stay active after the activator is released, switch directly to another toggle layer, and turn off when their activator is pressed again; held layers still take temporary priority.

- **Natural analog scrolling**: Each stick in Scroll mode now has independent horizontal and vertical direction controls, with matching per-layer overrides. Reverse either axis to follow macOS natural scrolling or any preferred content direction without changing mouse-axis settings.

- **Optional Focus Mode haptics**: A new Focus Mode Haptics setting disables the vibration when entering or leaving Focus Mode while preserving its speed and gyro behavior. Haptics remain enabled by default.

### Changed

- **Layer editing is easier to find and follows the active layer**: The selected layer now exposes a visible options menu for editing, color, linked apps, and deletion instead of requiring a right-click. The Buttons editor follows the highest-priority manually active layer—including toggled and temporarily held layers—and returns to Base when no manual layer is active, while app-layer and profile transitions keep the selection synchronized.

- **Localized layer controls**: Activation Style, Hold/Toggle help text, and Edit Layer now use German, Japanese, Simplified Chinese, and Traditional Chinese translations.

- **Controller-free release verification**: Expanded regression coverage synthesizes controller input to verify layer routing and persistence, profile and app-layer transitions, scroll direction and boost behavior, Focus Mode haptic preferences, and localization without requiring connected hardware.

### Fixed

- **Custom D-pad preset detection**: Individually configured Arrow or WASD directions no longer get mistaken for a preset after the fourth direction is mapped. Explicit Arrow/WASD selections remain selected when only repeat timing, haptics, or alternate actions change, while changing a primary direction switches the picker to Custom. Ambiguous profiles saved by 2.6.2 migrate conservatively to Custom; selecting Arrows or WASD again records that choice explicitly.

## [2.6.2] - 2026-07-25

### Added

- **Contextual layers**: A layer can activate automatically for a selected Mac app, while manually held layers still take priority. Full-profile app links resolve first, conflicting cross-profile layer links are prevented, and command wheels can inherit the base wheel, define a layer-specific wheel, or be disabled for that layer.

- **Virtual MIDI Control Change output**: Controller buttons, layers, holds, chords, sequences, gestures, and command-wheel actions can send MIDI CC through a stable virtual “ControllerKeys” source for MIDI2LR, Keyboard Maestro, and other MIDI-aware apps.

- **Live Beamdesk hand connection and animation**: Beamdesk hands now appear as a connected input source, expire automatically when heartbeats stop, and use an animated 3D first-person hand preview for recognized microgestures.

### Fixed

- **Held controller modifiers now reach pen and pointer input**: Shift, Control, Option, and Command held through a controller mapping are added to concurrent mouse and tablet events. This fixes apps such as Photoshop missing a controller-held Shift during Wacom strokes even though ControllerKeys still showed the mapping as held.

- **Held outputs stay correct across every routing boundary**: Disabling mapping, changing profiles or app-activated layers, disconnecting a controller, and quitting ControllerKeys now release active keys, modifiers, stick directions, and MIDI controls that no longer apply. An unchanged held mapping remains active across app-layer transitions, so Shift and similar held actions do not blink off when focus changes.

- **Beamdesk holds and previews follow the active source**: Hand inputs remain pressed until Beamdesk sends their matching release, so long-hold and layer mappings work at their configured duration. Disconnect and heartbeat expiry still release everything safely, dense hand meshes generate off the main thread, and a background Beamdesk connection no longer replaces an active physical controller’s preview.

- **Keyboard presets replace stale MIDI actions**: Applying D-pad or custom-stick keyboard presets now clears any previous MIDI CC primary action, and pending MIDI releases are flushed before ControllerKeys exits.

## [2.6.1] - 2026-07-21

### Added

- **Eight-way joystick actions**: Custom stick mode can split either joystick into eight equal directional sectors, including independent diagonal bindings. A small boundary buffer keeps a held action stable near sector edges, and the same eight directions are available in layers, chords, and sequences.

- **Interactive “Try Your Controller” onboarding**: A new first-run step shows the connected controller, lights buttons as they are pressed, and explains each binding so setup ends with a clear confirmation that everything works. The mapping engine stays muted during the test, preventing exploratory presses from triggering real actions, and pairing guidance appears automatically when no controller is connected.

- **Codex Micro controls from an Apple TV Siri Remote**: A new community profile turns a paired second-generation Siri Remote into a Codex Micro control surface for the ChatGPT macOS app. The clickpad supplies dial and stick input; remote buttons cover agent switching, Fast, Approve, Decline, Fork, push-to-talk, and Submit through an opt-in local shim and user-only socket.

- **Beamdesk hand microgestures**: Left- and right-hand Meta Quest microgestures from Beamdesk—four swipe directions plus thumb tap per hand—now enter the normal ControllerKeys mapping pipeline. They support profiles, layers, holds, chords, sequences, macros, and scripts, with a dedicated live hand visualization.

- **Developer power-user community profile**: Kevin’s sanitized daily profile is now available to import, with dense mappings for pointer and text control, window management, terminal work, screenshots, voice transcription, and DualSense Edge extras.

- **In-app feedback form**: Settings now includes a feedback form with categories, optional reply email and beta-testing opt-in. Submissions include basic app/device diagnostics, use email as a fallback when the feedback service is unavailable, and never include controller input or mappings.

### Changed

- **Profiles can be reordered**: Drag profiles in the sidebar to set their order; the new order is saved immediately.

- **Clearer privacy and trust controls**: Settings and documentation now accurately describe pseudonymous usage analytics, Gumroad sale-ID linkage on license activation, local-only input statistics, and feature-driven network activity. Disabling usage analytics now also disables Sparkle system profiling while preserving update and license checks, and the public license is standardized on PolyForm Noncommercial 1.0.0.

- **More descriptive accessibility actions**: VoiceOver labels and tooltips for editing, clearing, and deleting macros, chords, gestures, and scripts now include the affected item’s name.

### Fixed

- **Low-battery notifications no longer repeat continuously**: Each controller now alerts once at 20%, 15%, 10%, and 5% during a discharge cycle. Reconnecting the same controller does not re-arm an alert; charging above 25% or switching controllers starts a new cycle.

- **Universal Control relay status checks no longer risk hanging**: Tailscale process output is drained before waiting for the process to exit, avoiding a pipe-buffer deadlock during peer discovery.

## [2.6.0] - 2026-07-13

### Added

- **Oura Ring motion control**: ControllerKeys can now read an Oura smart ring as a controller—tilt your hand to steer the mouse, or route the same motion to scrolling, arrow keys, WASD, the D-pad, or four custom directional actions. A dedicated Ring tab (Settings → Ring) handles pairing plus a full calibration pass: orientation, invert X/Y, sensitivity, horizontal and left-hand boost for wide screens, deadzone, and smoothing, with Scan, Center, Pause Motion, and Forget Pairing controls. The ring auto-recenters when your hand drifts at rest so a stale neutral pose stops manufacturing phantom cursor drift, and the connection recovers on its own after Bluetooth drops or the stream stalls.

- **Oura Ring gestures**: Finger taps (single, double, triple, and five-tap), tap-and-hold, and directional flicks (up, down, left, right) register as bindable virtual buttons. Out of the box a tap left-clicks, a double-tap re-centers the ring, and a triple-tap toggles motion; remap any of them like a normal controller button. Gestures are recognized on-device by a Core ML classifier trained on labeled ring sessions, tuned to fire taps quickly while rejecting the hand-settle rebound that used to read as a phantom second tap.

### Changed

- **First-run onboarding requests Input Monitoring before Accessibility**: Granting Accessibility first could make macOS report input access as already granted without ever registering ControllerKeys in the Input Monitoring list, leaving you to add it by hand. The setup wizard now requests Input Monitoring first—pausing briefly so macOS finishes registering before System Settings opens the list—so the app appears on its own, and the manual-add fallback is spelled out as numbered steps.

### Fixed

- **No-controller chooser no longer drops rows after scrolling**: In a short window, scrolling the Buttons tab so the "No controller connected" chooser is partly clipped and then returning to the top could leave some controller-family buttons missing after SwiftUI refreshed the view. The chooser now uses an eager static grid instead of a nested `LazyVGrid`, so the small fixed set of controller buttons stays mounted and redraws reliably. Each pick also labels its console family (PS5, PS4, Switch, Xbox) under the name, so it's clear which layout you're choosing.

- **Live permission status stays current with more than one view open**: The permissions poller is now reference-counted, so closing one permissions view—like the first-run wizard—no longer stops the status pills in another open view (Settings → General → Permissions) from flipping to "Granted" the moment you toggle a switch in System Settings.

## [2.5.1] - 2026-07-03

### Added

- **Analog trigger precision control**: Use LT/L2, RT/R2, or either trigger as a continuous precision control for thumbstick and touchpad cursor movement. The deeper you pull, the slower the cursor moves, with sliders for minimum speed, trigger deadzone, and response curve. It is off by default and stacks with existing trigger button mappings instead of replacing them; the Joysticks settings UI now recommends RT/R2 first and warns when the selected trigger also has a button action or overlaps with left-trigger swipe typing.

## [2.5.0] - 2026-07-02

### Added

- **FPS / pointer-lock relative mouse mode**: Games that capture the mouse—browser FPS games, aim trainers, anything using the Pointer Lock API—need an endless stream of relative mouse motion, but stick aiming previously moved the real cursor to absolute screen positions, so aiming died at the screen edge and the cursor could escape the game onto the desktop. A new mode in Settings → Joysticks posts true relative movement while a game has the mouse captured: full 360° aiming, no edge stops, and the cursor stays pinned inside the game. Auto (the default) detects capture by watching for the game hiding the system cursor and switches back the moment it's released; Always is for dedicated per-app game profiles. One caveat: games that opt into raw input (`unadjustedMovement`) read the physical mouse hardware directly and can't see synthetic input from any macOS software—turn the game's raw-input setting off to aim with ControllerKeys.

- **Google Slides / PowerPoint community profile**: A presentation-remote profile with a Start Presentation button, so a controller can drive slide decks out of the box.

### Fixed

- **Controller switching is harder to break**: Handing control to a second connected controller now waits for the active controller to go quiet and return to neutral first, so a drifting stick or a held button can no longer yank control away mid-input. Haptic sessions are also invalidated on switch, so rumble queued by the previous controller no longer fires on the new one.

- **8BitDo Micro d-pad routes as a d-pad**: When macOS exposes the Micro's physical d-pad as a Direction Pad (Android mode), it now binds as real d-pad buttons instead of doubling as the left-stick fallback, matching what the mapping canvas shows.

## [2.4.0] - 2026-06-25

### Added

- **Independent left/right stick tuning**: Each analog stick now has its own sensitivity, acceleration, and deadzone, so you can keep one stick slow for pixel-precise aiming and the other fast to fling the cursor across a wide monitor—even with both sticks set to mouse mode. Previously the two sticks shared a single sensitivity, so tuning one changed the other. Set them independently in Settings → Joysticks.

- **Per-layer joystick overrides**: Any layer can now override a stick's mode and tuning while it's held, and anything you don't set falls through to your base settings—the same transparency model layers already use for button mappings. Hold a layer trigger to make the left stick fast and release for fine control, without touching the other stick. Configure them in the new Per-Layer Overrides section of the Joysticks tab.

### Fixed

- **Joystick deadzone and invert controls follow the selected mode**: The Deadzone slider and Invert Y toggle edited the scroll-mode field on the right stick and the mouse-mode field on the left regardless of which mode was actually selected, so they had no effect once a stick was switched away from its default mode. They now bind to the field the chosen mode actually uses.

## [2.3.0] - 2026-06-25

### Added

- **⌘K command palette**: A Spotlight-style jump bar — press ⌘K or the new toolbar button — to go straight to any section, controller button, or bound shortcut without walking the nested tab bar. Sections are searchable by what they do (typing "javascript" finds Scripts, "latency" finds Input), with arrow-key, Return, and Escape navigation.

### Fixed

- **Touchpad cursor lag and path replay**: Using the DualSense touchpad as a mouse could feel laggy and re-trace the path you just swiped under high-rate input — most noticeable through a Bluetooth-to-USB controller adapter, but reproducible wired too. Touchpad samples are now coalesced into a single net movement per drain, so a burst can no longer back up the input queue and replay the motion.

- **Expanded automation URL-scheme blocklist**: TriggerKit automation URL handling now also rejects `shortcuts`, `terminal`, `ssh`, `telnet`, `vnc`, `ftp`, `smb`, and `afp` schemes, closing local-execution and sandbox-escape vectors that the earlier `file` and system-scheme block didn't cover.

- **OBS WebSocket password no longer falls back to plaintext**: When Keychain storage failed, the OBS password used by automation commands was previously written to disk in plaintext as a fallback. It now fails securely and discards the password instead of persisting it unencrypted.

- **Accessibility labels for tooltip-only buttons**: Controls that previously exposed only a hover tooltip — the ⌘K command palette, Settings, Profiles, trial status, and several mapping panels — now carry VoiceOver accessibility labels.

## [2.2.1] - 2026-06-19

### Fixed

- **8BitDo Lite 2 Android-mode support**: Android mode now identifies as the Lite 2 instead of a generic controller, uses the corrected mini-map layout, keeps left-stick motion from falsely lighting D-pad actions, and reads the 8BitDo/Home logo button through raw HID when Input Monitoring is granted.

- **Launch crash when Bluetooth is off**: ControllerKeys no longer crashes at startup when Bluetooth is unavailable or powered off; battery monitoring now clears state safely when CoreBluetooth is not ready.

- **Unsafe automation URL schemes blocked**: TriggerKit URL handling now rejects non-web and system URL schemes so imported automations cannot launch arbitrary local handlers.

### Changed

- **Real controller names**: Controller surfaces now prefer product-specific names over generic GameController labels when a real product name is available.

- **Controller pairing guide links updated**: In-app pairing guide URLs now point at the ControllerKeys documentation pages, including the newly added controller guides.

- **Release test stability**: App-hosted XCTest now starts in a test-only scene so controller mapping and remote-mouse side effects stay out of the suite.

## [2.2.0] - 2026-06-17

### Added

- **Guided first-run permissions setup**: First launch now walks you through the macOS permissions ControllerKeys needs — Accessibility, Input Monitoring, and Bluetooth — one at a time, each with a plain-language explanation and a live status pill that flips to "Granted" the moment you toggle the switch, instead of firing every system prompt at once on launch. Accessibility (the fussy one) gets a drag-and-drop app-icon well so you can drop ControllerKeys straight into the Settings list without hunting through a file chooser, plus a Reveal-in-Finder fallback and troubleshooting help for stale permission state. Granting a permission instantly restarts the features that depend on it — no relaunch needed — and you can re-run the whole flow any time from Settings → General → Permissions. A banner appears if a permission is later revoked.

- **Anonymous, opt-out usage analytics**: Now that ControllerKeys is distributed free through GitHub and Homebrew, the app sends a small anonymous ping — app version, macOS version, and Mac type — so I can see how many people use it and which versions to keep supporting. There's no account, no name, and no controller input or profile data involved, and your IP address is never stored. You can turn it off any time in Settings → General → "Share Anonymous Usage Data"; the privacy policy lists exactly what's sent.

### Changed

- **Local Network permission is no longer requested at launch**: The cross-Mac Remote Mouse relay now asks for Local Network access only when you actually set it up (or if you've already paired two Macs) — so if you never use that feature, you're never prompted for it.

- **More VoiceOver labels in the automation editors**: Icon-only buttons in the macro library, automation program editor, and modifier-set editor now carry accessibility labels for screen-reader users.

## [2.1.1] - 2026-06-16

### Fixed

- **Window no longer breaks when no controller is connected**: With nothing paired, the "No controller connected" pairing card could push the Buttons tab past the window height — the layout overflowed and shoved the toolbar and tab bar off the top edge while the controller diagram collapsed. The Buttons tab now scrolls when its contents don't fit and the diagram keeps a usable minimum size, so the toolbar and tabs always stay in place.

- **Blocked unsafe URL schemes**: Website and quick-link actions now open only `http`/`https` URLs, so a crafted or imported profile can't use them to launch arbitrary system handlers (e.g. `file://` or system-preference panes).

### Changed

- **Layer toolbar adapts to narrow windows**: The Base / layer / Add Layer / Swap / Cursor Hints / Stream pills are now a fixed height — labels no longer wrap to a second line and grow tall — and they collapse to icon-only buttons when the row gets too narrow. Layers keep their colored activator badge so they stay distinguishable, and tooltips name every icon.

- **Tooltips and VoiceOver labels for icon-only buttons**: Icon-only controls across the Buttons tab, community profiles, and the sequence editor now carry hover tooltips and accessibility labels.

- **Hardened automation handling**: Macros and automation programs are validated and migrated more strictly, with cleanup policies kept in sync between the editor and the runtime — reducing the chance of a malformed automation misbehaving.

## [2.1.0] - 2026-06-15

### Added

- **14-day free trial with license unlock**: ControllerKeys now opens as a 14-day free trial with full functionality — no account needed. A first-launch welcome explains the trial and lets anyone who already purchased on Gumroad paste their license key to activate immediately. When the trial ends, controller mapping pauses (the rest of the app stays usable) until a license is entered; activation verifies against Gumroad and then keeps working offline, and the trial clock is stored in the login keychain so it survives reinstalls. License status, activation, and a buy link live in Settings → General.

- **Automatic updates**: ControllerKeys can now update itself — it checks for new versions in the background and installs them with your approval, with a "Check Now" control in Settings → General. Updates are cryptographically signed (EdDSA) and notarized, so only genuine builds are ever installed.

- **Show/hide the profile sidebar with ⌘B**: The profile sidebar is now shown by default and toggles with ⌘B (the shortcut hint appears next to the menu item). Hiding it persists until you show it again.

### Changed

- **Apple-style Settings**: Settings was rebuilt from one long scrolling form into a System Settings-style sheet — a sidebar of categories (General, Appearance, Layout, Controllers, Remote Mouse, About) with the selected category's controls shown on the right.

- **Reworked toolbar and mapping toggle**: The connection status (status light and controller name) moved to the right side of the toolbar, next to a redesigned mapping toggle — a high-contrast filled pill ("Mapping On" / "Trial ended") that replaces the previous low-contrast accent-on-gray text.

- **More room for the controller map**: Tightened the toolbar, tab bar, and Buttons-tab header so the controller diagram sits higher and renders larger. The Timeline strip is now optional — hide it from the Buttons tab and restore it from Settings → Layout.

### Fixed

- **Stream and Cursor Hints toggles**: These buttons now reliably reflect their on/off state. Previously the highlight could stick after toggling because the underlying preference wasn't observed by the view.

## [2.0.1] - 2026-06-14

### Added

- **Profile switch action**: System-command mappings can now switch directly to another ControllerKeys profile. The action is available across the mapping editor surfaces and is treated as an internal profile action instead of a shell/webhook command.

- **Controller Connection Guides window**: Pairing help now has a dedicated guide window with controller-specific minimaps, reachable from the no-controller pairing hint and the menu bar.

### Changed

- **8BitDo documentation and marketing assets**: The README set and screenshot pipeline now include the 8BitDo Zero 2 and Micro, with the 8BitDo section rewritten to focus on why the tiny-controller support matters in practice.

- **Icon-only control accessibility**: Added missing accessibility labels and tooltips to several toolbar, layer, sidebar, and stream-overlay controls.

### Fixed

- **Configure-button sheet scrolling**: Scrolling inside a Buttons-tab configuration sheet no longer leaks through to the underlying buttons canvas. Canvas two-finger panning now only handles scroll events from the actual canvas window and ignores attached sheet windows.

- **Universal Control secret storage hardening**: The relay no longer falls back to storing shared secrets in UserDefaults when Keychain persistence fails.

## [2.0.0] - 2026-06-13

### Added

- **Shared macro library across TriggerKit apps**: Macros are no longer trapped inside a single ControllerKeys profile. Bindings can now pull from a shared, per-user macro library (`~/Library/Application Support/TriggerKit/macros.json`) that the same library editor in the Macros tab edits in place, and any binding surface — buttons, chords, sequences, gestures, layers, the command wheel — can reference a shared macro through a new **Shared Library** section in every macro picker. Edits to a library macro propagate live to every profile that references it; exported and community profiles stay portable because each referenced program is snapshotted into the profile, and an intentionally-emptied live macro does nothing rather than resurrecting its snapshot. This is the first feature that lets a macro you build in one TriggerKit app show up in another, and it leads the 2.0 bump.

- **Small 8BitDo controller support (Zero 2, Micro, Lite 2, Lite SE)**: These tiny pads impersonate first-party controllers over Bluetooth — the Zero 2 and Micro clone a Pro Controller or DualShock 4 with no analog stick, funneling their physical D-pad through a phantom left-stick axis that macOS mis-calibrates (right often registered as left). ControllerKeys now reads the raw HID reports directly to recover the D-pad correctly on every reconnect, synthesizes the Micro's Home button (which macOS otherwise swallows), and ships product-accurate Buttons-tab previews traced from the official renders for all four pads. A behavioral stickless-clone detector — a real analog stick always sweeps through intermediate magnitudes, while a clone snaps center-to-full — distinguishes the impostors from genuine hardware, so real controllers are never affected. A new **D-Pad** stick mode lets any stickless pad act as a proper D-pad, and because the d-pad feeds the stick axis its mode dropdown also offers Mouse and Scroll — so the pad can drive the cursor or wheel directly. Stickless previews drop the controls these pads don't have (no analog sticks, and no triggers on the Zero 2), relabel the shoulders to match the hardware (L/R, plus L2/R2 on the Micro), and render the 8BitDo home button with its own logo.

- **Redesigned controller previews with photo-traced silhouettes**: The Buttons-tab controller graphic and the stream overlay were rebuilt from generic blob bodies into product-accurate previews for every supported controller — Xbox, Elite Series 2, DualSense, DualSense Edge, DualShock 4, Switch Pro, Steam Controller, the four small 8BitDo pads, and the Siri Remote. Bodies are traced from product photos at their true aspect ratios with per-model materials (carbon black, PlayStation white with light bars, the DS4 light bar, charcoal Pro), controls sit at their real hardware locations, and back paddles render with connector-line anchors — four metallic blades on the Elite, two on the DualSense Edge, four rear grips on the Steam Controller. Face buttons now follow each family's printed letters in their physical diamond, the stream overlay follows the connected controller type instead of being hardcoded to Xbox/PlayStation, and the whole set is backed by a documented photo-trace-to-Swift process so new controllers land at the same quality.

- **Pannable, location-anchored zoom on the buttons canvas**: The mapping canvas used to only zoom around its center. Now you can drag anywhere on empty canvas or a card background to pan, pinch-zoom is anchored at your fingers so the content under them stays put while the scale changes, and two-finger scroll pans directly. Button taps and drag-to-swap still win on the controls themselves. Double-click empty canvas or press Cmd+0 to re-center and reset the scale, and the pan offset is clamped so the canvas can't be flung out of view.

- **Pairing instructions when no controller is connected**: With no controller connected, the Buttons tab now shows a pairing-hint card above the canvas instead of silently rendering a default layout. With no specific model picked, it's a "No controller connected" chooser with a chip for every controller family that auto-connects the moment a controller enters pairing mode; pick a chip and it jumps straight to that model's steps. For a specific preview, the card shows step-by-step Bluetooth pairing for that exact controller, a wired/USB note, model tips, native-support caveats, and "Open Bluetooth Settings" / "Full Guide" buttons. Localized into German, Japanese, and both Chinese variants.

- **Controller layout preview picker**: A new layout menu above the input log lets you manually choose which controller layout the Buttons tab previews — handy for authoring a profile against a controller you don't have in hand. Layouts that match a currently-connected controller are marked, your pinned choice now persists across relaunches, and a small inline note warns when the layout you're previewing doesn't match anything connected.

- **Descriptor-aware SDL fallback and Controller Support Dump**: The generic-HID fallback now validates each SDL controller-database row against the live macOS HID element layout — non-macOS rows are only borrowed when every element they reference actually exists, duplicate database rows per controller are scored independently with later rows winning ties (matching SDL override order), and borrowed-mapping provenance like "SDL Windows fallback" is surfaced in the toolbar and menu bar. A new **Controller Support Dump** (Help menu, plus the no-controller toolbar/menu-bar entry points) exports an AI-prompt markdown alongside a raw HID layout JSON — with no serial numbers or location IDs — to make bringing up an unrecognized controller a copy-paste away.

### Changed

- **Macro execution now runs through the TriggerKit runtime**: Macros are converted to TriggerKit automation programs at execution time and run through the shared runtime instead of the app's own executor. Behavior is held identical — concurrent macros, continue-on-step-failure, the https-only link allowlist, and shell/webhook/OBS handling all carry over and are pinned by behavior tests — but macros now run off the main actor (a regression had inadvertently serialized them onto the UI run loop), held key/mouse/modifier presses replay their releases in reverse on any abnormal exit so a cancelled mid-sequence macro can't leave something stuck down, and emoji/flags/ZWJ sequences type correctly. The controller hot paths (button-to-key, joystick-to-mouse) are untouched.

- **Battery indicator hidden when no battery is reported**: Many controllers expose no battery level to macOS — notably the small 8BitDo pads in D-input mode, which are Bluetooth-Classic HID gamepads with no battery service of any kind. The preview now renders nothing in that slot instead of a permanent "?" gauge that read as broken. Controllers that do report battery are unaffected.

- **Marketing and documentation refresh**: All screenshots and demo GIFs were regenerated through a new reproducible capture pipeline, the German and Japanese READMEs were added (bringing the README to a four-language switcher), and website links now point at the live marketing page. None of this changes app behavior.

- **Test coverage and internal cleanup**: The shared-macro wiring, stickless-clone detector, macro executor contract, and the v1.9.3 audit fixes all gained regression tests, and several large source files were split into focused component files with no behavior change.

### Fixed

- **Apple TV Remote battery never showed**: The Siri Remote serves a standard battery service, but its Bluetooth name is a bare serial number, so the name-matching battery monitor never identified it. The monitor now accepts a connected serial-named peripheral while an Apple TV Remote is the active controller (resetting on disconnect so nothing else is misidentified), and the remote's mini preview and the menu-bar badge now show its battery level like every other controller.

- **Swipe-typing debug log growing unbounded**: Release builds were writing a `~/swipe_debug.log` file in the user's home directory that grew without limit. That logging is now gated behind DEBUG builds, and a few force-unwraps in the swipe-typing and indicator paths were replaced with safe lookups.

## [1.9.3] - 2026-06-09

### Added

- **Magicsee R1 controller mapping**: Generic HID fallback now recognizes the Magicsee R1 on macOS and maps its face buttons, triggers, sticks, Back, and Start controls through the SDL controller database.

### Fixed

- **Raw HID controller reliability**: ControllerKeys now filters generic HID input to controller collections when available, ignores stale fallback timers after disconnect, handles device-open failures without phantom controllers, resets stale controller-type flags between detections, and normalizes CRC-bearing SDL GUIDs so more database mappings resolve correctly.

- **Universal Control relay and input-state hardening**: Relay sends now recover from terminal connection failures, bound replay protection per peer, avoid redundant 120 Hz UI-state echoes, and keep hot-path handoff settings cached. Joystick ticks no longer hold mapping locks across network sends, haptics, or re-entrant button handling.

- **Text input and persistence edge cases**: Text typing now preserves full UTF-16 sequences such as emoji, pasteboard writes happen synchronously to avoid stale clipboard races, and queued profile/config saves flush during app termination.

### Changed

- **Test and CI coverage**: Added a GitHub Actions macOS test workflow, split the large test file into focused suites, added Magicsee R1 regression coverage, and made benchmark tests opt-in.

## [1.9.2] - 2026-06-08

### Fixed

- **Off-brand controller detection**: ControllerKeys now falls back to raw HID for controller-shaped devices that are missing from macOS GameController, including generic Bluetooth Low Energy gamepads and devices with known SDL vendor/product mappings. This lets many inexpensive third-party controllers appear as mappable controllers instead of showing "No controller."

- **Generic HID mapping coverage**: Fallback controllers now handle common D-pad hat encodings, version-zero and all-platform SDL controller database matches, trigger axis polarity, and axis-backed button polarity so more nonstandard controllers map their sticks, triggers, buttons, and D-pad correctly.

- **Generic HID false-positive guards**: The fallback path avoids inferring mouse-style HID devices as controllers, ignores non-HID controller database GUID rows when building vendor/product matches, and prefers macOS mappings when duplicate SDL GUIDs exist.

## [1.9.1] - 2026-06-08

### Added

- **Per-action scroll tuning**: Scroll Up / Down / Left / Right actions now carry their own speed and acceleration settings. Ordinary buttons, D-pad directions, and custom stick-direction mappings can all scroll smoothly while held, without relying on the global stick scroll settings.

- **Left/right modifier mapping support**: Modifier mappings can distinguish left and right Command, Option, Shift, and Control keys. Capture, keyboard visual selection, profile storage, macro execution, and Universal Control relay frames now preserve the selected physical side instead of collapsing everything to "any" modifier.

- **Shared keyboard profile settings**: On-screen keyboard profile settings now round-trip through profile storage, making keyboard-related profile choices visible and persistent alongside the rest of the active profile configuration.

### Changed

- **ControllerKeys config path now follows XDG-style storage**: The default config file moved to `~/.config/controllerkeys/config.json`, while legacy `~/.controllerkeys/config.json` and `~/.xbox-controller-mapper/config.json` remain readable for existing installs.

- **Scroll event plumbing cleanup**: Scroll delivery now routes through a typed `ScrollEvent` path, which keeps joystick, touchpad, button, relay, and zoom-related scroll behavior consistent.

- **UI accessibility and performance polish**: Added missing tooltips/accessibility labels to icon-only controls across mapping, keyboard, macro/script, command wheel, linked app/controller, and swipe typing surfaces. Date/ISO formatter use, favicon reads, visible-tab selection, and swipe custom-word checks were tightened to reduce avoidable work.

### Fixed

- **Universal Control shared-secret storage**: The relay shared secret now stays in Keychain instead of insecure local storage. Relay setup also handles Keychain persistence failures, gates key-event encoding more defensively, and clears remote-input grace state when a handoff is cancelled.

- **Custom scroll mappings**: Mouse-style scroll actions are available as first-class mappings, custom stick-direction scroll bindings repeat while held, diagonal custom direction keys are preserved, and smooth-scroll timers are cancelled when a chord resolves so a scroll button does not leak scroll events into its chord action.

- **Keyboard modifier side persistence**: Side-specific keyboard modifier selections now survive save/load and relaunch, including profile settings and keyboard visual state.

- **Mapping editor header wrapping**: Primary action section titles such as "Primary Action" no longer wrap into multiple lines when keyboard/mouse panels are collapsed.

- **Stream Deck import safety**: Stream Deck profile import now validates unzip process arguments to prevent argument injection through crafted archive paths.

## [1.9.0] - 2026-05-31

### Added

- **Apple TV / Siri Remote support**: ControllerKeys now recognizes the 2nd-generation Siri Remote (and other Apple TV remotes paired to your Mac over Bluetooth) as a first-class controller. The clickpad reports both touch and physical click, the surrounding D-pad ring maps to the four cardinal directions, and the side controls — TV/Home, Back, Play/Pause, Siri, Power, Mute, and the volume rocker — all show up as individually mappable buttons with their Apple-Remote labels (Clickpad / OK / ▶ / ← / TV) instead of Xbox names. A dedicated tall remote preview replaces the controller graphic when the remote is active, with the larger center clickpad target everyone keeps trying to tap. Wake from sleep automatically tears down and re-establishes HID monitoring after a short delay so the remote keeps working without a relaunch. The remote runs entirely over raw IOKit HID — no Apple TV or Home app required — and the new mic-research note documents why true Siri-button voice capture stays out of scope for now.

- **Clickpad edge scroll for Apple TV Remote**: New Touchpad settings section (visible only when an Apple TV Remote is connected) exposes an **Edge Scroll** toggle and **Scroll Speed** slider. Dragging your finger around the outer ring of the clickpad scrolls the foreground app in the same iPod-wheel motion the remote already uses on tvOS. Once a circular scroll gesture starts, ownership latches to scroll for the rest of the touch — brushing back through the center no longer flips the gesture back into mouse movement mid-stroke. Lift your finger to release the latch and the next touch can drive the cursor again.

- **Script names on chord rows**: Chords (and their preview rows in community profile imports) bound to a script now show the script's name in the active-chords overlay and the chords list, matching how macros already display. Previously a script-backed chord showed a generic action string, making it hard to identify what a chord actually did at a glance.

### Changed

- **Steam Controller gyro aiming feel**: Reworked focus-mode gyro aiming on the Steam Controller. Horizontal gain now uses a Steam-specific boost so left/right turns feel proportional to vertical tilt, the 1-Euro smoothing filter is bypassed in favor of the raw rate (the Steam Controller's IMU is clean enough that smoothing only added input lag), and the default sensitivity multiplier moved from 2.0 to 2.4 so the cursor actually reaches edges of a 5K display in a single sweep. Pair this with the haptics fix below for a noticeably tighter aim experience.

- **Floating panel for Mac-to-Mac pairing code**: The "show pairing code" flow no longer pops a blocking `NSAlert.runModal()` that activated the app and stole controller-mouse routing for the duration. The pairing code now appears as a nonactivating floating toast panel with a dismiss button (Escape works too), and pairing-result errors are surfaced inline in the Universal Control settings panel instead of as a follow-up alert. Controller-driven pointer input keeps routing the whole time, so you can finish a handoff or hand the pairing code off to a peer without the host Mac going inert.

### Fixed

- **Stuck Steam Controller gyro drift on focus-mode entry**: Entering focus mode while gyro aiming was enabled would re-apply stale accumulated motion samples and a stale 1-Euro filter state, so the cursor lurched in the direction of the last gesture and then drifted until the bias re-converged. Focus-mode entry now clears accumulated rates, resets the smoothing filter, and re-runs the Steam Controller bias calibration. The calibration itself is deferred ~110 ms past the focus-entry haptic so the buzz doesn't contaminate the new zero-rate baseline.

- **Touchpad click-induced cursor jitter on Steam Controller and Apple TV Remote**: A physical clickpad press on either device tended to shift the finger 1–2 mm in the moment the switch actuates, which the cursor would faithfully report as movement. Both pipelines now arm a short suppression window on click-down: tracked finger motion under the click-movement threshold is ignored until the user either lifts the finger or moves far enough to clearly be a drag. One physical click stays one click in place, instead of one click plus a small involuntary nudge.

- **Apple TV Remote volume and Mute keys colliding with Mac keyboard media keys**: The previous Apple TV Remote system-event suppression was overly broad — it dropped Volume Up / Volume Down / Mute / Power even when those events originated from your Mac's keyboard, because the suppression check didn't require correlation with an actual remote HID button report. Suppression is now gated on either an active Apple TV Remote system key or an explicit short-lived correlation timer set when the remote itself fired the key. Keyboard media keys pass through normally, while the remote's volume rocker keeps suppressing the duplicate macOS HID volume event it would otherwise generate.

- **Elite Series 2 paddles in layer activators, mapping resolution, and the controller preview**: P1–P4 paddles are now treated as edges of the same logical control as the equivalent DualSense Edge paddle/function button: layer activators bound to a paddle fire when the physical Xbox paddle is pressed, the controller preview lights up the right paddle slot, mapping lookups fall back through the logical equivalent so a profile authored against `leftPaddle` still works on Xbox Elite, and the swap-mode logic recognizes the held button. Previously paddles could silently fail to trigger their bound action depending on how the binding was authored.

- **Controller mouse motion stuck after edge-handoff handshake**: When the Mac-to-Mac relay was activating, the local cursor would briefly post off-screen `CGEvent` positions to "feel out" the handoff edge, which could trigger WindowServer / Universal Control edge-routing latency and leave the local cursor feeling stuck for a beat. Local mouse posting now always clamps to screen bounds, and movement is only routed to the remote once the remote has confirmed it has the cursor — closing the brief dead zone between handshake start and confirmation.

- **Pairing-code prompt could not be dismissed**: The new floating pairing-code panel didn't accept mouse or keyboard input — it was `ignoresMouseEvents = true` with no close affordance, so the only way to dismiss it was to wait out the 60-second timer. The panel now accepts key focus, has an explicit close button, and binds Escape to dismiss.

## [1.8.3] - 2026-05-28

### Changed

- **README refresh**: Updated the English and Simplified Chinese READMEs to reflect recent ControllerKeys features, including Steam Controller support, realtime input mode, linked controllers, profile snapshots, Mac-to-Mac relay, grouped navigation, localized UI coverage, and expanded controller support.

### Fixed

- **Mac-to-Mac relay edge handling**: Controller-driven local cursor tracking now stays clamped in-bounds at display edges, so edge movement no longer builds hidden overshoot or feels sticky. Plain mouse movement can still post past an edge when no configured relay handles it, preserving normal macOS handoff behavior.

- **Bidirectional Mac-to-Mac handoff**: Removed the Mac Studio receiver-only hostname heuristic. Any paired Mac can now both receive remote pointer input and initiate handoff back to its peer.

- **Remote pairing code entry**: Widened the six-digit pairing-code field so the full code stays visible while entering the final digit.

- **Remote handoff cursor visibility**: Remote pointer handoff now avoids over-balancing cursor show/hide repairs after on-screen keyboard navigation and keeps portal overlays below screen-saver level, preventing an invisible-but-hovering cursor during bidirectional controller sessions.

## [1.8.2] - 2026-05-27

### Added

- **Realtime input latency mode**: New per-profile Input section under Hardware. Realtime mode sends simple key mappings as key-down on press and key-up on release, bypassing the normal chord window for buttons that are not part of chords. Double-tap, long-hold, repeat, and chord mappings stay on the standard timing path so advanced interactions keep their existing behavior.

- **Linked controllers**: Profiles can now bind to the currently connected controller and auto-activate when that controller connects. Linked Apps keep precedence over Linked Controllers when the frontmost app has its own linked profile, matching the UI copy in the linked-controller sheet.

- **Profile sidebar status indicators**: Profile rows now show small Linked Apps icons next to the profile name, plus compact badges for realtime input mode, linked controllers, custom profile icons, and the default profile.

- **Steam Controller support**: ControllerKeys now detects the Steam Controller over raw HID without requiring Steam to run. The app parses Steam Controller buttons, sticks, triggers, grip buttons, battery reports, haptics, gyroscope motion, and both square touchpads directly, while ignoring the duplicate macOS GameController route so inputs are not double-processed.

- **Steam Controller preview and touchpad mapping UI**: The Buttons tab now has a dedicated Steam Controller preview layout with symmetric sticks, physical D-pad/face-button placement, a Steam-logo system button, a three-dot menu/share glyph, and live touch points on both square touchpads. Steam touchpads can run in Whole Pad or Quadrants mode; in Quadrants mode, each pad splits into four independently mappable click/touch regions.

- **Steam Controller gestures and feedback**: Steam Controller touchpads now support two-pad pinch-to-zoom, touchpad haptics, gyro aiming, and gyro gesture mappings through the same mapping and focus-mode systems used by other controller families.

### Changed

- **Input latency mode comparison**: The profile Input section now compares Standard vs Realtime modes more explicitly, including the tradeoff that Realtime is lower-latency for simple held key mappings while Standard keeps the timing window needed for chords, double-tap, long-hold, and Repeat while held behavior.

- **Steam Controller button presentation**: Steam-specific button icons now render in mapping rows, chord/sequence editors, active lists, the input timeline, and the controller preview instead of falling back to Xbox labels.

- **Steam Controller touchpad feel**: Touchpad movement, click movement thresholds, swipe typing, and two-pad pinch sensitivity were tuned for the Steam Controller's noisier square pads. Swipe typing now uses the normal cursor path by default and only switches to the swipe cursor while the user holds left click.

- **AnKing community profile docs**: Clarified which bindings are stock Anki, which are AnKing notetype cloze controls, and which still depend on contributor-specific addons.

- **Monterey compatibility triage**: Added an audit note for macOS 12 support, including known SwiftUI blockers and a legacy-build decision gate.

### Fixed

- **Held diagonal movement mappings**: WASD/arrow-key stick presets and D-pad presets now hold independent cardinal keys instead of treating directions as mutually exclusive taps, so diagonal movement works smoothly in games such as Factorio.

- **Steam Controller detection and default command suppression**: Steam Controller input is now owned by the raw HID path, avoiding the duplicate GameController path and suppressing stray default commands such as the left menu/select button sending Tab alongside its mapped ControllerKeys action.

- **Steam Controller scroll direction and lizard-mode handoff**: Touchpad scroll inversion settings now cover PlayStation and Steam touchpads, Steam left-pad horizontal panning follows the expected webpage-pan direction, Steam input is held back until lizard mode is actually disabled, and ControllerKeys keeps macOS' "ignore built-in trackpad when mouse is present" behavior disabled so the Steam Controller puck does not disable the built-in trackpad.

- **Steam Controller touchpad click/tap reliability**: Physical touchpad clicks now debounce press bounce, delay release through click wobble, suppress nearby tap dispatch, and ignore click-induced thumb drift so one physical click stays one mapped click even when the finger moves slightly.

- **Steam Controller two-pad pinch isolation**: While both pads are actively participating in a pinch gesture, single-pad cursor movement, scrolling, and touchpad actions are latched out. Resting one finger on one pad while using the other pad still works.

- **Steam Controller cursor and gyro behavior**: Steam touchpad deadzones and click thresholds reduce cursor jitter while resting a thumb or holding a window. Gyro aiming now handles horizontal movement more consistently, the purple focus-mode ring follows the gyro-driven cursor, and gyro gestures use the Steam Controller's raw gyro scale so turn left/right and tilt forward/back trigger at usable sensitivity.

- **PlayStation linked-controller ambiguity**: DualSense, DualSense Edge, and DualShock 4 identity matching now avoids binding a profile to the wrong physical controller when multiple PlayStation HID devices are present. Mixed DualShock 4 + DualSense setups now filter HID candidates to the active controller model before showing or binding the current controller. When the app cannot prove the matching HID interfaces belong to one physical controller, PlayStation-only HID extras such as PS, mic, and Edge buttons are disabled until the ambiguity clears.

- **Script execution cleanup**: Script runs now clear JavaScriptCore exception state and cancel timeout timers via deferred cleanup, reducing stale-state risk after script errors or timeouts.

- **Test-suite side effects**: App startup skips live update checks, battery monitoring, Universal Control relay listening, and stream-overlay restoration while running unit tests.

## [1.8.1] - 2026-05-14

### Added

- **Per-layer stick mode override**: Each layer can now override the **Mouse / Scroll / WASD / Custom** mode of either stick, independent of the profile-level default. Edit a layer in the Buttons tab and pick a mode from the inline dropdown on the stick — that choice applies only while the layer is active; release the activator and the base mode resumes. A new **Inherit from Base** menu item drops the override; inherited values render in italic so it's obvious which stick is layer-scoped vs. profile-scoped. Addresses [#14](https://github.com/NSEvent/xbox-controller-mapper/issues/14) — previously the inline mode dropdown silently wrote to profile-level state regardless of which layer was being edited, so customers swapping `Mouse`/`Scroll` per layer found the change leaking to all layers. Profile-level mode still lives in the Joysticks tab; the rest of the joystick tuning (sensitivity, deadzone, acceleration) stays profile-level for now and can move per-layer later if anyone asks.

- **Inert direction-binding warning**: When a layer (or the base) has custom stick-direction button mappings but the effective stick mode for that side isn't Custom — i.e. the bindings won't fire — a small orange warning appears next to the stick's mode dropdown explaining that switching to Custom is required. Prevents a silent-no-op confusion that's easy to land in after toggling mode away from Custom.

- **Layer-aware controller minimap**: The controller minimap now shows a compact `BASE` / `LAYER <name>` chip and outlines layer-specific overrides in that layer's color on both the mapping tiles and the physical controller controls. Face buttons, sticks, shoulders, D-pad directions, system buttons, and touchpad regions all pick up the same color language, making it easier to see what the current layer changes at a glance.

- **Menu bar battery badge**: The menu bar popup now shows the connected controller's battery level in the header, matching the main window's known/unknown battery policy.

### Changed

- **Main window tint default**: The main window background tint now uses a softer dark gray with a higher default opacity, improving contrast over the liquid-glass backdrop while avoiding a flat black pane.

### Fixed

- **Xbox battery notification race**: Xbox controllers no longer briefly report an unverified `0%` battery level when they first connect. ControllerKeys now waits for the Bluetooth Battery Service reading before showing battery state or firing low-battery notifications, so the app and notification agree. Closes [#18](https://github.com/NSEvent/xbox-controller-mapper/issues/18).

- **Elite Series 2 stale Guide recovery**: Centralized stale Guide-button recovery across the Elite helper and controller service callback path so missed release callbacks do not leave Guide stuck after routing handoffs.

## [1.8.0] - 2026-05-13

### Added

- **Universal Control-style remote mouse relay between Macs**: New Settings → Universal Control panel lets you pair two ControllerKeys-running Macs by exchanging a one-time pairing code. Once paired, push your controller's cursor against the configured screen edge to seamlessly hand off mouse, keyboard, and *button-mapped actions* to the second Mac — the receiving Mac runs the actions against its own active profile, so a chord that opens Finder on the host opens Finder on the remote. Reverse handoff brings the cursor home. Pairing is local-network only (private/link-local IPv4/IPv6, Tailscale `100.64.0.0/10`, localhost), every frame is HMAC-SHA256 authenticated with a Keychain-stored shared secret, and oversized/replayed/tampered frames are dropped. Portal indicators on both screens light up when the cursor enters or returns through a handoff zone, swipe typing and on-screen overlays relay through the same channel, and the receiving cursor stays visible whether or not the remote app is frontmost. See `SECURITY.md` for the full threat model — this is the first feature in the app that touches the network and it is deliberately conservative.

- **Custom stick direction mappings (WASD / Arrow keys / anything else)**: Set either stick's mode to **Custom** in the Joysticks tab and each of its 8 directions (4 cardinal + 4 diagonals) becomes a real `ControllerButton` you can bind from the controller graphic. One-click presets seed the four cardinal directions with WASD or Arrow Keys; from there you can override individual directions, add long-hold/double-tap variants, or chain them into chords and sequences — stick directions are now first-class buttons everywhere a regular button is. Replaces the old hard-coded `wasd` / `arrowKeys` stick modes, both of which auto-migrate into Custom mode with the matching preset applied.

- **Profile snapshots and undo via new History tab**: ControllerKeys now silently snapshots your full configuration before every destructive operation (deleting a profile, importing a profile, restoring an earlier snapshot). The new global **History** tab lists snapshots with their trigger reason and lets you restore any of them — the restore itself is snapshotted first, so undoing is itself undoable. Snapshots live at `~/.controllerkeys/snapshots/` (capped at 20, separate from the existing 5-deep auto-backup ring) and the History tab live-updates when a new snapshot lands instead of waiting for a tab switch.

- **Profile-import safety prompts (replaces the shell-command blocklist)**: When you import a profile — community, file, or Stream Deck — that runs any shell command, opens any script, or fires a webhook with a shell follow-up, a new sheet lists every code-execution surface verbatim (button context, macro step, layer long-hold variant, webhook on-success/on-error commands, embedded macro `KeyMapping`s, etc.) and requires an explicit **Import Anyway** confirmation. Replaces the prior 40+ regex blocklist in `SystemCommandExecutor`, which gave false confidence — every syntax-level shell filter is trivially bypassable via `eval`, process substitution, or `IFS=`, so the right place for a code-execution policy is informed consent at the import boundary, not pretend-sandboxing at execution time. The auditor walks every binding type (chords, sequences, gestures, layer mappings with their long-hold and double-tap variants, macro `.press`/`.hold` steps and their embedded mappings, command wheel actions, touchpad regions, scripts) with compiler-enforced exhaustiveness, so adding a new binding type can't silently bypass it.

- **Community profile setup guides**: Community profiles can now ship a `<name>.md` sidecar alongside their JSON, and the preview panel renders it inline above the mappings list — full block-level markdown (headings, GFM tables, fenced code blocks, lists, blockquotes), with a copy button on every code block (1.5-second green-checkmark confirmation) for the inevitable `defaults write` / Anki snippet / shell incantation users would otherwise transcribe by hand.

- **Anki - AnKing (USMLE) community profile**: Three-layer profile for medical students reviewing Anki decks with the AnKing Overhaul note type. Base layer covers review (Again/Hard/Good/Easy on the face buttons), shift layer 1 handles productivity, shift layer 2 jumps directly to First Aid / Sketchy / Pathoma / etc. sections via Opt+Shift+digit chords consumed by a small JS snippet pasted into the Back Template. Works on Xbox, DualSense, and DualShock 4. Contributed by `anonrandomdoc` on Discord. The sidecar markdown setup guide documents every Anki-side prerequisite — without it, Layer 2 fires keystrokes Anki has no handler for.

- **Redesigned main window navigation with grouped tabs**: Tabs are now organized into four nav groups — **Map** (Buttons / Chords / Sequences / Gestures), **Automate** (Macros / Scripts / Wheel / Keyboard), **Hardware** (Joysticks / Touchpad / LEDs / Microphone), and **Activity** (Stats / History) — with the group switcher above the per-tab row. Each tab also gained an SF Symbol icon, and the input log was rebuilt as a compact "Timeline" strip with a placeholder state when no presses have happened yet. Considerably less to visually parse when you're in a tab you haven't used before.

- **Hide individual sections in the Buttons tab**: New Settings toggles let you hide the input log, mapped chords/sequences/gestures lists, or the touchpad regions section from the Buttons tab. The controller graphic and tab bar always stay visible — only list-style sections are hideable.

- **Window background opacity setting**: New Settings → Appearance slider controls how opaque the main window's dark tint is over the liquid glass background. Addresses the issue where the window picked up too much color from underlying apps, making content harder to read. Defaults to 30% (mostly glass, with enough tint to dampen color bleed-through); drag it to 0% for pure liquid glass or 100% for a fully opaque dark background. The previous `Color.black.opacity(0.92)` tint had been placed behind the visual effect view in the ZStack so it never actually rendered — now layered on top so the opacity is meaningful.

### Changed

- **Shell-command blocklist removed in favor of informed consent**: `SystemCommandExecutor`'s 40+ regex `dangerousShellPatterns` and `validateShellCommand` are gone. Shell commands run as the user with full permissions, so any syntax-level filter is bypassable; the new import-time safety prompt is where the actual policy now lives. The only remaining execution-time check is "command must not be empty."

- **Atomic file writes preserve symlinks**: Every code path that writes config, profiles, snapshots, backups, swipe-typing model state, favicon cache, scripts, and debug logs now resolves symlinks before writing. Previously, `Foundation.write(to:atomically:)` would replace the symlink with a regular file at the link's path — fine for normal users, but it broke setups where `~/.controllerkeys/config.json` was symlinked into a dotfiles repo or cloud-synced folder. All writers route through a single `AtomicFileWriter` helper now, so this stays consistent.

### Fixed

- **Elite Series 2 paddle handling restored after the BLE refactor**: The 1.7.7 BLE work that fixed Guide-button crosstalk also broke paddle reporting on the same firmware — paddle bits were being read against the old 11-button descriptor offsets. The Elite helper now enumerates each device's HID descriptor at connection time, caches whether it has extended buttons (>15 button usages) and whether it exposes Consumer Page AC Home (0x0223), and routes each report variant — Classic BT, BLE, and USB — through the correct paddle bitmask. The helper also gained a `--guide-only` mode for environments where GameController already exposes paddles, and the paddle bit order is corrected (P2 = upper right, P3 = lower left, matching the `GCXboxGamepad` convention).

- **Elite Series 2 Guide-button routing on mixed firmware**: Hardened the guide-monitor's per-device descriptor classification so a Classic BT Elite 2 connected over USB (which exposes both Consumer AC Home and 17 buttons) and a BLE Elite 2 (which uses Button Page 13 but no AC Home) each route Guide through the right HID usage. Adds explicit test coverage for the four descriptor combinations.

- **Touchpad whole-pad/quadrants mode now respects explicit user choice on v3 configs**: After 1.7.10's quadrants migration, switching back to whole-pad mode would silently flip to quadrants on every relaunch as long as any leftover quadrant button mappings sat in the profile. Decode now distinguishes v3 configs (which always write `touchpadInputMode` and must be honored verbatim) from v1/v2 configs (which omit the field and have to be inferred from data shape). The migration step only auto-flips when it actually drained legacy v1 entries this pass.

- **Stuck buttons when a controller hands off mid-press to a remote Mac**: When the cursor crossed a handoff zone with buttons held, the remote receiver never got the press events and the local Mac never got the release events, leaving inputs hanging on both sides. `endRemoteSession` now sends an explicit `bclear` reset frame before handing back, and the receiver's `MappingEngine` clears its `pressedButtons` and `heldModifiers` on session start and end.

- **Remote cursor escaping past the handoff edge**: Without explicit handoff zones, fast diagonal movement could push the relay cursor across both the host edge and the receiver edge in a single frame, "escaping" through both sides. Edges are now configured explicitly (left/right/top/bottom) instead of inferred from cursor velocity, default to a conservative single-edge layout, and the remote session keeps state across brief idle windows so the cursor doesn't snap home on the first frame where the stick centers.

- **Remote cursor not restored after reconnect or idle**: Several follow-ups after the initial relay landing — the cursor stays visible on the remote Mac when ControllerKeys isn't frontmost there, the on-screen keyboard manager re-shows the cursor when the session ends, and the relay survives a short network hiccup or controller idle without tearing down and rebuilding the whole session.

- **Pairing-code text field jitter while typing**: The Settings pairing UI was rebuilding the field on every keystroke, dropping focus and re-rendering caret position. Field state is now held locally with `@FocusState` and only commits to the backing store on submit.

## [1.7.11] - 2026-05-08

### Added

- **Disable Touchpad as Mouse**: New per-profile toggle in Touchpad settings stops single-finger swipes from driving the system cursor. Two-finger gestures, taps, region clicks, and swipe typing keep working. Applies to DualSense, DualSense Edge, and DualShock 4 — all three share the same touchpad pipeline.

### Fixed

- **Command wheel showing immediately when on-screen keyboard held**: Holding the OSK button revealed the command wheel right away. Now the wheel stays hidden until the right stick crosses the deadzone, so the keyboard is visible alone unless the user opts in by moving the stick. The standalone command wheel trigger still shows the wheel immediately on press.

## [1.7.10] - 2026-05-08

### Added

- **Touchpad quadrants as first-class buttons**: New per-profile **whole-pad vs quadrants** input mode. In quadrants mode, each of the 4 touchpad regions becomes two real `ControllerButton` cases (Click and Touch) so layers, long hold, double tap, and repeat all work on per-quadrant bindings via the standard button machinery. Whole-pad mode keeps the classic 4 touchpad buttons. Two-finger buttons stay active in both modes. Existing chord/sequence mappings keep working — quadrant clicks alias to `.touchpadButton` and quadrant touches to `.touchpadTap` so nothing fires twice. Schema bumped to v3 with full migration: v1 region rows fan out to Click/Touch buttons (`.both` fans out to both variants — no data loss for dual-action quadrants); profiles with quadrant data auto-switch to quadrants mode.
- **Configurable main window sections**: New Settings panel lets you toggle visibility of individual sections in the main window. Hide what you don't use to keep the UI focused.
- **Open Main Window menu bar item**: When "Hide Dock Icon" is enabled, the menu bar now exposes an explicit "Open Main Window" command so the window remains reachable without the Dock.
- **Localizations: German, Japanese, Traditional Chinese**: New `de`, `ja`, and `zh-Hant` `.strings` catalogs mirror the existing `zh-Hans` entries (510 keys each, all passing `plutil -lint`). Traditional Chinese uses Taiwan/Apple-Mac vocabulary (巨集 / 指令碼 / 觸控板 / 設定檔 / 對應) rather than a script-only conversion from Simplified.

### Changed

- **Hide Dock Icon lifecycle**: Replaced the static `LSUIElement`-style activation policy with a `DockVisibilityController` that ties dock-icon visibility to user-facing window visibility. Window state changes now drive the activation policy directly, so closing/reopening the main window behaves predictably while Hide Dock Icon is on.
- **Touchpad button clearing now actually disables the action**: `ButtonMappingResolutionPolicy.defaultMapping` no longer hardcodes mouse click as a fallback for cleared touchpad buttons. First-run defaults are unchanged (still populated by `Profile.createDefault`), but explicitly clearing a touchpad binding now leaves it disabled.

### Fixed

- **Touchpad quadrant click misfires after finger lift**: Stale `(x, y)` positions reported by the controller after a finger lift were being misclassified as quadrant clicks. New `requireActiveTouchForRegionClick` setting (default on) suppresses these; the classification helper was extracted for unit testing.
- **Touchpad quadrant connector lines land on the wrong quadrant**: Anchor placement in SwiftUI's preference machinery wasn't propagating per-quadrant rects reliably. The eight `.touchpadRegion*` anchors are now siblings on `miniTouchpad`'s outer chain alongside the whole-pad anchor, and `ConnectorLayer` slices the shared rect down to each quadrant's quarter at draw time so the line terminates at the correct corner.
- **Touchpad quadrant action detection**: Fixed the resolution path so the correct quadrant action fires for both touch and click in all four regions.
- **Layer activator badge shown on inert activators**: The "L" badge in the corner of a button icon advertised "this button activates layer X" — but when the user is already inside a different layer those activators are dimmed and don't function as activators. Badge is now gated on the same `isEditingDifferentLayer` check the label area uses, so it only shows on the base view and on the current layer's own activator.

## [1.7.9] - 2026-05-07

### Added

- **Hover-revealed connector lines**: Hovering any mini button on the controller graphic or any action label row draws an accent-color Bezier curve between the two, terminating at the action box edge facing the controller. Makes the spatial mapping between physical buttons and their actions explicit, REWASD-style. Lines are on-demand: the resting state shows nothing.
- **Drag-and-drop to swap button mappings**: Any action label row or mini button on the controller graphic can be dragged onto another to swap their mappings. Mirrors the existing tap-select-tap swap mode (uses base-layer or layer-specific swap depending on context). Drop targets glow in the accent color and scale up while a drag is hovering them.
- **Drag-and-drop to swap touchpad region mappings**: Each touchpad quadrant cell in the region editor is now both draggable and a drop target. Dropping one quadrant onto another swaps all of their mappings (touch + click) together. Same glow + scale-up drop-target feedback as the button swap.
- **DualShock 4 lightbar control**: The lightbar tab now works for DS4 over both USB and Bluetooth. macOS's `IOHIDDeviceSetReport` returns success but silently drops user-space HID output reports for controllers managed by the GameController framework, so we route DS4 BT through `GCController.light` (the same privileged path DualSense uses). USB uses raw HID output report 0x05 with the correct Linux `hid-playstation` byte layout.
- **DualShock 4 gyroscope support**: Gestures (tilt/snap mappings) and gyro aiming both work on DS4. Apple's `GCMotion` exposes the API but the rotation rates are always zero, so we parse the gyro from raw HID input reports. Auto-calibrates the gyro bias from the first ~60 samples after motion enable to fix asymmetric drift between left/right tilts.
- **Layer-aware lightbar**: Each layer can have its own lightbar color that activates while the layer is held. New layers get a distinct color auto-assigned from a 12-color palette. Configure via the layer editor or right-click "Change Color…" on a layer tab. Layer activator badges in the tab bar and on the controller view are tinted with the layer's color.
- **Flexible layer modifier behavior**: When a layer is already active, other layer activator buttons are freed up — they no longer activate their own layers and can be remapped within the current layer. Pressing the same activator with no other layer active still activates its layer as before.
- **Touchpad quadrant remapping**: Split the DualSense/DS4 touchpad into 4 regions (top-left, top-right, bottom-left, bottom-right). Each region can have separate actions for touch and click (or the same action for both via a `.both` mapping). Region action takes precedence over the regular touchpad button/tap when fired.
- **Command wheel shows immediately on hold**: The command wheel now appears as soon as the assigned button is held, rather than waiting for stick movement past the deadzone.
- **Hide Dock Icon option**: New Settings toggle that switches the app's activation policy to `.accessory`, hiding the Dock icon while keeping the menu bar icon. Applied immediately and on next launch.
- **Visible lock state**: When the controller is locked, the lightbar turns solid red and the menu bar icon shows the gamecontroller dimmed at 45% with a red lock symbol overlaid. Lock state restores the layer/profile color (and re-enables battery-light-bar mode) on unlock.
- **Per-quadrant action display**: Touchpad region cells now use the same `MappingLabelView` the buttons tab uses, so hints, system command badges, and macro names render consistently.

### Fixed

- **Controller lock from double-tap or long-hold**: Special action keycodes (controller lock, laser pointer, on-screen keyboard, directory navigator) were only intercepted on primary press, sequence, and chord paths. Mapping controller lock to a double-tap or long-hold sent the bogus internal keycode (0xF012) as a real keypress to macOS instead. Now intercepted correctly.
- **Unlock via the same gesture used to lock**: When locked, double-tap or long-hold timestamps are still tracked for buttons whose alternates resolve to controller lock. After unlocking, the press is marked consumed so the regular single-tap action doesn't fire spuriously.
- **Lightbar reverts after layer release**: After applying a layer's LED settings on release, also call `updateBatteryLightBar()` so battery-light-bar mode resumes when the profile uses it; without this, the next periodic battery update would override the revert color.
- **Command wheel parity for app launch**: `SystemCommand.launchApp` now hides the app if it's already frontmost (matches the keyboard command wheel's app-toggle behavior) for the non-newWindow case.
- **Touchpad region action firing alongside regular click/tap**: When a region mapping fires for a click or tap, the regular `.touchpadButton` / `.touchpadTap` action is now suppressed for that event so only the region action runs.
- **Touchpad region corner clicks misclassified**: Clicks where the finger position is reported as `(0, 0)` (no real position registered) no longer mis-classify as bottom-left and instead fall through to the base touchpad click action.
- **AppleScript injection in Safari incognito**: Quotes in URL strings are now escaped before being interpolated into AppleScript.
- **Elite Series 2 paddle bit mapping**: P2 and P3 paddles were swapped on Classic BT firmware versus the `GCXboxGamepad` convention.

## [1.7.8] - 2026-05-05

### Fixed

- **Chords/Sequences broken after disable→enable cycle**: Fixed chord mappings, sequence mappings, and layer activators silently stopping after any mapping engine disable/re-enable cycle (e.g., controller lock toggle, app auto-disable). The precomputed lookup caches were cleared on disable but never rebuilt on re-enable.

## [1.7.7] - 2026-05-04

### Fixed

- **Elite Series 2 Guide/Paddle Crosstalk (Classic BT Firmware)**: Fixed B button triggering the Xbox Guide button on Elite Series 2 controllers with older (pre-BLE) firmware. The Elite 2 has two firmware variants with completely different HID descriptors — old firmware (Classic BT, PID 0x0B05) puts paddles on Button Page usages 11-14 where usage 13 collides with Guide on newer controllers, while new firmware (BLE, PID 0x0B22) uses 15-button descriptors where usage 13 IS Guide. The monitor now enumerates each device's Button Page elements at connection time and only treats usage 13 as Guide on 15-button descriptors. Usage 17 (Guide on USB/Classic BT) always works regardless.

## [1.7.6] - 2026-04-28

### Added

- **Xbox Elite Series 2 Full Support**: Reliable detection by USB product ID (works regardless of hardware profile or firmware version), correct "Xbox Elite Series 2 Controller" name in the UI, and dedicated Elite paddle section.
- **Elite Series 2 Guide Button**: The Xbox/Guide button now works on the Elite 2 via IOKit HID input value callbacks, bypassing the GameController framework's `buttonHome` handler which never fires for this controller over Bluetooth.
- **Elite Series 2 Paddles via HID**: All 4 back paddles (P1–P4) are detected through Consumer Page usage 0x81 bitmask on firmware 5.x+ where `GCXboxGamepad.paddleButton1-4` are always nil. Works independently of the Xbox Accessories app profile configuration.
- **Elite Helper Process**: Bundled standalone helper binary (`XboxEliteHelper`) that monitors the Elite 2 via IOKit HID without the GameController framework, for environments where `gamecontrollerd` blocks direct HID access.
- **Command Wheel**: Standalone command wheel with per-profile action support and configurable items.
- **Custom Tab Bar**: Replaced native macOS TabView with a custom tab bar using the app's dark glass style. Per-profile tabs use accent highlight, global tabs (Keyboard, Stats) use muted highlight, grouped into separate rounded containers. Keyboard and Stats tabs are now positioned last as global settings.
- **Scalable Command Wheel Editor**: The wheel preview in the Wheel tab now scales with available space and mirrors the actual command wheel's appearance (dark material backdrop, accent highlights, scale effects, shadow styling). App and website icons stay in full color.

### Fixed

- **Elite Series 2 RT False Trigger**: Removed raw HID report callbacks that caused the right trigger to false-trigger the Xbox/Guide button. The Elite 2 exposes two HID interfaces with different report layouts — byte 11 is button data on one but analog trigger data on the other.
- **Elite Series 2 Share Button Hidden**: The Elite 2's Share button is a firmware-only hardware profile cycle button (not mappable), so it is now hidden from the UI when an Elite controller is detected.
- **SwiftUI Elite State Timing**: Fixed Elite UI not appearing by deferring `objectWillChange` to ensure SwiftUI re-reads storage flags after `setupInputHandlers` completes.
- **Command Wheel Row Click**: Row click now opens the editor, info style matches keyboard tab.
- **Input Log Bar Styling**: Restyled the button feedback bar to match the app's dark glass style (rounded container with subtle border) for visual cohesion.

## [1.7.5] - 2026-04-27

### Added

- **Update Notifications**: The app now checks GitHub Releases on launch (once per day) and shows an in-app alert when a newer version is available, with a link to download from Gumroad. Users can skip a specific version or snooze the reminder for 3 days.

### Fixed

- **Bluetooth Reconnection Input Loss**: Fixed a race condition where a controller would reconnect (vibrate confirming connection) but all input—button mappings, mouse cursor, everything—would stop working. Caused by macOS delivering a late `GCControllerDidDisconnect` notification *after* `GCControllerDidConnect` during Bluetooth reconnect, tearing down the just-established connection. The disconnect handler now verifies the controller is actually gone from the system before processing.
- **Button Mapping Sheet Clipping**: The button mapping sheet content was clipped on left/right edges because the system command category picker labels exceeded the sheet width. Widened the sheet and shortened picker labels.

## [1.7.4] - 2026-04-25

### Added

- **Xbox Elite Series 2 Back Paddles**: All 4 back paddles (P1–P4) are now detected and mappable via Apple's `GCXboxGamepad` API. Upper and lower paddle pairs use distinct SF Symbols (outline vs filled) and positional names for easy identification. Paddles appear in the "ELITE PADDLES" section on the main view, chord editor, and sequence editor when an Elite controller is connected. Note: paddles only report when no hardware remapping profile is active on the controller (all 3 front LEDs unlit).

## [1.7.3] - 2026-04-24

### Added

- **Quick-Clear Context Menus**: Right-click any button, chord, sequence, or gesture mapping row to clear all actions in one click. Chord and sequence clear preserves the button combination / steps while removing the mapped action. Also adds "Delete" option for chords and sequences.
- **HTTP Response Handling**: Webhooks now support response capture with configurable retry (exponential backoff, up to 5 attempts), macOS notifications on completion, configurable timeout, and follow-up shell commands for success/error paths. New "Response Handling" section in the webhook configuration UI.

### Fixed

- **Modifier Key Stuck State**: Added consistency check in InputSimulator to force-remove modifiers stuck in `heldModifiers` when their reference count reaches zero, preventing keys from staying held after rapid overlapping button releases.
- **Zoom Cache Thread Safety**: Protected `cachedZoomActive` and `cachedZoomCheckTime` with NSLock to prevent data races across threads.
- **Zoom Accumulator Data Race**: Wrapped accessibility zoom accumulator updates with `stateLock` to prevent corruption from concurrent scroll events.
- **Zoom Warning Panel Orphaning**: Added 30-second auto-dismiss timer to the zoom keyboard shortcut warning panel to prevent orphaned windows.
- **Gesture Detector Not Reset on Profile Change**: Motion gesture detector pitch/roll state machines are now reset when switching profiles, preventing a mid-tracking gesture from Profile A completing in Profile B.
- **Null Profile Silent Input Loss**: Added DEBUG warning logs when button presses or chords are silently dropped due to nil active profile.
- **Controller Disconnect State Reset**: Trigger, paddle, function button, and PS button state are now properly cleared under lock when a controller disconnects.
- **Profile Property Desynchronization**: `activeProfileId` is now set before `activeProfile` so downstream `@Published` observers see a consistent state.
- **Config Save Validation**: `saveConfiguration()` now validates that `activeProfileId` references an existing profile, falling back to the first profile if orphaned.
- **MappingEngine Teardown**: Added `tearDown()` method to properly clean up Combine subscriptions and timers.
- **Directory Navigator Hardcoded Deadzone**: Now uses the profile's configured mouse deadzone instead of a hardcoded 0.4 value.
- **MacroExecutor Deadlock Risk**: Replaced `DispatchSemaphore` blocking pattern with `async/await` to eliminate potential main thread deadlocks when opening apps or URLs.

## [1.7.2] - 2026-04-21

### Performance

- **Button Press Lookup (10–22x faster)**: Chord and sequence membership checks (`isButtonUsedInChords`, `isButtonUsedInSequences`) replaced O(m×k) linear scans of heap-allocated Sets with O(1) precomputed Set lookups, built once at profile load time. Chord matching replaced O(m) linear scan with Set equality comparisons with O(1) dictionary lookup.
- **120 Hz Joystick Polling (31% fewer lock cycles)**: Controller input reads consolidated from 5 individual lock/unlock cycles per tick into a single `ControllerSnapshot` struct captured in one lock acquisition. All ~40 bytes of stick/trigger state fit in a single cache line.
- **UI Singleton Reads (33% faster)**: Batched per-frame reads from `OnScreenKeyboardManager` and `SwipeTypingEngine` into single-lock snapshot methods, eliminating duplicate reads (6 lock cycles → 3 per tick).
- **Letter Area Geometry Cache (58% faster)**: `threadSafeLetterAreaScreenRect` now caches the coordinate-transform result and only recomputes when the overlay frame or panel position changes, eliminating redundant math at 120 Hz.
- **Debug-only NSLog**: Guarded `MappingActionExecutor` error-path NSLog with `#if DEBUG` to avoid system log IPC overhead in release builds.
- **CGWarpMouseCursorPosition Removed**: Profiling (`sample`) revealed this single call consumed 98.7% of mouse-queue CPU (586/594 samples). It was a synchronous Mach IPC round-trip to WindowServer on every frame, redundant with the CGEvent that already positions the cursor.
- **Touchpad Debug Logging**: `ProcessInfo.environment` dictionary copy (called on every touchpad update) replaced with a one-time cached check at launch. `UserDefaults` check cached with 2-second refresh interval.
- **Display Timer Window Visibility**: Overlay panels (on-screen keyboard, laser pointer, focus mode indicator) no longer prevent the display timer from suspending when the main window is minimized. Filter changed from any-window-visible to normal-level-window-visible.
- **Decoupled Analog Display from objectWillChange**: 12 analog display properties (`displayLeftStick`, `displayRightStick`, etc.) changed from `@Published` to `CurrentValueSubject`. Previously, each 15Hz analog update triggered `objectWillChange` on `ControllerService`, causing all 26 observing SwiftUI views to re-evaluate — even though only 2 views (`ControllerAnalogOverlay`, `StreamOverlayView`) read analog values. Body evaluations for `ControllerVisualView` dropped from 44 to 13 samples, `ContentView` from 21 to 8.
- **Date() → CFAbsoluteTimeGetCurrent()**: Replaced heap-allocating `Date()` with stack-allocated `CFAbsoluteTimeGetCurrent()` in button tap timing, consistent with the rest of the input pipeline.

## [1.7.1] - 2026-04-16

### Fixed

- **Single Joy-Con Button Binding**: Single Joy-Cons don't expose `GCExtendedGamepad` or `GCMicroGamepad` — they only provide `GCPhysicalInputProfile`. The previous fallback path failed silently, leaving zero handlers bound. Now dynamically enumerates the physical input profile to bind all available buttons, D-pad, and analog stick elements.
- **Joy-Con L/R Detection**: Improved left/right Joy-Con identification by checking both `vendorName` and `productCategory`, and excluding paired "(L/R)" from single-side detection.
- **Profile Import File Picker**: The "Import Profile..." file picker was not appearing because SwiftUI only honors the last `.fileImporter` modifier on a view. Consolidated the regular and Stream Deck import into a single file importer with a type-based dispatch.

## [1.7.0] - 2026-04-15

### Added

- **Nintendo Joy-Con & Pro Controller Support**: Nintendo controllers are now recognized and display correct button labels (L/R, ZL/ZR, +/−, Capture, Home). Pro Controller and paired Joy-Cons work via the standard `GCExtendedGamepad` path.

### Fixed

- **Active Controller CPU Usage**: Reduced CPU and energy impact while actively using the controller (e.g., joystick mouse movement). Cached expensive Accessibility Zoom state checks, eliminated per-frame object allocations in the 120 Hz mouse movement path, and reused system resources instead of recreating them every frame.
- **Display Timer Paused When Hidden**: The 15 Hz UI display update timer now automatically suspends when all app windows are minimized or hidden, eliminating unnecessary SwiftUI invalidation while the app is not visible.

## [1.6.5] - 2026-04-06

### Fixed

- **Idle DualSense / Controller CPU Usage**: Eliminated idle UI state churn that was re-publishing unchanged controller display state at 15 Hz, significantly reducing background CPU usage while a controller sits untouched
- **DualSense Motion Activation**: Motion processing now activates only when the active profile actually uses gyro aiming or motion gestures, while preserving connect-time ordering so motion features still come online correctly when enabled

## [1.6.4] - 2026-04-02

### Added

- **Simulate Key Repeat While Held**: New opt-in option under "Hold action while button is held" that re-posts key-down events on a timer, simulating physical keyboard key repeat. Fixes games that require repeated key-down events (e.g., hold-to-jump) rather than just checking if a key is currently pressed. Configurable rate from 10–60 per second.

## [1.6.3] - 2026-04-02

### Added

- **Simplified Chinese (zh-Hans) Localization**: Full Chinese translation covering all UI strings (contributed by [李杰](https://github.com/lijie2333))

## [1.6.2] - 2026-03-30

### Added

- **Scroll Up / Scroll Down Actions**: Map any controller button, chord, or sequence to scroll up or scroll down
- Tests for scroll action key codes, display names, classifiers, and picker availability

### Fixed

- Button mapping sheet too narrow to show all keyboard keys when "Show Keyboard" is toggled
- "Show Keyboard" button text wrapping into multiple lines
- Navigation & special keys row overflowing in the visual keyboard picker (split into two centered rows)

## [1.6.1] - 2026-02-28

### Added

- **Per-Mapping Haptic Feedback**: Configure haptic feedback individually for buttons, chords, and sequences
- **Battery Level Light Bar**: DualSense light bar reflects battery level with color gradient
  - Low battery blink animation
  - Charging animation with pulsing effect
  - Instant transitions via HID report battery/charging state parsing
- **Bluetooth Light Bar Control**: Light bar colors now work over Bluetooth via GCController.light
- **Bluetooth Keep-Alive**: Prevents controller from disconnecting during idle periods
- **30 New Community Profiles**: Spotify, Apple Music, Xcode, VS Code, iMovie, Claude, ChatGPT, Codex, Finder, Messages, Discord, Slack, Chrome, Notes, Zoom, Web Browsing, Blender, Premiere, Figma, PDF, Ableton, Terminal, iTerm2, Ghostty, and 9 targeted-audience profiles
- **Accessibility Zoom Regression Tests**: Prevent fragile overlay/cursor behavior from breaking

### Fixed

- Accessibility Zoom cursor flash on mouse click events (now uses IOHIDPostEvent with kIOHIDSetCursorPosition)
- Accessibility Zoom drag cursor flash, extracted testable overlay position policies
- Overlay positioning during Accessibility Zoom (oscillation filter)
- Media key events routing to wrong app
- Battery light bar not applying on app restart
- Gesture buttons missing from isPlayStationOnly classification
- Division-by-zero in normalizedMagnitude when deadzone = 1.0
- Auto-insert space between consecutive swiped words
- Memory leaks: IOKit port, retain cycles, observer cleanup
- Data races in haptics, script state, and usage stats
- Duplicate windows from Cmd+N
- Bugs across 13 community profiles (naming consistency, missing shortcuts, lightBarBrightness enum)

## [1.6.0] - 2026-02-24

### Added

- **JavaScript Scripting System (Beta)**: Write custom automation scripts powered by JavaScriptCore
  - Full API: `press()`, `hold()`, `click()`, `type()`, `paste()`, `delay()`, `clipboard.get()/set()`, `shell()`, `openURL()`, `openApp()`, `notify()`, `haptic()`, `log()`, `state.get()/set()/toggle()`
  - App-aware scripting with `app.name`, `app.bundleId`, `app.is()` for context-sensitive actions
  - Trigger context (`trigger.button`, `trigger.pressType`, `trigger.holdDuration`)
  - `screenshotWindow()` API for capturing the focused window to clipboard or file
  - Per-script persistent state that survives across invocations
  - Built-in example gallery with ready-to-use scripts
  - Script editor with syntax reference and AI prompt assistant
  - "Create New Script" button accessible from mapping sheet pickers
  - Security: shell command blocklist, URL scheme validation (http/s only)
- **Swipe Typing for On-Screen Keyboard**: Slide across letters to type words
  - SHARK2 template matching algorithm for accurate predictions
  - Haptic feedback on swipe begin/end and prediction navigation
  - Custom words UI in swipe typing settings
  - Dictionary includes Brown corpus inflected forms, computing terms, and user's shell aliases
- **Button Sequence Mappings**: Trigger actions with ordered button combos (e.g., Up-Up-Down-Down)
  - Zero-latency detection with configurable step timeout
  - Active sequences displayed on Buttons tab
- **DualSense Gyroscope Gestures**: Map controller tilts and steers to actions
  - Tilt forward/back and steer left/right gesture types
  - Per-profile gesture sensitivity and cooldown sliders
- **Gyro Aiming**: Use DualSense gyroscope for precise mouse control in focus mode
  - 1-Euro filter for jitter-free smoothing with responsive tracking
  - Smooth deadzone transitions, cubic sensitivity curve, horizontal roll boost
  - Configurable sensitivity and deadzone
- **Stream Overlay for OBS**: Floating overlay showing active button presses for stream capture
- **Laser Pointer Overlay**: On-screen pointer for presentations
- **Directory Navigator**: Controller-driven file browser overlay
  - Right stick navigation, B to confirm, Y to dismiss
  - Mouse support, position memory, click-outside-dismiss
- **Controller Lock Toggle**: Lock/unlock controller input with haptic feedback
- **Stream Deck Profile Import**: Import Stream Deck V2 format profiles
- **Shannon-Optimal Binding Analysis**: Recommendations for efficient button assignments with button icons
- **On-Screen Keyboard Typing Buffer**: Visual buffer showing typed text (36pt font)
- **Keyboard Navigation**: Cmd+Left/Right and Cmd+Opt+Arrow to switch tabs; Home/End/PageUp/PageDown for scroll navigation; Escape and Cmd+Enter for all dialogs
- **VoiceOver Accessibility**: Support across 12 view files
- **Visual Press Feedback**: Controller activation highlights on on-screen keyboard
- **On-Screen Keyboard Auto-Scaling**: Keyboard scales to fit smaller displays

### Changed

- Script execution timeout increased from 500ms to 2000ms to support scripts with delays
- Decomposed ControllerService and ContentView god objects into focused extension files
- Unified input pipeline with ControllerInputEvent type and extracted gesture detectors
- Command pattern for action dispatch via MacroExecutor and ActionCommand protocol
- MappingEngine split into focused extension files with proper lock discipline
- Services reorganized into subdirectories
- Profile equality excludes timestamps to prevent unnecessary re-renders
- String-based PressType replaced with type-safe enum

### Fixed

- Clipboard race condition in "Search Selected Text" example script (now compares before/after clipboard)
- Action hints showing held modifiers together with current action
- Mouse click buttons getting stuck held down
- IOKit use-after-free in GenericHID and PlayStation HID callbacks
- XboxGuideMonitor use-after-free crash
- Modifier state race condition (heldModifiers read moved inside keyboardQueue)
- releaseAllModifiers race condition with Release-build CGEvent failure logging
- Linked profile not staying active for its linked app
- Joystick cursor visibility and swipe drag line stability
- Gyro aiming blocked by joystick deadzone early return
- Gyro aiming horizontal axis reversed
- Stream overlay not showing combined held actions
- Script editor showing blank on first example selection
- Keyboard window draggable during swipe mode
- On-screen keyboard key presses firing during swipe typing
- Config saves now atomic with symlink preservation (stow compatibility)
- Stable Keychain keys with plaintext fallback for OBS passwords
- Stats top button bars aligned with fixed-width icon column
- Sequence step bar fixed height in mapping sheet
- Shell blocklist whitespace bypass and JSContext exception capture
- AppleScript injection in terminal commands
- HID report bounds checking

### Security

- OBS passwords stored in macOS Keychain
- ScriptEngine shell command blocklist hardened with validation
- SystemCommandExecutor URL scheme validation and command logging
- openURL restricted to http(s) schemes only
- Defense-in-depth bounds check on HID report data
- Threading safety: eliminated `nonisolated(unsafe)`, protected timer access
- Force unwraps eliminated in SwipeTypingModel and InputSimulator

## [1.5.0] - 2026-02-18

### Added

- **PS4 DualShock 4 Controller Support**: Full support for DualShock 4 (v1 and v2) controllers
  - Touchpad mouse control and gestures (same as DualSense)
  - PlayStation-style button labels and icons throughout the UI
  - PS button works via HID monitoring (report IDs `0x01` USB, `0x11` Bluetooth)
  - DualShock 4's Share button correctly maps to Options/View
- **Controller Wrapped**: Usage stats with shareable personality-typed cards
  - Track every button press, macro, webhook, app launch, and more
  - Streak tracking and personality typing based on usage patterns
  - Copy shareable card to clipboard for social media
  - Detailed breakdown: input types, output actions, mouse/scroll distance, automation stats
- **HTTP Webhook Support**: Send HTTP requests from controller buttons and chords
  - Supports GET, POST, PUT, DELETE, and PATCH methods
  - Configurable headers and request body
  - Visual feedback above cursor showing response status (e.g., "Webhook 200")
  - Haptic feedback on success (crisp pulse) or failure (double pulse)
- **OBS WebSocket Commands**: Control OBS Studio directly from controller buttons
- **System Command Macro Steps**: Macros can now include shell commands, webhooks, and OBS WebSocket requests as steps

### Changed

- Extracted shared touchpad handler to eliminate code duplication between DualSense and DualShock
- Renamed HID monitoring from DualSense-specific to general PlayStation monitoring
- Button display throughout the app (stats, wrapped card, input log, chord sheets) now uses `isPlayStation` for correct labels on both PS4 and PS5 controllers
- Major ProfileManager refactor: extracted 15+ single-responsibility services for better testability
- Comprehensive test suite expansion across mapping engine, profile manager, command wheel, on-screen keyboard, and system commands

### Fixed

- Zoom-aware mouse click coordinates not resolving correctly
- System command hints not displaying when user sets a custom hint
- Macros without a name blocking save (now auto-generates timestamped name)
- Macro system command handler wiring broken by protocol extraction
- Keyboard and command wheel transient state not clearing on reset
- Webhook request body incorrectly sent for GET/DELETE methods
- Usage stats publishing not throttled on input hot path

## [1.4.3] - 2026-02-16

### Added

- **Favicon Caching**: Website link favicons now persist across app restarts
  - Cached in `~/.controllerkeys/favicons/`
  - Missing favicons automatically refetched in background
- **Press Enter Option**: Type Text macro step can optionally press Enter after typing
- **Edit Sheets**: App bar items and website links can be edited after creation
  - App search in edit sheet for quick app selection
- **Hover Highlighting**: Visual feedback across all interactive elements
  - Toolbar buttons, mapping toggle, settings rows
  - Consistent cursor behavior with reusable modifiers

### Fixed

- DualSense Edge layout (paddles, function buttons) persists when controller disconnects
- Drag-to-reorder in all settings lists (chords, macros, text snippets, apps, websites)
- Inconsistent row heights in active chords display
- App bar and website list not updating immediately after changes
- App bar list height cutting off last item
- Hover modifiers blocking clicks and not showing highlight
- Number key 5 mapped to wrong key code on visual keyboard
- Macro labels showing generic "Macro" for long hold and double tap actions

## [1.4.2] - 2026-02-16

### Added

- **Accessibility Zoom Support**: Controller input now works correctly when macOS Accessibility Zoom is active
  - Cursor movement, clicks, and scroll positions are properly scaled to zoomed coordinates
  - Focus mode ring and action hints position correctly within the zoomed viewport
  - Automatic detection with warning dialog if Zoom keyboard shortcuts aren't enabled
- **Chord Duplicate Prevention**: Visual feedback when creating chords that would conflict
  - Gray out buttons that would create duplicate chord combinations
  - Show conflicting chord name on grayed out buttons
- **Clickable Active Chords**: Click any active chord to open its edit sheet directly

### Fixed

- Focus mode ring positioning during Accessibility Zoom
- Action hint positioning during Accessibility Zoom with touchpad
- Action hint flashing when Accessibility Zoom is active
- Click position offset when Accessibility Zoom is active
- Cursor position reset when Accessibility Zoom is active
- Zoom warning dialog blocking input and repeated sounds
- Held modifier flags not forwarded to scroll events
- Long words overflowing in button mapping labels
- Non-deterministic JSON ordering in config.json

## [1.4.1] - 2026-02-14

### Added

- **Stick Mode Settings**: Configure left/right stick behavior independently
  - WASD keys mode for left stick (gaming-style movement)
  - Arrow keys mode for right stick (navigation)
  - Disable option to turn off stick input entirely
- **Held Modifier Feedback**: Purple "hold" badge in cursor hints when modifier buttons are held
  - Shows combined hint when multiple modifiers are held simultaneously
  - Badge also appears in Buttons tab mapping labels

### Fixed

- Typed text in macros being affected by held controller modifiers (e.g., Shift held while typing)
- Cursor hint text truncation now shows ellipsis instead of clipping
- Community profile preview showing Xbox button icons for DualSense controllers
- ChordMappingSheet now scrollable when content exceeds window height (DualSense Edge + keyboard)

### Changed

- Favicon data no longer persisted to config file (fetched on demand, reduces file size)

### Removed

- Keep Alive feature removed (was causing issues and determined unnecessary)

## [1.4.0] - 2026-02-12

### Added

- **Cursor Hints**: Visual feedback showing executed actions above the cursor
  - Shows action name, keyboard shortcut, or macro name when buttons are pressed
  - Type badges for double-tap (2×), long-press (⏱), and chord (⌘) actions
  - Held actions stay visible until button released with minimum display time
  - Toggle button in the Buttons tab to enable/disable
- **Focus Mode Cursor Highlight**: Purple ring around cursor when focus mode is active
  - Toggle setting in Joysticks > Focus Mode > "Highlight Focused Cursor"
- **Button Mapping Swap**: Quickly swap all mappings between two buttons
  - Click "Swap" button, select first button, select second button
  - Swaps primary action, double-tap, long-hold, repeat settings, and hints
  - Works within layers; does not affect chords
- **Layers Feature**: Create alternate button mapping sets activated by holding a designated button
  - Up to 2 additional layers beyond the base layer
  - Momentary activation - layer active while activator button is held
  - Fallthrough behavior - unmapped buttons use base layer mappings
  - User-named layers (e.g., "Combat Mode", "Navigation")
  - Visual layer tabs in the UI with activator button badges
- **DualSense Edge (Pro) Controller Support**
  - Full support for Edge-specific controls: function buttons and paddles
  - USB HID fallback for Edge controllers not recognized by GameController framework
  - Edge buttons available as layer activators when Edge controller is detected
- **Auto-Scaling UI**: Controller view and window content scale automatically when resized
  - Scales both up and down based on window size
  - Combines with manual zoom setting for full control

### Fixed

- Macro feedback now shows macro name instead of generic "Macro" text in cursor hints
- Chord macro feedback also displays actual macro name
- Accidental horizontal panning when scrolling vertically with right stick (now requires deliberate horizontal input)
- Deadlock in button release handler that caused mappings to stop working
- Command Wheel hint centering on on-screen keyboard
- Mapping label alignment across different button sizes (shoulder buttons vs others)

### Changed

- Edge controller row order: function buttons on top, paddles on bottom
- Layer activator labels now use consistent chip styling matching other mapping labels
- Re-applied CPU optimization for joystick callbacks (reduces idle CPU usage)

## [1.3.0] - 2026-02-09

### Added

- **Community Profiles**: Browse and import pre-made controller profiles from the community
  - New "Import Community Profile..." option in the profile menu
  - Preview profiles before importing (see all button mappings and chords)
  - Multi-select to import multiple profiles at once
  - Already-imported profiles are marked and cannot be re-imported
  - Profiles are fetched from the GitHub repository

## [1.2.3] - 2026-02-08

### Fixed

- F13-F20 keys not triggering hotkeys in terminals using CSI u / Kitty keyboard protocol (was outputting escape sequences like `[57376u` instead)

## [1.2.2] - 2026-02-03

### Added

- **D-pad Navigation for On-Screen Keyboard**
  - Navigate the entire keyboard using D-pad when on-screen keyboard is visible
  - Floating overlay highlight shows current selection
  - Special handling for arrow key cluster layout
  - Optimized responsiveness with navigation bounds on all keys
- **Third-Party Controller Support**: Fallback for controllers not recognized by GameController framework
  - IOKit HID + SDL gamecontrollerdb.txt maps raw inputs to Xbox-standard layout
  - ~313 macOS controllers supported (8BitDo, Logitech, PowerA, Hori, etc.)
  - 1-second fallback timer gives GameController framework priority
  - Bundled database with manual refresh from GitHub in Settings
  - No manual configuration needed; detected controllers use Xbox button labels
- **Macros System**: Full macro recording and playback with multi-step sequences
  - Macro steps: Key Press, Type Text, Delay, Paste
  - Type Text supports configurable speed settings
  - Macros assignable to buttons, chords, long hold, and double tap actions
  - Dedicated Macros tab for management
- **System Commands**: Automate actions beyond key presses
  - Launch App: open any application by bundle identifier with browse dialog
  - Shell Command: run terminal commands silently or in a terminal window
  - Open Link: open URLs in default browser
  - Assignable to buttons, chords, long hold, and double tap actions
- **Battery Notifications**: alerts at low (20%), critical (10%), and fully charged (100%)
- **Command Wheel**: GTA 5-inspired radial menu for quick app/website switching
  - Right stick navigates segments; releasing activates the selected item
  - Full-range stick actions (push all the way for force quit / new window)
  - Haptic feedback during navigation
  - Modifier key to toggle alternate content (apps vs websites)
  - Incognito long-hold action for websites
  - Three-tier icon positioning for varying item counts
- **App-Specific Profile Auto-Switching**
  - Link profiles to specific applications
  - Automatic profile switching when apps gain focus
  - Falls back to default profile for unlinked apps
- **On-Screen Keyboard Improvements**
  - Keyboard position remembered per screen within session
  - Global keyboard shortcut toggle (configurable in Keyboard tab)
  - "Activate All Windows" setting for app switching (on by default)
- **Mapping Enhancements**
  - Long hold and double tap now support macros and system commands (not just keys)
  - Optional hint field for button and chord mappings (primary, long hold, double tap)
  - Hints display instead of raw shortcuts; hover shows actual shortcut in tooltip
  - Caps Lock key properly shows display name in key picker
  - FN key disabled from being mapped as a regular key
- **Comprehensive Test Suite**
  - Tests for InputLogService and ProfileManager
  - Edge case tests for mapping engine
  - Chord fallback and modifier handling tests

### Changed

- Modern dark glass aesthetic for main window, on-screen keyboard, and command wheel
- Wrapping flow layout for active chords display (replaces horizontal scroll)
- Green battery indicator when controller is charging
- All config structs use resilient custom decoders (missing/new fields won't break configs)
- Schema version tracking for future migrations
- Repeat action rate defaults to 5/s (previously 20/s)
- Chord creation shows gray outlines when button combination already exists
- Center column buttons match side column width in Buttons tab
- Code refactored: unified mapping execution, extracted helpers, thread-safe screen cache
- Touchpad two-finger pan speed slightly reduced
- Touchpad momentum tuned for shorter, lighter glide
- Default pan-to-zoom ratio increased to 1.95
- Touchpad smoothing description clarified to "Reduce mouse jitter"

### Fixed

- System commands now show in green in Active Chords section
- Macro hints, trailing whitespace visibility, and button backgrounds
- Chord fallback bug when releasing buttons
- Event flags now always set to prevent inherited modifiers
- Smooth diagonal touchpad panning
- Touchpad pan scrolling
- On-screen keyboard appears on screen where mouse cursor is (not always primary display)
- Key capture field no longer intercepts clicks outside its bounds
- Long hold/double tap settings not loading when re-opening configure button page
- DualSense button icons displaying as Xbox style in configure button page header
- Save button properly handles empty system command/macro state
- Chord reordering preserved correctly
- Deadlock risk in InputSimulator removed (replaced DispatchQueue.main.sync with CoreGraphics API)
- Short pinch-to-zoom snap-back (direction lock on quick releases)
- Choppy two-finger scrolling from low touchpad sample rate (120Hz interpolation)

### Removed

- Touchpad scroll momentum for DualSense two-finger gestures (caused inconsistent behavior)

## [1.2.1] - 2026-01-21

### Fixed

- Website links and app bar lists cutting off last item
- Favicon not loading for websites with favicons in subdirectories

## [1.2.0] - 2026-01-21

### Added

- Custom profile icons
  - Choose from 35 SF Symbol icons organized in 7 categories
  - Right-click profile → Set Icon to customize
  - Icons display in sidebar and menu bar

### Changed

- App name changed from Xbox Controller Mapper to ControllerKeys
- Distribution format changed from ZIP to DMG with drag-to-Applications install

## [1.1.2] - 2026-01-21

### Added

- Website links feature in on-screen keyboard settings
  - Add URLs that display with favicon and title
  - Click to open in default browser
- Media key controls in on-screen keyboard
  - Playback: Previous, Rewind, Play/Pause, Fast Forward, Next
  - Volume: Mute, Down, Up
  - Brightness: Down, Up
- Media keys available in visual keyboard picker for button and chord mapping

### Changed

- Swap order of Commands and Text sections in on-screen keyboard
- Increase app bar and website bar to 12 items per row
- Move media controls above extended function keys in keyboard picker
- Increase spacing between media control groups

### Fixed

- App activation in app bar not working for most apps
- Apps not launching focused when opened from app bar

## [1.1.0] - 2026-01-20

### Added

#### DualSense Touchpad
- Touchpad support for mouse control with configurable sensitivity
- Tap-to-click gesture (defaults to left click)
- Two-finger tap gesture for right-click
- Double-tap gesture support
- Long tap gesture support
- Pinch-to-zoom with native macOS magnify gestures or Cmd+Plus/Minus
- Two-finger scroll with momentum and Chrome compatibility
- Dedicated Touchpad settings tab
- Live touch point visualization for one and two fingers in controller preview in Buttons tab

#### DualSense LEDs
- LED control tab for lightbar color and brightness
- Player LED patterns (symmetric patterns only)
- Party mode for animated LED effects
- Bluetooth LED control support (with limitations notice)

#### DualSense Microphone
- Microphone tab with mute control and audio level meter
- Auto-enable microphone on USB connect

#### On-Screen Keyboard
- Full on-screen keyboard accessible via button mapping
- Quick text snippets with configurable typing speed
- Terminal command shortcuts that open a new terminal window
- App bar for quick app switching
- Variable expansion system with date/time, clipboard, app context, and file path variables
- Extended function keys toggle (F13-F20)
- Caps lock toggle
- Keyboard navigation for app picker and variable suggestions

#### UI Improvements
- Accurate DualSense controller visualization with touchpad display
- Controller-specific UI styling for DualSense vs Xbox
- Visual keyboard in chord mapping sheet
- Remember last connected controller type

### Fixed

- DualSense PS button not triggering over Bluetooth
- Improve chords tab to match app style
- Improve chords tab reordering
- Magnify gestures triggering button taps on Buttons tab
- Touchpad causing unintended mouse movement on tap
- Touchpad scroll not working in Chrome
- Touchpad click causing cursor jump
- Various LED control issues over Bluetooth

## [1.0.0] - 2026-01-16

### Added

- Button mapping with support for modifier-only, key-only, and modifier+key combinations
- Long-hold actions for alternate button behavior
- Double click actions for alternate button behavior
- Chord mappings (multiple buttons trigger a single action)
- Left joystick to mouse movement with configurable sensitivity and deadzone
- Right joystick to scroll with configurable sensitivity and deadzone
- Modifier key (RT by default) for sensitive mouse movement mode
- Profile system for multiple mapping configurations (saved in ~/.controllerkeys/config.json)
- Interactive controller visualization UI for easy configuration
- Menu bar icon for quick enable/disable and profile switching
- Default mappings optimized for general macOS navigation

[1.0.0]: https://github.com/NSEvent/xbox-controller-mapper/releases/tag/v1.0.0
