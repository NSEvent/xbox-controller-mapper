import Foundation

/// Step-by-step pairing instructions for one controller family, surfaced in the
/// empty state when no controller is connected (see `ControllerPairingHintView`).
///
/// Every *concrete* `ControllerPreviewLayout` — i.e. all cases except `.active`,
/// which only resolves to a real device at runtime — maps to a guide, so the
/// "how do I connect *this* controller?" question is answerable for any device
/// the app can preview. `ControllerPairingGuideTests` enforces that completeness
/// guarantee, so adding a new preview layout without a guide fails the build's
/// test gate.
///
/// Strings are localized here at the model layer (`loc` / `String(format:)`)
/// against `Localizable.strings`, English source doubling as the key per the
/// app's convention. Device names ("DualSense Wireless Controller"), button
/// labels, and the 8BitDo model names are intentionally left untranslated since
/// macOS shows them verbatim. Step strings use Markdown emphasis (`**bold**`)
/// for the buttons/labels the user has to find; `ControllerPairingHintView`
/// renders them via `Text(inlineMarkdown:)`.
struct ControllerPairingGuide: Equatable {
    /// e.g. "Pair Your DualSense".
    let title: String
    /// One-line context shown under the title.
    let tagline: String
    /// SF Symbol beside the title (mirrors the picker's `systemImage`).
    let systemImage: String
    /// Ordered Bluetooth pairing steps. Always at least two.
    let bluetoothSteps: [String]
    /// Optional wired / USB fallback note.
    let wiredNote: String?
    /// Optional extra tip (mode combos, model caveats, hardware revisions).
    let tip: String?
    /// Optional macOS-version / native-support caveat.
    let nativeSupportNote: String?
    /// Optional link to the full web guide.
    let guideURL: URL?
    /// The buttons that appear on this controller's minimap and are part of the
    /// pairing combo — highlighted "pressed" on the `PairingMinimapView` so the
    /// user can see *where* to press. Empty when the pairing button isn't on the
    /// front face (e.g. the Xbox top Pair button, the Nintendo top sync button,
    /// or the 8BitDo Micro/Lite Pair button + S/D slider), in which case only
    /// the controller body is shown and the steps describe the physical button.
    let pairingButtons: Set<ControllerButton>

    init(
        title: String,
        tagline: String,
        systemImage: String,
        bluetoothSteps: [String],
        wiredNote: String? = nil,
        tip: String? = nil,
        nativeSupportNote: String? = nil,
        guideURL: URL? = nil,
        pairingButtons: Set<ControllerButton> = []
    ) {
        self.title = title
        self.tagline = tagline
        self.systemImage = systemImage
        self.bluetoothSteps = bluetoothSteps
        self.wiredNote = wiredNote
        self.tip = tip
        self.nativeSupportNote = nativeSupportNote
        self.guideURL = guideURL
        self.pairingButtons = pairingButtons
    }
}

/// Localizes a controller-pairing string against `Localizable.strings`. The
/// English source doubles as the key, matching the app's localization style.
private func loc(_ key: String) -> String {
    NSLocalizedString(key, comment: "Controller pairing guide")
}

// MARK: - Web guide links

private enum PairingGuideURL {
    private static let base = "https://www.kevintang.xyz/apps/controller-keys/guides/"
    static let xbox = URL(string: base + "connect-xbox-controller-mac.html")
    static let xboxElite = URL(string: base + "xbox-elite-series-2-paddles-mac.html")
    static let ps5 = URL(string: base + "connect-ps5-controller-mac.html")
    static let dualSenseEdge = URL(string: base + "connect-dualsense-edge-mac.html")
    static let dualShock = URL(string: base + "connect-dualshock-4-mac.html")
    static let nintendo = URL(string: base + "connect-joycon-pro-controller-mac.html")
    static let steam = URL(string: base + "connect-steam-controller-mac.html")
    static let eightBitDo = URL(string: base + "connect-8bitdo-controller-mac.html")
    static let appleTVRemote = URL(string: base + "connect-apple-tv-remote-mac.html")
}

// MARK: - Per-controller guides

extension ControllerPreviewLayout {
    /// The pairing guide for this preview, or `nil` for `.active` (which has no
    /// single device to describe — the empty state shows a controller chooser
    /// instead).
    var pairingGuide: ControllerPairingGuide? {
        switch self {
        case .active:
            return nil

        case .xbox:
            return ControllerPairingGuide(
                title: loc("Pair Your Xbox Controller"),
                tagline: loc("Xbox Series X|S, or a Bluetooth Xbox One controller"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("Press the **Xbox button** to turn the controller on — it lights up."),
                    loc("Hold the **Pair button** on top (next to the charge port) for ~3 seconds, until the Xbox button flashes rapidly."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Click **Connect** next to **Xbox Wireless Controller**.")
                ],
                wiredNote: loc("Prefer wired? Plug in a USB-C cable (Series X|S) or Micro-USB (Xbox One) — it connects instantly, no pairing."),
                tip: loc("Only Bluetooth models pair wirelessly: any Xbox Series controller, or an Xbox One controller from model 1708 (2016) onward."),
                guideURL: PairingGuideURL.xbox,
                // Xbox button (power on); the top Pair button isn't on the face.
                pairingButtons: [.xbox]
            )

        case .xboxElite:
            return ControllerPairingGuide(
                title: loc("Pair Your Xbox Elite Series 2"),
                tagline: loc("Xbox Elite Wireless Controller Series 2"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("Press the **Xbox button** to turn the controller on."),
                    loc("Hold the **Pair button** on top (beside the charge port) for ~3 seconds, until the Xbox button flashes rapidly."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Click **Connect** next to **Xbox Elite Wireless Controller**.")
                ],
                wiredNote: loc("A USB-C cable also works and charges at the same time."),
                tip: loc("The Elite Series 2 pairs exactly like a standard Xbox controller. Back paddles map just like any other button once connected."),
                guideURL: PairingGuideURL.xboxElite,
                pairingButtons: [.xbox]
            )

        case .dualSense:
            return ControllerPairingGuide(
                title: loc("Pair Your DualSense"),
                tagline: loc("PS5 DualSense Wireless Controller"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("If the controller is on, hold the **PS button** ~10 seconds until the light bar turns off — it must be off first."),
                    loc("Hold the **Create button** (small button left of the touchpad) **and the PS button** together for ~3 seconds, until the light bar flashes blue."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Click **Connect** next to **DualSense Wireless Controller**.")
                ],
                wiredNote: loc("Or just plug in a USB-C cable — it works immediately with no pairing."),
                nativeSupportNote: loc("Native DualSense support requires macOS 11.3 or later."),
                guideURL: PairingGuideURL.ps5,
                // Create button (left of touchpad) + PS button.
                pairingButtons: [.view, .xbox]
            )

        case .dualSenseEdge:
            return ControllerPairingGuide(
                title: loc("Pair Your DualSense Edge"),
                tagline: loc("PS5 DualSense Edge Wireless Controller"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("If the controller is on, hold the **PS button** ~10 seconds until the light bar turns off."),
                    loc("Hold the **Create button** (left of the touchpad) **and the PS button** together for ~3 seconds, until the light bar flashes blue."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Click **Connect** next to **DualSense Edge Wireless Controller**.")
                ],
                wiredNote: loc("A USB-C cable also works instantly. The Edge's braided cable has a locking connector — press the release to unplug."),
                tip: loc("Edge paddles and Fn buttons appear automatically once connected."),
                nativeSupportNote: loc("Native support requires macOS 13 Ventura or later."),
                guideURL: PairingGuideURL.dualSenseEdge,
                pairingButtons: [.view, .xbox]
            )

        case .dualShock:
            return ControllerPairingGuide(
                title: loc("Pair Your DualShock 4"),
                tagline: loc("PS4 DualShock 4 Wireless Controller"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("With the controller off, hold the **Share button and the PS button** together for ~3 seconds."),
                    loc("The light bar flashes white in double-pulses — it's now discoverable."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Click **Connect** next to **Wireless Controller**.")
                ],
                wiredNote: loc("Or connect a Micro-USB cable for a wired, lower-latency link."),
                nativeSupportNote: loc("Native DualShock 4 support requires macOS 11 Big Sur or later."),
                guideURL: PairingGuideURL.dualShock,
                // Share button + PS button.
                pairingButtons: [.view, .xbox]
            )

        case .nintendo:
            return ControllerPairingGuide(
                title: loc("Pair Your Switch Pro Controller"),
                tagline: loc("Nintendo Switch Pro Controller or Joy-Con"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("Hold the small **sync button** on top (next to the USB-C port) until the player LEDs run back and forth."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Under **Nearby Devices**, select **Pro Controller** to connect.")
                ],
                wiredNote: loc("A USB-C cable connects too, but macOS reads Switch controllers reliably only over Bluetooth — wireless is recommended."),
                tip: loc("Joy-Con: hold the small **sync button** on the side rail (between SR and SL) until the LEDs run. Pair each Joy-Con separately."),
                nativeSupportNote: loc("Native Nintendo support requires macOS 13 Ventura or later."),
                guideURL: PairingGuideURL.nintendo
            )

        case .joyConLeft, .joyConRight, .joyConPair:
            let name = self == .joyConLeft ? "Joy-Con (L)" : (self == .joyConRight ? "Joy-Con (R)" : "Joy-Cons")
            return ControllerPairingGuide(
                title: String(format: loc("Pair Your %@"), name),
                tagline: self == .joyConPair
                    ? loc("Both Joy-Cons together, like a Pro Controller with SL/SR")
                    : loc("One Joy-Con on its own, held upright like a remote"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("Slide the Joy-Con off the Switch, then hold the small **sync button** on its rail (between SL and SR) until the green LEDs run back and forth."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Under **Nearby Devices**, select **Joy-Con (L)** or **Joy-Con (R)** to connect. Pair each Joy-Con separately.")
                ],
                wiredNote: nil,
                tip: loc("Joy-Cons share the Pro Controller's buttons, so one profile works for all three. Each Joy-Con adds its own **SL** and **SR**. With both connected, macOS combines them into **Joy-Con (L/R)**; on its own, each half covers its side of the pad."),
                nativeSupportNote: loc("Native Joy-Con support requires macOS 13 Ventura or later. Grant Input Monitoring so ControllerKeys can read SL, SR and battery."),
                guideURL: PairingGuideURL.nintendo
            )

        case .wiimote:
            return ControllerPairingGuide(
                title: loc("Pair Your Wii Remote"),
                tagline: loc("Nintendo Wii Remote (RVL-CNT-01)"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("Open the battery cover and tap the red **SYNC button** — all four LEDs blink while the remote is discoverable (about 20 seconds)."),
                    loc("While the LEDs are blinking, open **Hardware → Wii Remote** in the sidebar and click **Pair Wii Remote**. Tap SYNC again if the first attempt misses the window."),
                    loc("Once paired, ControllerKeys connects automatically: **LED 1 turns solid** and the remote shows up as **Wii Remote**.")
                ],
                wiredNote: nil,
                tip: loc("Fresh AA batteries matter — a weak Wii Remote answers scans but drops connections, which looks exactly like a pairing bug. The Power button is hardware-only (hold to switch the remote off) and can't be mapped."),
                guideURL: nil
            )

        case .steam:
            return ControllerPairingGuide(
                title: loc("Pair Your Steam Controller"),
                tagline: loc("Valve Steam Controller over Bluetooth LE"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("With the controller off, hold the **Steam button and the B button** together to power on directly into Bluetooth LE pairing mode."),
                    loc("The Steam button blinks while it's discoverable."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Select the **Steam Controller** under Nearby Devices.")
                ],
                wiredNote: loc("Or plug in the USB wireless dongle (2.4 GHz) — it connects without any Bluetooth pairing."),
                tip: loc("If **Steam + B** doesn't work on your hardware revision, try holding **Y** while pressing the Steam button."),
                guideURL: PairingGuideURL.steam,
                // Steam button (guide) + B face button.
                pairingButtons: [.xbox, .b]
            )

        case .eightBitDoZero2:
            // The keychain-sized Zero 2 picks its mode with a startup button
            // combo, and each mode presents as a *different* device to macOS.
            return ControllerPairingGuide(
                title: loc("Pair Your 8BitDo Zero 2"),
                tagline: loc("8BitDo Zero 2 — choose a startup mode"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("Power on by holding a mode button **+ Start**. For this Zero 2 layout, use **Android / D-input**: hold **B + Start** until the LED blinks."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Connect to **8BitDo Zero 2** under Nearby Devices.")
                ],
                wiredNote: loc("A USB-C cable works wired too."),
                tip: loc("The Zero 2 has three Mac-ready modes — hold the button while powering on with **Start**: **B** = Android/D-input (pairs as an *8BitDo Zero 2*, matching this layout), **Y** = Switch (pairs as a *Switch Pro Controller*), **A** = macOS (pairs as a *DualShock 4*). All three work with ControllerKeys."),
                guideURL: PairingGuideURL.eightBitDo,
                // Android / D-input startup combo: B + Start. (Start = +/menu.)
                pairingButtons: [.b, .menu]
            )
        case .eightBitDoMicro:
            return Self.eightBitDoSwitchSelectorGuide(model: "Micro", systemImage: systemImage)
        case .eightBitDoLite2:
            return Self.eightBitDoSwitchSelectorGuide(model: "Lite 2", systemImage: systemImage)
        case .eightBitDoLiteSE:
            return Self.eightBitDoSwitchSelectorGuide(model: "Lite SE", systemImage: systemImage)
        case .eightBitDoUltimate2:
            return ControllerPairingGuide(
                title: loc("Pair Your 8BitDo Ultimate 2"),
                tagline: loc("8BitDo Ultimate 2 Wireless in Bluetooth (D-input) mode"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("Put the controller in **Bluetooth pairing mode** (see 8BitDo's manual for your mode switch and pair button) — the LED blinks rapidly."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Connect to **8BitDo Ultimate 2 Wireless** under Nearby Devices.")
                ],
                tip: loc("Home and all four back buttons are read directly from the controller, so they map like any other button — even the ones macOS ignores."),
                guideURL: PairingGuideURL.eightBitDo
            )

        case .appleTVRemote:
            return ControllerPairingGuide(
                title: loc("Pair Your Siri Remote"),
                tagline: loc("Apple TV Siri Remote (2nd or 3rd gen)"),
                systemImage: systemImage,
                bluetoothSteps: [
                    loc("If you have an Apple TV nearby, **unplug it first** — the remote has to disconnect from the Apple TV before it can pair to your Mac."),
                    loc("On the remote, hold **Volume Up (+) and the Back button** together until it enters pairing mode."),
                    loc("On your Mac, open **System Settings → Bluetooth**."),
                    loc("Select the remote under **Nearby Devices** to connect — it joins as a Bluetooth HID device.")
                ],
                tip: loc("Keep the Apple TV unplugged for the whole pairing process so the remote doesn't reconnect to it mid-pair."),
                guideURL: PairingGuideURL.appleTVRemote,
                // Volume Up (+) + Back button.
                pairingButtons: [.appleTVRemoteVolumeUp, .view]
            )
		case .xiaomiRemote:
			return ControllerPairingGuide(
				title: loc("Connect Your Xiaomi Remote"),
				tagline: loc("Xiaomi Bluetooth Remote 2 Pro (RC003)"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Put the remote in **Bluetooth pairing mode** using the instructions supplied with it."),
					loc("On your Mac, open **System Settings → Bluetooth**."),
					loc("Connect **小米蓝牙语音遥控器** from Nearby Devices."),
					loc("Allow **Input Monitoring** and **Accessibility** for ControllerKeys, then enable mapping.")
				],
				tip: loc("If you use Karabiner, turn off **Modify events** for this remote in Karabiner → Devices. The USB-C port charges the remote.")
			)
		case .ouraRing:
			return ControllerPairingGuide(
				title: loc("Connect Your Oura Ring"),
				tagline: loc("Oura Ring 3 or 4 with realtime accelerometer input"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Open **ControllerKeys Settings → Joystick → Oura Ring** and enable **Use Oura Ring**."),
					loc("Keep the ring nearby and unlocked from the official Oura app if needed."),
					loc("If this is a reset ring, leave **Adopt reset ring** enabled so ControllerKeys can install its local auth key."),
					loc("Wait for the Oura status to show **Authenticated**; the Buttons tab then shows the Oura Ring layout.")
				],
				tip: loc("Use **Reset Center** while pointing your finger at the screen to recalibrate the motion plane."),
				pairingButtons: [.ouraTap, .ouraTapHold, .ouraFlickLeft, .ouraFlickRight]
			)

		case .s29Ring:
			return ControllerPairingGuide(
				title: loc("Pair Your S29 Ring"),
				tagline: loc("S29 Bluetooth button ring"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("On your Mac, open **System Settings → Bluetooth**."),
					loc("Put the S29 ring in **pairing mode**."),
					loc("Under **Nearby Devices**, select **S29** to connect.")
				],
				tip: loc("While ControllerKeys is running it takes exclusive control of the ring, so the ring's built-in swipe and volume actions stop and every control is yours to map. Turning mapping off hands the ring back to macOS."),
				pairingButtons: [.s29Home]
			)

		case .footPedal:
			return ControllerPairingGuide(
				title: loc("Connect Your VEC Infinity Pedal"),
				tagline: loc("Three-pedal USB foot pedal (IN-USB-2 / IN-USB-3)"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Plug the pedal into a **USB** port on your Mac."),
					loc("Allow **Input Monitoring** for ControllerKeys, then enable mapping."),
					loc("Press a pedal; the Buttons tab then shows the VEC Infinity Pedal layout.")
				],
				tip: loc("If you use Karabiner, turn off **Modify events** for **VEC USB Footpedal** in Karabiner → Devices, or it keeps the pedal for itself. Each pedal is an independent switch, so holds, chords and sequences all work."),
				pairingButtons: [.footPedalMiddle]
			)

		case .miniKeypad:
			return ControllerPairingGuide(
				title: loc("Connect Your 3-Key Keypad"),
				tagline: loc("PCsensor 3-Key Mini Keypad (MK321U), USB"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Plug the keypad into a **USB** port on your Mac."),
					loc("Allow **Input Monitoring** for ControllerKeys, then enable mapping."),
					loc("Press a key; the Buttons tab then shows the 3-Key Keypad layout.")
				],
				tip: loc("While mapping is on, the keypad's own keys stop typing and each key does only what you map here; turning mapping off restores them. Keep the keys on their factory programming, since ControllerKeys tells them apart by what they send. If you use Karabiner, turn off **Modify events** for **MK321U** in Karabiner → Devices."),
				pairingButtons: [.miniKeypadMiddle]
			)

		case .mxMaster:
			return ControllerPairingGuide(
				title: loc("Connect Your MX Master"),
				tagline: loc("Logitech MX Master 3 / 3S over Bluetooth, Unifying or Bolt"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Pair the mouse in **System Settings → Bluetooth**, or plug in its Logitech receiver."),
					loc("Allow **Input Monitoring** for ControllerKeys, then enable mapping."),
					loc("Map any button or wheel here; unmapped controls keep working normally.")
				],
				tip: loc("Quit **Logi Options+** first; it reprograms the same buttons. ControllerKeys never takes over the pointer, unmapped buttons keep their normal behavior, and turning mapping off hands every button and wheel back to the mouse."),
				pairingButtons: [.mxMasterGesture]
			)

		case .surfaceDial:
			return ControllerPairingGuide(
				title: loc("Connect Your Surface Dial"),
				tagline: loc("Microsoft Surface Dial over Bluetooth"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Pull the magnetic cap off the bottom of the Dial to reach the batteries and the **pairing button** beside them."),
					loc("Hold the pairing button for **5–7 seconds**, until the light next to it starts flashing."),
					loc("In **System Settings → Bluetooth**, click **Connect** next to **Surface Dial**."),
					loc("Snap the cap back on, allow **Input Monitoring** for ControllerKeys, then turn or press the Dial.")
				],
				tip: loc("The Dial sleeps when idle and reconnects on your first turn, so the first click after a pause may take a moment. Each 10° click is one step. Pick a rotation preset (Scroll, Zoom, Volume, Brightness) on the Dial's map, or map each direction yourself. If Karabiner-Elements is running, turn off **Modify events** for the Dial in Karabiner → Devices."),
				pairingButtons: []
			)

		case .beamdeskHands:
			return ControllerPairingGuide(
				title: loc("Connect Beamdesk Hands"),
				tagline: loc("Meta Quest hand microgestures over your Beamdesk session"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Start the **Beamdesk Mac agent** and connect the Beamdesk app on your Meta Quest."),
					loc("Enable **hand tracking** on Quest, then perform a swipe or thumb tap while ControllerKeys is running."),
					loc("Choose **Beamdesk Hands** in the Buttons tab and assign any shortcut, macro, script, or system command to each gesture.")
				],
				tip: loc("Left and right hands are independent inputs, and press/release events support holds, layers, chords, and sequences."),
				pairingButtons: [.beamdeskLeftThumbTap, .beamdeskRightThumbTap]
			)

		case .azeronCyborg:
			return ControllerPairingGuide(
				title: loc("Connect Your Azeron Cyborg"),
				tagline: loc("Azeron Cyborg one-handed keypad over USB"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Plug the Cyborg into a **USB** port on your Mac."),
					loc("Allow **Input Monitoring** for ControllerKeys, then enable mapping."),
					loc("On the Cyborg's map, click **Calibrate Keys** and press each key as it lights up, so the drawing matches your keypad.")
				],
				tip: loc("ControllerKeys reads keys that your Azeron profile sets to **joystick buttons**. Keys set to keyboard keys keep typing on their own. The thumbstick works as the left stick and the 4-way rocker as the d-pad."),
				pairingButtons: []
			)

		case .hidJoystick:
			return ControllerPairingGuide(
				title: loc("Connect a Generic Joystick or Button Box"),
				tagline: loc("Any USB or Bluetooth joystick with numbered buttons"),
				systemImage: systemImage,
				bluetoothSteps: [
					loc("Plug the device in over **USB**, or pair it in **System Settings → Bluetooth**."),
					loc("Allow **Input Monitoring** for ControllerKeys, then enable mapping."),
					loc("Press a button; it appears as **Button 1**, **Button 2** and so on, numbered the way the device reports them.")
				],
				tip: loc("The first two axes drive the stick and a hat switch drives the d-pad. Devices with a known controller mapping keep their gamepad layout instead."),
				pairingButtons: []
			)
        }
    }

    /// The 8BitDo Micro, Lite 2, and Lite SE carry a physical **S / D** mode
    /// slider (rather than the Zero 2's startup button combos): **S** pairs as a
    /// Switch Pro Controller, **D** (D-input / Android) pairs as the 8BitDo pad
    /// itself — which is what makes the per-model minimap resolve. The model name
    /// is a `%@` argument (untranslated) so all three pads share one set of keys.
    private static func eightBitDoSwitchSelectorGuide(model: String, systemImage: String) -> ControllerPairingGuide {
        ControllerPairingGuide(
            title: String(format: loc("Pair Your 8BitDo %@"), model),
            tagline: String(format: loc("8BitDo %@ — set the S/D mode switch"), model),
            systemImage: systemImage,
            bluetoothSteps: [
                String(format: loc("Slide the bottom **mode switch to D** (D-input) so it pairs as an 8BitDo %@, then turn it on — an LED blinks."), model),
                loc("Hold the **Pair button** (next to the USB-C port) for ~3 seconds, until the LED blinks rapidly."),
                loc("On your Mac, open **System Settings → Bluetooth**."),
                String(format: loc("Connect to **8BitDo %@** under Nearby Devices."), model)
            ],
            wiredNote: loc("A USB-C cable works wired too."),
            tip: String(format: loc("Bottom switch: **D** = D-input/Android (pairs as an *8BitDo %@*, matching this layout); **S** = Switch mode (pairs as a *Switch Pro Controller*). Both work with ControllerKeys."), model),
            guideURL: PairingGuideURL.eightBitDo
        )
    }
}
