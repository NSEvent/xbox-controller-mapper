Turn the controller you already own into a keyboard and mouse for your Mac.

Play games that only support keyboard and mouse, with a Realtime mode that sends each key the moment you press and lets go when you do. Then use the same controller to browse from the couch, review Anki cards, cull photos or run your stream.

Free for 14 days, no account or card. Then $19.99 once, for all your Macs.

Every button maps to any keyboard shortcut. Copy, paste, undo, save — all on the face buttons. Left stick moves the mouse. Right stick scrolls. Bumpers and triggers become modifiers. You can drive your entire Mac from the couch without touching the keyboard, and setup takes about two minutes.

I built this because I wanted to vibe code with a controller and keep all my regular shortcuts. The existing Mac apps were either abandoned years ago or not configurable enough, so I wrote the one I wanted.

Pair any button with a voice transcription app (mine is the open-source VoiceInk) and you can "type" anything by talking — controller in one hand, coffee in the other.

## Try it free before you buy

ControllerKeys has a **full-featured 14-day free trial** — no account, no credit card. Download it from [kevintang.xyz/apps/controller-keys](https://kevintang.xyz/apps/controller-keys) (or `brew install --cask nsevent/tap/controllerkeys`) and use everything for two weeks. That's why sales are final: you can try the entire app before paying a cent.

**One-time purchase. No subscription. One license covers all your Macs.** Every update since launch has been free to all customers.

## What people use it for

- **Vibe coding from the couch** — map shortcuts, run macros, and pair with voice transcription for fully hands-free coding
- **Couch computing & media browsing** — navigate macOS, switch apps, scroll, and type from across the room
- **Accessibility** — alternative input for people who can't use a keyboard or mouse; works with macOS Accessibility Zoom and VoiceOver
- **Streaming** — trigger OBS scenes, mute/unmute, fire webhooks, and show a button overlay on stream
- **Presentations** — laser pointer overlay, app switching, and clicker-style navigation with any gamepad

## What $19.99 actually buys you

Three real workflows from real customers:

**Anki & flashcard review.** A med student reviews an entire AnKing deck from the couch — Again/Hard/Good/Easy on the face buttons, undo and bury on the bumpers, card audio on a trigger. One reviewer: *"exactly what I was looking for to review Anki decks with my 8BitDo controller."* There's a ready-made Anki profile in the built-in community library.

**Layers nobody else has.** Hold a trigger and your entire layout swaps to a second set of mappings — up to **12 additional layers per profile**, each with its own stick behavior and light-bar color, with Hold or Toggle activation. One customer tested *"10+ different"* macOS mappers hunting for exactly this before finding ControllerKeys: *"Not only does this have extra features I didn't even know I needed…"*

**One-handed creative work.** A digital artist holds a Wacom pen in one hand and the controller in the other — brush, lasso, eyedropper, brush-resize, and modifier holds on the pad, so the pen never leaves the canvas. The same pattern works for photo culling in Lightroom and transport control in your DAW.

## Where it gets interesting

**Need to type?** Hold a trigger and an on-screen keyboard appears. Swipe the stick across the letters in one motion and it predicts the word — spaces are automatic. It's the same class of algorithm (SHARK2) your phone keyboard uses. You can write full sentences without pecking one letter at a time.

**Switching apps?** Hold a button and a GTA-style radial wheel appears with your apps in a circle. Point the stick, let go. After a day you're doing it from muscle memory.

**Want precision?** On DualSense, DualShock 4, and Steam Controller, the gyroscope becomes a precision mouse. Tilt the controller and the cursor follows your hand, with a smoothing filter that kills hand tremor but lets fast flicks through. You can hit a 10-pixel close button on the first try.

**Want more buttons?** Press two buttons together for chord shortcuts. Enter button sequences (Up-Up-Down-Down). Hold a button to swap your entire layout to an alternate layer — up to 12 of them per profile. All 8 directions of each stick can be mapped as buttons too.

**Want automation?** Record macros that chain key presses, typed text, app launches, shell commands, and webhooks into a single button press. Control OBS scenes directly. Or write JavaScript for fully custom automation — clipboard access, app detection, notifications, window screenshots, persistent state, with a built-in example gallery and editor.

**Got two Macs?** This is the one nobody else does: pair two Macs running ControllerKeys and push your cursor against the screen edge to hand off mouse, keyboard, and button mappings to the second Mac — like Universal Control, but for your controller. Local network only, every frame HMAC-authenticated. A chord that opens Finder on one Mac opens Finder on the other.

## Works with practically everything

- **Xbox Series X|S / One** — including Elite Series 2 paddles
- **PS5 DualSense & DualSense Edge** — touchpad gestures, gyro aiming, custom LED light bar colors, Edge paddles and function buttons, even the built-in microphone (USB)
- **PS4 DualShock 4** — touchpad and gyro included, PlayStation-style labels throughout
- **Steam Controller** — full native support with no Steam running: both touchpads (whole-pad or quadrants), gyro aiming, grip buttons, haptics
- **Nintendo Joy-Con** (single or paired) **and Switch Pro Controller**
- **Apple TV Siri Remote** — clickpad as cursor, iPod-wheel edge scrolling, every side button mappable
- **300+ third-party controllers** (8BitDo, Logitech, PowerA, Hori, generic Bluetooth gamepads…) via the SDL controller database — plug in and it just works

## Full feature rundown

**Mapping**
- Buttons → shortcuts, with long-hold, double-tap, and repeat-while-held variants
- Chords (multi-button), sequences (ordered combos), and motion gestures (tilt/steer)
- Layers: up to 12 additional mapping sets per profile, with per-layer Hold or Toggle activation and stick modes
- Custom stick directions — WASD/arrow presets or bind anything to any of 8 directions
- Left/right modifier distinction (left ⌘ vs right ⌘)
- Realtime input mode: low-latency key-down/key-up passthrough for games
- Touchpad: tap to click, two-finger scroll and right-click, pinch to zoom

**Automation**
- Macros: key presses, typed text, delays, paste, shell commands, webhooks, OBS steps
- JavaScript scripting: press(), type(), shell(), openApp(), notify(), haptic(), screenshotWindow(), app-aware context, persistent state, AI prompt assistant
- HTTP webhooks (GET/POST/PUT/DELETE/PATCH) with response feedback above the cursor
- OBS WebSocket control, app launching, links, terminal commands

**Typing & navigation**
- On-screen keyboard with swipe typing, D-pad navigation, quick text snippets, app bar, website links, and media keys
- Command wheel radial menu for apps and websites
- Controller-driven file navigator and presentation laser pointer

**Profiles**
- Unlimited profiles with per-app auto-switching and per-controller linking
- Community profile library with one-click import: Xcode, VS Code, Premiere, Figma, Blender, Ableton, Spotify, Claude, Anki, and more
- Stream Deck V2 profile import
- Automatic snapshots with a History tab — every destructive change is undoable
- Smart recommendations: after a few days of use, the app analyzes your press patterns and suggests more efficient mappings, applied in one click

**For streamers**
- Stream overlay showing live button presses for OBS capture
- Controller Wrapped: shareable usage-stats cards with personality typing

**Hardware extras**
- Battery notifications, light-bar battery indicator, party mode LEDs, per-mapping haptic feedback, controller lock toggle, Bluetooth keep-alive

**Accessibility**
- VoiceOver support, full compatibility with macOS Accessibility Zoom, gyro aiming for tremor-resistant precision
- Localized in English, Simplified & Traditional Chinese, German, and Japanese

## How you get it

1. **Buy here** — your license key is on the receipt page and in your email.
2. **Install** — download the signed DMG from [kevintang.xyz/apps/controller-keys](https://kevintang.xyz/apps/controller-keys) (same download as the free trial — your key unlocks it), then drag ControllerKeys to Applications. The official binary is signed with my Apple Developer ID and notarized by Apple, so it opens without warnings.
3. **Activate** — the app walks you through macOS Accessibility permission on first launch; then paste your license key when prompted, or any time in **Settings → General → License**.

Already trialing? Just paste your key — your profiles and settings carry over exactly as they are.

**One license, all your Macs.** Two Macs on your desk? The cross-Mac handoff (above) is exactly for you.

## Actively developed

Nearly 40 releases since January, with new features shipping monthly — Steam Controller and Apple TV Remote support, Mac-to-Mac handoff, and realtime input mode all landed in the last few weeks. See the [full changelog on GitHub](https://github.com/NSEvent/xbox-controller-mapper/blob/main/CHANGELOG.md), and join the [Discord community](https://discord.gg/WsZJkRsPPg) for profiles, support, and feature requests.

## Source available for transparency

ControllerKeys needs macOS Accessibility permissions to simulate input, so the [complete app source is public](https://github.com/NSEvent/xbox-controller-mapper) for security review under the PolyForm Noncommercial 1.0.0 license. Official binaries are signed with Kevin Tang's Apple Developer ID and notarized by Apple. Your purchase funds continued development.

## Requirements

- macOS 14.6 or later
- Any supported controller (see list above)
- Accessibility permission (the app walks you through it)

Questions before buying? Ask in the [Discord](https://discord.gg/WsZJkRsPPg) — I usually answer the same day, and most reported bugs are fixed within a release or two.
