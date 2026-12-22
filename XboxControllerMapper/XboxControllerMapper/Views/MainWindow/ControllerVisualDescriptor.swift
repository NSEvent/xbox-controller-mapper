import Foundation

/// Resolved controller family for the mapping canvas. This is the view-facing
/// descriptor layer between persisted preview choices / active hardware state
/// and the SwiftUI rows/minimap branches.
enum ControllerVisualFamily: Equatable {
	case xbox
	case xboxElite
	case dualSense
	case dualSenseEdge
	case dualShock
	case nintendo
	/// One Joy-Con held vertically, or a pair: Pro Controller identities
	/// plus each Joy-Con's SL/SR (see JoyConMapping).
	case joyCon(JoyConLayout)
	case steam
	case eightBitDo(EightBitDoMinimapModel)
	/// Elite-shaped 8BitDo pad (sticks, triggers, four back paddles). Kept
	/// apart from `.eightBitDo` — that family drives the small-pad minimaps
	/// and Nintendo-style labels, which don't fit this layout.
	case eightBitDoUltimate2
	case appleTVRemote
	case xiaomiRemote
	case ouraRing
	case s29Ring
	case footPedal
	case miniKeypad
	case mxMaster
	case surfaceDial
	case beamdeskHands
	case wiimote
	/// Generic HID joystick with numbered buttons (button boxes, flight sticks).
	case hidJoystick
	/// Azeron Cyborg one-handed keypad: numbered buttons placed on its keys
	/// by the user's calibration, plus the thumbstick and 4-way rocker.
	case azeronCyborg
}

struct ControllerVisualDescriptor: Equatable {
	let family: ControllerVisualFamily
	/// Star uses the Nintendo Capture binding in Switch mode. Keep it
	/// editable offline, but D-input firmware consumes the live Turbo key.
	var eightBitDoStarIsCapture: Bool = false
	/// The connected numbered-button device. Nil (previews, no device)
	/// shows all 32 buttons, a stick and a d-pad on the numbered layouts.
	var hidDevice: NumberedHIDDevice? = nil

	var isAppleTVRemote: Bool {
		family == .appleTVRemote
	}

	var isOuraRing: Bool {
		family == .ouraRing
	}

	var isBeamdeskHands: Bool {
		family == .beamdeskHands
	}

	var isS29Ring: Bool {
		family == .s29Ring
	}

	var isXiaomiRemote: Bool { family == .xiaomiRemote }

	var isFootPedal: Bool { family == .footPedal }

	var isMiniKeypad: Bool { family == .miniKeypad }

	var isMXMaster: Bool { family == .mxMaster }

	var isSurfaceDial: Bool { family == .surfaceDial }

	var isHIDJoystick: Bool { family == .hidJoystick }

	var isAzeronCyborg: Bool { family == .azeronCyborg }

	/// Devices whose buttons are numbered HID buttons rather than gamepad names.
	var usesNumberedButtons: Bool { isHIDJoystick || isAzeronCyborg }

	var numberedButtons: [ControllerButton] {
		usesNumberedButtons ? (hidDevice?.buttons ?? ControllerButton.numberedHIDButtons) : []
	}

	/// Buttons an inferred gamepad has beyond the ones it can name.
	var extraNumberedButtons: [ControllerButton] {
		guard !usesNumberedButtons, let hidDevice, hidDevice.kind == .gamepadExtras else { return [] }
		return hidDevice.buttons
	}

	var numberedHasStick: Bool { hidDevice?.hasStick ?? true }

	var numberedHasHat: Bool { hidDevice?.hasHat ?? true }

	/// Non-gamepad devices with their own canvas: no sticks, triggers,
	/// shoulders, or system-button rows.
	private var isAuxiliaryInputDevice: Bool {
		isOuraRing || isBeamdeskHands || isS29Ring || isXiaomiRemote || isFootPedal || isMiniKeypad || isMXMaster || isSurfaceDial
	}

	var isPlayStation: Bool {
		switch family {
		case .dualSense, .dualSenseEdge, .dualShock:
			return true
		default:
			return false
		}
	}

	var isDualSense: Bool {
		switch family {
		case .dualSense, .dualSenseEdge:
			return true
		default:
			return false
		}
	}

	var isDualSenseEdge: Bool {
		family == .dualSenseEdge
	}

	var isDualShock: Bool {
		family == .dualShock
	}

	/// Elite-style layout (four back paddles): the Xbox Elite Series 2, or the
	/// 8BitDo Ultimate 2, which reuses the Elite preview.
	var isXboxElite: Bool {
		family == .xboxElite || family == .eightBitDoUltimate2
	}

	var isEightBitDoUltimate2: Bool {
		family == .eightBitDoUltimate2
	}

	var isSteamController: Bool {
		family == .steam
	}

	/// Nintendo labels (L/R, ZL/ZR, +/−, Capture, Home): the Pro Controller
	/// and Joy-Cons, which share its identities.
	var isNintendo: Bool {
		family == .nintendo || isJoyCon
	}

	var isWiimote: Bool {
		family == .wiimote
	}

	var joyConLayout: JoyConLayout? {
		if case let .joyCon(layout) = family { return layout }
		return nil
	}

	var isJoyCon: Bool { joyConLayout != nil }

	var eightBitDoModel: EightBitDoMinimapModel? {
		if case let .eightBitDo(model) = family {
			return model
		}
		return nil
	}

	var isStickless: Bool {
		eightBitDoModel?.isStickless == true
	}

	var hasSticks: Bool {
		!isStickless && !isAuxiliaryInputDevice && !isAppleTVRemote && !isWiimote
	}

	var supportsMotionGestures: Bool {
		isPlayStation || isSteamController
	}

	/// The command wheel is driven by the right stick.
	var supportsCommandWheel: Bool {
		hasSticks && !usesNumberedButtons && (joyConLayout?.includes(.right) ?? true)
	}

	var hasTriggers: Bool {
		eightBitDoModel != .zero2
			&& !isAuxiliaryInputDevice
			&& !isAppleTVRemote
			&& !isWiimote
			&& !usesNumberedButtons
	}

	/// Exact logical controls represented by this descriptor's editor. Keep
	/// configuration inventory on the same availability truth as the canvas.
	var supportedButtons: Set<ControllerButton> {
		var buttons: Set<ControllerButton>
		switch family {
		case .ouraRing:
			return Set(ControllerButton.ouraRingButtons)
		case .beamdeskHands:
			return Set(ControllerButton.beamdeskHandButtons)
		case .s29Ring:
			return Set(ControllerButton.s29RingButtons)
		case .footPedal:
			return Set(ControllerButton.footPedalButtons)
		case .miniKeypad:
			return Set(ControllerButton.miniKeypadButtons)
		case .mxMaster:
			return Set(ControllerButton.mxMasterButtons)
		case .surfaceDial:
			return Set(ControllerButton.surfaceDialButtons)
		case .appleTVRemote:
			return Set(ControllerButton.appleTVRemoteButtons)
		case .xiaomiRemote:
			return Set(ControllerButton.xiaomiRemoteButtons)
		case let .joyCon(layout):
			// Only the halves that are connected: a (L) has no face buttons
			// or right stick, a (R) no d-pad or left stick.
			return JoyConMapping.supportedButtons(for: layout)
		case .hidJoystick, .azeronCyborg:
			// One stick (the first two axes) and the hat as a d-pad.
			var buttons = Set(numberedButtons)
			if numberedHasHat {
				buttons.formUnion([.dpadUp, .dpadDown, .dpadLeft, .dpadRight])
			}
			if numberedHasStick {
				buttons.insert(.leftThumbstick)
				buttons.formUnion(ControllerButton.allCases.filter { $0.joystickSide == .left })
			}
			return buttons
		case .wiimote:
			// Eleven physical controls: A, B (trigger), 1, 2, +, −, Home,
			// d-pad. The power button is hardware-only (hold = remote off)
			// and never appears in HID reports, so it is not mappable.
			return [
				.a, .b, .x, .y, .menu, .view, .xbox,
				.dpadUp, .dpadDown, .dpadLeft, .dpadRight,
			]
		case .dualShock:
			buttons = Set(ControllerButton.dualShockButtons)
		case .dualSense:
			buttons = Set(ControllerButton.dualSenseButtons)
		case .dualSenseEdge:
			buttons = Set(ControllerButton.dualSenseButtons)
			buttons.formUnion([.leftPaddle, .rightPaddle, .leftFunction, .rightFunction])
		case .steam:
			buttons = Set(ControllerButton.xboxButtons)
			buttons.formUnion(ControllerButton.allCases.filter(\.isSteamControllerOnly))
			buttons.formUnion(ControllerButton.xboxEliteButtons)
			buttons.formUnion([.leftPaddle, .rightPaddle, .leftFunction, .rightFunction])
		case .xboxElite:
			buttons = Set(ControllerButton.xboxButtons)
			buttons.remove(.share)
			buttons.formUnion(ControllerButton.xboxEliteButtons)
			buttons.formUnion([.leftPaddle, .rightPaddle, .leftFunction, .rightFunction])
		case .eightBitDoUltimate2:
			buttons = Set(ControllerButton.xboxButtons)
			buttons.remove(.share)
			buttons.formUnion(ControllerButton.xboxEliteButtons)
		case .xbox, .nintendo:
			buttons = Set(family == .nintendo ? ControllerButton.nintendoButtons : ControllerButton.xboxButtons)
		case let .eightBitDo(model):
			buttons = Set(ControllerButton.xboxButtons)
			if !eightBitDoStarIsCapture { buttons.remove(.share) }
			if model == .zero2 { buttons.remove(.xbox) }
		}

		if isStickless {
			buttons.remove(.leftThumbstick)
			buttons.remove(.rightThumbstick)
			buttons.subtract(ControllerButton.allCases.filter(\.isJoystickDirection))
		}
		if !hasTriggers {
			buttons.remove(.leftTrigger)
			buttons.remove(.rightTrigger)
		}
		buttons.formUnion(extraNumberedButtons)
		return buttons
	}

	var displayName: String {
		switch family {
		case .xbox: return "Xbox"
		case .xboxElite: return "Xbox Elite"
		case .dualSense: return "DualSense"
		case .dualSenseEdge: return "DualSense Edge"
		case .dualShock: return "DualShock 4"
		case .nintendo: return "Nintendo"
		case let .joyCon(layout): return layout.displayName
		case .wiimote: return "Wii Remote"
		case .steam: return "Steam Controller"
		case .eightBitDo(.zero2): return "8BitDo Zero 2"
		case .eightBitDo(.micro): return "8BitDo Micro"
		case .eightBitDo(.lite2): return "8BitDo Lite 2"
		case .eightBitDo(.liteSE): return "8BitDo Lite SE"
		case .eightBitDoUltimate2: return "8BitDo Ultimate 2"
		case .appleTVRemote: return "Apple TV Remote"
		case .xiaomiRemote: return XiaomiRemoteIdentity.displayName
		case .ouraRing: return "Oura Ring"
		case .s29Ring: return S29RingIdentity.displayName
		case .footPedal: return FootPedalIdentity.displayName
		case .miniKeypad: return MiniKeypadIdentity.displayName
		case .mxMaster: return MXMasterIdentity.displayName
		case .surfaceDial: return SurfaceDialIdentity.displayName
		case .beamdeskHands: return "Beamdesk Hands"
		case .hidJoystick: return "Generic Joystick"
		case .azeronCyborg: return AzeronCyborgIdentity.displayName
		}
	}

	var showsPlayStationTouchpad: Bool {
		isPlayStation && !isSteamController
	}

	var showsSteamTouchpads: Bool {
		isSteamController
	}

	var showsDualSenseEdgeControls: Bool {
		isDualSenseEdge
	}

	var showsGripOrPaddleSection: Bool {
		isXboxElite || isSteamController
	}

	var gripOrPaddleSectionTitle: String {
		if isSteamController { return "STEAM GRIP BUTTONS" }
		return isEightBitDoUltimate2 ? "BACK PADDLES" : "ELITE PADDLES"
	}

	var minimapStyle: ControllerMinimapStyle? {
		switch family {
		case .xbox:
			return .xbox
		case .xboxElite:
			return .xboxElite
		case .dualSense:
			return .dualSense
		case .dualSenseEdge:
			return .dualSenseEdge
		case .dualShock:
			return .dualShock
		case .nintendo:
			return .nintendo
		case .steam:
			return .steam
		case let .eightBitDo(model):
			return model.minimapStyle
		case .eightBitDoUltimate2:
			return .eightBitDoUltimate2
		case .appleTVRemote:
			return nil
		case .ouraRing, .s29Ring, .xiaomiRemote, .footPedal, .miniKeypad, .mxMaster, .surfaceDial:
			return nil
		case .beamdeskHands:
			return nil
		case .wiimote, .joyCon, .hidJoystick, .azeronCyborg:
			return nil
		}
	}

	func shoulderButtons(side: JoystickSide) -> [ControllerButton] {
		if isAuxiliaryInputDevice || isAppleTVRemote || isWiimote || usesNumberedButtons { return [] }
		if let joyConLayout {
			let half: JoyConSide = side == .left ? .left : .right
			guard joyConLayout.includes(half) else { return [] }
			return side == .left ? [.leftTrigger, .leftBumper] : [.rightTrigger, .rightBumper]
		}
		switch side {
		case .left:
			return hasTriggers ? [.leftTrigger, .leftBumper] : [.leftBumper]
		case .right:
			return hasTriggers ? [.rightTrigger, .rightBumper] : [.rightBumper]
		}
	}

	var leftSystemButtons: [ControllerButton] {
		if isAuxiliaryInputDevice || usesNumberedButtons { return [] }
		if let joyConLayout { return joyConLayout.includes(.left) ? [.view, .share] : [] }
		if eightBitDoModel == .micro { return eightBitDoStarIsCapture ? [.view, .share] : [.view] }
		var buttons: [ControllerButton] = [.view]
		if eightBitDoModel != .zero2 {
			buttons.append(.xbox)
		}
		return buttons
	}

	var rightSystemButtons: [ControllerButton] {
		if isAuxiliaryInputDevice || usesNumberedButtons { return [] }
		if isWiimote { return [.menu] }
		if let joyConLayout { return joyConLayout.includes(.right) ? [.menu, .xbox] : [] }
		var buttons: [ControllerButton] = [.menu]
		if isDualSense {
			buttons.append(.micMute)
		} else if eightBitDoModel == .micro {
			buttons.append(.xbox)
		} else if !isDualShock && (!isXboxElite || isSteamController) && eightBitDoModel == nil {
			buttons.append(.share)
		}
		return buttons
	}
}

enum ControllerLEDPresentationPolicy {
	static func supportsPlayerAndMuteLEDs(
		descriptor: ControllerVisualDescriptor,
		previewLayout: ControllerPreviewLayout,
		activeConnectionIsBluetooth: Bool
	) -> Bool {
		guard descriptor.isDualSense else { return false }
		return previewLayout != .active || !activeConnectionIsBluetooth
	}
}

extension ControllerVisualDescriptor {
	static func concrete(for layout: ControllerPreviewLayout) -> ControllerVisualDescriptor? {
		switch layout {
		case .active:
			return nil
		case .xbox:
			return ControllerVisualDescriptor(family: .xbox)
		case .xboxElite:
			return ControllerVisualDescriptor(family: .xboxElite)
		case .dualSense:
			return ControllerVisualDescriptor(family: .dualSense)
		case .dualSenseEdge:
			return ControllerVisualDescriptor(family: .dualSenseEdge)
		case .dualShock:
			return ControllerVisualDescriptor(family: .dualShock)
		case .nintendo:
			return ControllerVisualDescriptor(family: .nintendo)
		case .joyConLeft:
			return ControllerVisualDescriptor(family: .joyCon(.left))
		case .joyConRight:
			return ControllerVisualDescriptor(family: .joyCon(.right))
		case .joyConPair:
			return ControllerVisualDescriptor(family: .joyCon(.pair))
		case .steam:
			return ControllerVisualDescriptor(family: .steam)
		case .eightBitDoZero2:
			return ControllerVisualDescriptor(family: .eightBitDo(.zero2))
		case .eightBitDoMicro:
			return ControllerVisualDescriptor(family: .eightBitDo(.micro), eightBitDoStarIsCapture: true)
		case .eightBitDoLite2:
			return ControllerVisualDescriptor(family: .eightBitDo(.lite2))
		case .eightBitDoLiteSE:
			return ControllerVisualDescriptor(family: .eightBitDo(.liteSE))
		case .eightBitDoUltimate2:
			return ControllerVisualDescriptor(family: .eightBitDoUltimate2)
		case .appleTVRemote:
			return ControllerVisualDescriptor(family: .appleTVRemote)
		case .xiaomiRemote:
			return ControllerVisualDescriptor(family: .xiaomiRemote)
		case .ouraRing:
			return ControllerVisualDescriptor(family: .ouraRing)
		case .s29Ring:
			return ControllerVisualDescriptor(family: .s29Ring)
		case .footPedal:
			return ControllerVisualDescriptor(family: .footPedal)
		case .miniKeypad:
			return ControllerVisualDescriptor(family: .miniKeypad)
		case .mxMaster:
			return ControllerVisualDescriptor(family: .mxMaster)
		case .surfaceDial:
			return ControllerVisualDescriptor(family: .surfaceDial)
		case .beamdeskHands:
			return ControllerVisualDescriptor(family: .beamdeskHands)
		case .wiimote:
			return ControllerVisualDescriptor(family: .wiimote)
		case .hidJoystick:
			return ControllerVisualDescriptor(family: .hidJoystick)
		case .azeronCyborg:
			return ControllerVisualDescriptor(family: .azeronCyborg)
		}
	}

	static func active(from state: ControllerPresentationState) -> ControllerVisualDescriptor {
		var descriptor: ControllerVisualDescriptor
		switch state.numberedHIDDevice?.kind {
		case .azeronCyborg?: descriptor = ControllerVisualDescriptor(family: .azeronCyborg)
		case .joystick?: descriptor = ControllerVisualDescriptor(family: .hidJoystick)
		case .gamepadExtras?, nil: descriptor = gamepad(from: state)
		}
		descriptor.hidDevice = state.numberedHIDDevice
		return descriptor
	}

	private static func gamepad(from state: ControllerPresentationState) -> ControllerVisualDescriptor {
		if state.isAppleTVRemote {
			return ControllerVisualDescriptor(family: .appleTVRemote)
		}
		if state.isEightBitDoUltimate2 {
			return ControllerVisualDescriptor(family: .eightBitDoUltimate2)
		}
		if let model = state.eightBitDoModel {
			return ControllerVisualDescriptor(family: .eightBitDo(model), eightBitDoStarIsCapture: model == .micro && state.isNintendo)
		}
		switch state.controllerType {
		case .xbox:
			return ControllerVisualDescriptor(family: .xbox)
		case .xboxElite:
			return ControllerVisualDescriptor(family: .xboxElite)
		case .dualSense:
			return ControllerVisualDescriptor(family: .dualSense)
		case .dualSenseEdge:
			return ControllerVisualDescriptor(family: .dualSenseEdge)
		case .dualShock:
			return ControllerVisualDescriptor(family: .dualShock)
		case .nintendo(.left):
			return ControllerVisualDescriptor(family: .joyCon(.left))
		case .nintendo(.right):
			return ControllerVisualDescriptor(family: .joyCon(.right))
		case .nintendo(.pair):
			return ControllerVisualDescriptor(family: .joyCon(.pair))
		case .nintendo:
			return ControllerVisualDescriptor(family: .nintendo)
		case .steam:
			return ControllerVisualDescriptor(family: .steam)
		case .appleTVRemote:
			return ControllerVisualDescriptor(family: .appleTVRemote)
		case .wiimote:
			return ControllerVisualDescriptor(family: .wiimote)
		}
	}

	static func active(using service: ControllerService) -> ControllerVisualDescriptor {
		var descriptor = active(
			from: service.threadSafeControllerPresentationState,
			ouraRingIsActive: service.isOuraRingActiveInputSource,
			beamdeskHandsAreActive: service.isBeamdeskHandsActiveInputSource,
			s29RingIsActive: service.isS29RingActiveInputSource,
			xiaomiRemoteIsActive: service.isXiaomiRemoteActiveInputSource,
			footPedalIsActive: service.isFootPedalActiveInputSource,
			miniKeypadIsActive: service.isMiniKeypadActiveInputSource,
			mxMasterIsActive: service.isMXMasterActiveInputSource,
			surfaceDialIsActive: service.isSurfaceDialActiveInputSource
		)
		// The active layout can retain the last Micro after disconnect.
		if !service.isConnected && descriptor.eightBitDoModel == .micro {
			descriptor.eightBitDoStarIsCapture = true
		}
		return descriptor
	}

	static func active(
		from state: ControllerPresentationState,
		ouraRingIsActive: Bool,
		beamdeskHandsAreActive: Bool,
		s29RingIsActive: Bool = false,
		xiaomiRemoteIsActive: Bool = false,
		footPedalIsActive: Bool = false,
		miniKeypadIsActive: Bool = false,
		mxMasterIsActive: Bool = false,
		surfaceDialIsActive: Bool = false
	) -> ControllerVisualDescriptor {
		if xiaomiRemoteIsActive { return ControllerVisualDescriptor(family: .xiaomiRemote) }
		if ouraRingIsActive {
			return ControllerVisualDescriptor(family: .ouraRing)
		}
		if s29RingIsActive {
			return ControllerVisualDescriptor(family: .s29Ring)
		}
		if footPedalIsActive {
			return ControllerVisualDescriptor(family: .footPedal)
		}
		if miniKeypadIsActive {
			return ControllerVisualDescriptor(family: .miniKeypad)
		}
		if surfaceDialIsActive {
			return ControllerVisualDescriptor(family: .surfaceDial)
		}
		if beamdeskHandsAreActive {
			return ControllerVisualDescriptor(family: .beamdeskHands)
		}
		if mxMasterIsActive {
			return ControllerVisualDescriptor(family: .mxMaster)
		}
		return active(from: state)
	}

	static func resolved(
		previewLayout: ControllerPreviewLayout,
		presentationState: ControllerPresentationState
	) -> ControllerVisualDescriptor {
		guard var descriptor = concrete(for: previewLayout) else { return active(from: presentationState) }
		descriptor.eightBitDoStarIsCapture = descriptor.eightBitDoModel == .micro && presentationState.isNintendo
		// Carry the device's real buttons into its own layout (and a gamepad's
		// extras into the layout it is shown as), never into other previews.
		let active = active(from: presentationState)
		if descriptor.family == active.family {
			descriptor.hidDevice = active.hidDevice
		}
		return descriptor
	}

	static func resolved(previewLayout: ControllerPreviewLayout, using service: ControllerService) -> ControllerVisualDescriptor {
		guard previewLayout != .active else { return active(using: service) }
		guard service.isConnected else { return concrete(for: previewLayout)! }
		return resolved(previewLayout: previewLayout, presentationState: service.threadSafeControllerPresentationState)
	}
}

// Mapping and input workflows share the Buttons selection. Hardware capabilities
// for HID, LEDs, and motion remain in ControllerPresentationState.
extension ControllerVisualDescriptor {
	static func inputWorkflow(profile: Profile?, using service: ControllerService) -> ControllerVisualDescriptor {
		resolved(previewLayout: profile?.controllerPreviewLayout ?? .active, using: service)
	}
	func buttonLabel(_ button: ControllerButton) -> String {
		button.displayName(forDualSense: isPlayStation, forNintendo: isNintendo, forAppleTVRemote: isAppleTVRemote, forEightBitDo: eightBitDoModel != nil, forWiimote: isWiimote)
	}
}
