import SwiftUI
import Combine

/// Compact controller overlay for OBS/streaming capture.
/// Renders the same product-accurate minimap as the Buttons tab (body
/// silhouette + live button/stick/touchpad state) for the controller selected in Buttons, plus a last-action text line.
struct StreamOverlayView: View, MappingControllerTypeProviding {
	@ObservedObject var profileManager: ProfileManager
    @ObservedObject var controllerService: ControllerService
    @ObservedObject var inputLogService: InputLogService

	var preferences = StreamOverlayPreferences()
	var fit: CGFloat = 1

    @State private var lastActionText: String = ""
    @State private var lastActionOpacity: Double = 0
    @State private var hideTimer: Timer?
    @State private var isHoveringPanel = false

    /// Width the controller graphic is scaled to fit in the overlay panel.
    private let graphicWidth: CGFloat = 200

    private var isAppleTVRemote: Bool {
        visualDescriptor.isAppleTVRemote
    }

    private var isWiimote: Bool {
        visualDescriptor.isWiimote
    }

	private var isOuraRing: Bool {
		visualDescriptor.isOuraRing
	}

	private var isS29Ring: Bool {
		visualDescriptor.isS29Ring
	}

	/// Shares the canonical Buttons selection, including auxiliary devices.
    private var visualDescriptor: ControllerVisualDescriptor {
		controllerPresentationState
    }

    private var minimapStyle: ControllerMinimapStyle {
        visualDescriptor.minimapStyle ?? .xbox
    }

    var body: some View {
        VStack(spacing: 4) {
			if !preferences.textOnly {
				graphic.allowsHitTesting(false)
			}

            // Last action line — shows held actions while held, otherwise last single action
			Text(preferences.textOnly && displayActionText.isEmpty ? String(localized: "Ready") : displayActionText)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
                .lineLimit(1)
                .frame(height: 16)
				.padding(.horizontal, preferences.textOnly ? 16 : 0)
				.allowsHitTesting(false)
				.opacity(preferences.textOnly ? 1 : displayActionOpacity)
                .animation(.easeInOut(duration: 0.2), value: displayActionOpacity)
        }
        .padding(10)
		.frame(width: preferences.textOnly ? preferences.baseSize.width : nil)
        .background(overlayBackground)
        .overlay(alignment: .topTrailing) {
            // Close button, shown while the pointer is over the panel so
            // OBS captures stay clean.
            if isHoveringPanel {
                Button {
                    StreamOverlayManager.shared.hide()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.white.opacity(0.9), Color.black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .padding(5)
                .help("Close stream overlay")
                .accessibilityLabel("Close stream overlay")
            }
        }
        .onHover { isHoveringPanel = $0 }
		.frame(width: preferences.baseSize.width, height: preferences.baseSize.height)
		.scaleEffect(preferences.scale * fit)
		.frame(width: preferences.size.width * fit, height: preferences.size.height * fit)
        .onChange(of: inputLogService.entries) { _, entries in
            if let latest = entries.first {
                showAction(latest)
            }
        }
        .onDisappear {
            hideTimer?.invalidate()
        }
        .accessibilityHidden(true)
    }

    // MARK: - Background

    @ViewBuilder
    private var overlayBackground: some View {
        let style = StreamOverlayManager.backgroundStyle
        switch style {
        case .semiTransparent:
            RoundedRectangle(cornerRadius: 12)
                .fill(.black.opacity(0.5))
        case .chromaGreen, .chromaMagenta, .solid:
            RoundedRectangle(cornerRadius: 12)
                .fill(style.color)
        }
    }

    // MARK: - Controller Graphic

    @ViewBuilder
    private var graphic: some View {
		if visualDescriptor.isBeamdeskHands {
			beamdeskHandsGraphic
		} else if visualDescriptor.isXiaomiRemote {
			xiaomiRemoteGraphic
		} else if isOuraRing {
			ouraRingGraphic
		} else if isS29Ring {
			s29RingGraphic
		} else if visualDescriptor.isAzeronCyborg {
			azeronCyborgGraphic
		} else if visualDescriptor.isHIDJoystick {
			hidJoystickGraphic
		} else if visualDescriptor.isFootPedal {
			footPedalGraphic
		} else if visualDescriptor.isMiniKeypad {
			miniKeypadGraphic
		} else if visualDescriptor.isMXMaster {
			mxMasterGraphic
		} else if visualDescriptor.isSurfaceDial {
			surfaceDialGraphic
		} else if isAppleTVRemote {
			appleTVRemoteGraphic
		} else if isWiimote {
			wiimoteGraphic
		} else if let layout = visualDescriptor.joyConLayout {
			joyConGraphic(layout: layout)
		} else {
			controllerGraphic
		}
    }

    private var controllerGraphic: some View {
        let style = minimapStyle
        let size = style.previewSize
        let scale = graphicWidth / size.width

        return ZStack {
            ControllerBodyView(style: style)
                .frame(width: size.width, height: size.height)

            ControllerAnalogOverlay(
                controllerService: controllerService,
                descriptor: visualDescriptor,
                onButtonTap: { _ in }
            )
            .frame(width: size.width, height: size.height)
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(scale)
        .frame(width: graphicWidth, height: (size.height * scale).rounded())
    }

    // MARK: - Apple TV Remote Graphic

    /// The exact same Siri Remote minimap as the Buttons tab, scaled down.
	private var xiaomiRemoteGraphic: some View {
		let size = XiaomiRemoteMinimapView.previewSize
		let scale: CGFloat = 160 / size.height
		return XiaomiRemoteMinimapView(pressedButtons: controllerService.activeButtons)
			.scaleEffect(scale).frame(width: size.width * scale, height: size.height * scale)
	}

    private var appleTVRemoteGraphic: some View {
        let size = AppleTVRemoteMinimapView.previewSize
		let height: CGFloat = 160
        let scale = height / size.height

        return AppleTVRemoteMinimapView(controllerService: controllerService)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: graphicWidth, height: height)
    }

    private var wiimoteGraphic: some View {
        let size = WiimoteMinimapView.previewSize
		let height: CGFloat = 160
        let scale = height / size.height

        return WiimoteMinimapView(controllerService: controllerService)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: graphicWidth, height: height)
    }

    private func joyConGraphic(layout: JoyConLayout) -> some View {
        let size = JoyConMinimapView.previewSize(for: layout)
		let height: CGFloat = 160
        let scale = height / size.height

        return JoyConMinimapView(layout: layout, controllerService: controllerService)
            .frame(width: size.width, height: size.height)
            .scaleEffect(scale)
            .frame(width: (size.width * scale).rounded(), height: height)
    }

	private var ouraRingGraphic: some View {
		let size = OuraRingMinimapView.previewSize
		let scale = graphicWidth / size.width

		return OuraRingMinimapView(isTapPressed: controllerService.activeButtons.contains { $0.isOuraRingOnly })
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

	private var beamdeskHandsGraphic: some View {
		let size = BeamdeskHandsMinimapView.previewSize
		let scale = graphicWidth / size.width
		return BeamdeskHandsMinimapView(pressedButtons: controllerService.activeButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

	private var mxMasterGraphic: some View {
		let size = MXMasterMinimapView.previewSize
		let scale = graphicWidth / size.width

		return MXMasterMinimapView(pressedButtons: controllerService.activeButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

	private var surfaceDialGraphic: some View {
		let size = SurfaceDialMinimapView.previewSize
		let scale = graphicWidth / size.width

		return SurfaceDialMinimapView(pressedButtons: controllerService.activeButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

	private var miniKeypadGraphic: some View {
		let size = MiniKeypadMinimapView.previewSize
		let scale = graphicWidth / size.width

		return MiniKeypadMinimapView(pressedButtons: controllerService.activeButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

	private var footPedalGraphic: some View {
		let size = FootPedalMinimapView.previewSize
		let scale = graphicWidth / size.width

		return FootPedalMinimapView(pressedButtons: controllerService.activeButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

	private var azeronCyborgGraphic: some View {
		let size = AzeronCyborgMinimapView.previewSize
		let scale = graphicWidth / size.width

		return AzeronCyborgMinimapView(calibration: .shared, pressedButtons: controllerService.activeButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

	private var hidJoystickGraphic: some View {
		let buttons = visualDescriptor.numberedButtons
		let size = NumberedButtonPanelView.previewSize(buttonCount: buttons.count)
		let scale = graphicWidth / size.width

		return NumberedButtonPanelView(buttons: buttons, pressedButtons: controllerService.activeButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

	private var s29RingGraphic: some View {
		let size = S29RingMinimapView.previewSize
		let scale = graphicWidth / size.width

		return S29RingMinimapView(pressedButtons: controllerService.activeButtons)
			.frame(width: size.width, height: size.height)
			.scaleEffect(scale)
			.frame(width: graphicWidth, height: (size.height * scale).rounded())
	}

    // MARK: - Display Logic

    /// Shows held actions when modifiers are held, otherwise shows last single action.
    /// When a non-held action fires while modifiers are held, combines both (e.g. "⌘ + →").
    private var displayActionText: String {
        if !inputLogService.heldActions.isEmpty {
            var parts = inputLogService.heldActions
            // Include the latest non-held action alongside held modifiers
            if !lastActionText.isEmpty && !parts.contains(lastActionText) {
                parts.append(lastActionText)
            }
            return parts.joined(separator: " + ")
        }
        return lastActionText
    }

    private var displayActionOpacity: Double {
        if !inputLogService.heldActions.isEmpty {
            return 1.0
        }
        return lastActionOpacity
    }

    // MARK: - Helpers

    private func showAction(_ entry: InputLogEntry) {
        hideTimer?.invalidate()
        lastActionText = entry.actionDescription
        lastActionOpacity = 1.0

        hideTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { _ in
            Task { @MainActor in
                self.lastActionOpacity = 0
            }
        }
    }
}
