import SwiftUI

/// A static, non-interactive controller minimap that highlights a set of buttons:
/// the pairing combo in the Connection Guides, or the mappings a copy will
/// overwrite in the Copy Controller Mappings sheet.
///
/// It reuses the Buttons-tab minimap renderer verbatim — `ControllerBodyView` +
/// `ControllerAnalogOverlay` for the gamepads, and `AppleTVRemoteMinimapView`
/// for the Siri Remote — and drives the highlight so the pairing buttons read
/// as "press these":
///   • a hardware-free `ControllerService` carries the pairing set in its
///     `activeButtons`, so both renderers light those buttons in their accent
///     (pressed) state;
///   • the gamepad overlay additionally draws an accent ring around them via
///     `overrideColorForButton`.
///
/// Because hardware monitoring is off, the service's analog subjects never fire,
/// so sticks/triggers stay at rest and only the pairing buttons light up.
struct PairingMinimapView: View {
    let layout: ControllerPreviewLayout
    /// On-minimap buttons that are part of the pairing combo (may be empty for
    /// controllers whose pairing button lives off the front face).
    let pressedButtons: Set<ControllerButton>
    /// Width the gamepad minimap is scaled to. The tall Siri Remote scales to
    /// `remoteTargetHeight` instead (it's far taller than it is wide).
    var targetWidth: CGFloat = 220
    var remoteTargetHeight: CGFloat = 300
    /// Already-resolved descriptor to draw instead of resolving `layout`. The quiet
    /// service below has no hardware, so `.active` can't resolve to the connected
    /// controller on its own.
    var descriptor: ControllerVisualDescriptor?

    /// Quiet, hardware-free service whose only job is to carry `activeButtons`
    /// so the existing minimap lights the pairing buttons. The default-value
    /// expression is wrapped in `@StateObject`'s autoclosure, so it's created
    /// once per view identity rather than on every redraw.
    @StateObject private var service = ControllerService(enableHardwareMonitoring: false)

    var body: some View {
        Group {
			if visualDescriptor.isXiaomiRemote {
				xiaomiRemoteMinimap
			} else if visualDescriptor.isBeamdeskHands {
				beamdeskHandsMinimap
			} else if visualDescriptor.isS29Ring {
				s29RingMinimap
			} else if visualDescriptor.isAzeronCyborg {
				azeronCyborgMinimap
			} else if visualDescriptor.isHIDJoystick {
				hidJoystickMinimap
			} else if visualDescriptor.isFootPedal {
				footPedalMinimap
			} else if visualDescriptor.isMiniKeypad {
				miniKeypadMinimap
			} else if visualDescriptor.isMXMaster {
				mxMasterMinimap
			} else if visualDescriptor.isSurfaceDial {
				surfaceDialMinimap
			} else if visualDescriptor.isOuraRing {
				ouraRingMinimap
			} else if visualDescriptor.isAppleTVRemote {
                appleTVRemoteMinimap
            } else if visualDescriptor.isWiimote {
                wiimoteMinimap
            } else if let layout = visualDescriptor.joyConLayout {
                joyConMinimap(layout: layout)
            } else {
                gamepadMinimap
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        // Keep the lit set in sync — covers both first appearance and switching
        // between controllers (the view's identity is reused across the switch).
        .onAppear { service.activeButtons = pressedButtons }
        .onChange(of: pressedButtons) { _, newValue in
            service.activeButtons = newValue
        }
    }

    // MARK: - Gamepad

    private var visualDescriptor: ControllerVisualDescriptor {
        descriptor ?? ControllerVisualDescriptor.resolved(previewLayout: layout, using: service)
    }

    private var minimapStyle: ControllerMinimapStyle {
        visualDescriptor.minimapStyle ?? .xbox
    }

    private var gamepadMinimap: some View {
        let style = minimapStyle
        let size = style.previewSize
        let scale = targetWidth / size.width

        return ZStack {
            ControllerBodyView(style: style)
                .frame(width: size.width, height: size.height)

            ControllerAnalogOverlay(
                controllerService: service,
                descriptor: visualDescriptor,
                onButtonTap: { _ in },
                overrideColorForButton: { pressedButtons.contains($0) ? Color.accentColor : nil }
            )
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(scale)
        .frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    // MARK: - Apple TV Remote

	private var xiaomiRemoteMinimap: some View {
		let size = XiaomiRemoteMinimapView.previewSize
		let scale = remoteTargetHeight / size.height
		return XiaomiRemoteMinimapView(pressedButtons: pressedButtons)
			.scaleEffect(scale).frame(width: (size.width * scale).rounded(), height: remoteTargetHeight)
	}

    private var appleTVRemoteMinimap: some View {
        let size = AppleTVRemoteMinimapView.previewSize
        let scale = remoteTargetHeight / size.height

        return AppleTVRemoteMinimapView(controllerService: service)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: (size.width * scale).rounded(), height: remoteTargetHeight)
    }

    // MARK: - Joy-Con

    private func joyConMinimap(layout: JoyConLayout) -> some View {
        let size = JoyConMinimapView.previewSize(for: layout)
        let scale = remoteTargetHeight / size.height

        return JoyConMinimapView(layout: layout, controllerService: service)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: (size.width * scale).rounded(), height: remoteTargetHeight)
    }

    // MARK: - Wii Remote

    private var wiimoteMinimap: some View {
        let size = WiimoteMinimapView.previewSize
        let scale = remoteTargetHeight / size.height

        return WiimoteMinimapView(controllerService: service)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: (size.width * scale).rounded(), height: remoteTargetHeight)
    }

    private var ouraRingMinimap: some View {
		let size = OuraRingMinimapView.previewSize
		let scale = targetWidth / size.width

		return OuraRingMinimapView(isTapPressed: pressedButtons.contains { $0.isOuraRingOnly })
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    private var mxMasterMinimap: some View {
        let size = MXMasterMinimapView.previewSize
        let scale = targetWidth / size.width

        return MXMasterMinimapView(pressedButtons: pressedButtons)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    private var surfaceDialMinimap: some View {
        let size = SurfaceDialMinimapView.previewSize
        let scale = targetWidth / size.width

        return SurfaceDialMinimapView(pressedButtons: pressedButtons)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    private var miniKeypadMinimap: some View {
        let size = MiniKeypadMinimapView.previewSize
        let scale = targetWidth / size.width

        return MiniKeypadMinimapView(pressedButtons: pressedButtons)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    private var footPedalMinimap: some View {
        let size = FootPedalMinimapView.previewSize
        let scale = targetWidth / size.width

        return FootPedalMinimapView(pressedButtons: pressedButtons)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    private var azeronCyborgMinimap: some View {
        let size = AzeronCyborgMinimapView.previewSize
        let scale = targetWidth / size.width

        return AzeronCyborgMinimapView(calibration: .shared, pressedButtons: pressedButtons)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    private var hidJoystickMinimap: some View {
        let buttons = visualDescriptor.numberedButtons
        let size = NumberedButtonPanelView.previewSize(buttonCount: buttons.count)
        let scale = targetWidth / size.width

        return NumberedButtonPanelView(buttons: buttons, pressedButtons: pressedButtons)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    private var s29RingMinimap: some View {
        let size = S29RingMinimapView.previewSize
        let scale = targetWidth / size.width

        return S29RingMinimapView(pressedButtons: pressedButtons)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: targetWidth, height: (size.height * scale).rounded())
    }

    private var beamdeskHandsMinimap: some View {
        let size = BeamdeskHandsMinimapView.previewSize
        let scale = targetWidth / size.width

        return BeamdeskHandsMinimapView(pressedButtons: pressedButtons)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: targetWidth, height: (size.height * scale).rounded())
    }
}
