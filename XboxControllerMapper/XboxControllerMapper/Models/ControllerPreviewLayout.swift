import Foundation

enum ControllerPreviewLayout: String, Codable, CaseIterable, Identifiable {
	case active
	case xbox
	case xboxElite
	case dualSense
	case dualSenseEdge
	case dualShock
	case nintendo
	case joyConLeft
	case joyConRight
	case joyConPair
	case wiimote
	case steam
	case eightBitDoZero2
	case eightBitDoMicro
	case eightBitDoLite2
	case eightBitDoLiteSE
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
	case hidJoystick
	case azeronCyborg

	var id: String { rawValue }

	static var concreteLayouts: [ControllerPreviewLayout] {
		allCases.filter { $0 != .active }
	}

	var displayName: String {
		switch self {
		case .active: return "Active Controller"
		case .xbox: return "Xbox"
		case .xboxElite: return "Xbox Elite"
		case .dualSense: return "DualSense"
		case .dualSenseEdge: return "DualSense Edge"
		case .dualShock: return "DualShock 4"
		case .nintendo: return "Nintendo"
		case .joyConLeft: return "Joy-Con (L)"
		case .joyConRight: return "Joy-Con (R)"
		case .joyConPair: return "Joy-Con Pair"
		case .wiimote: return "Wii Remote"
		case .steam: return "Steam"
		case .eightBitDoZero2: return "8BitDo Zero 2"
		case .eightBitDoMicro: return "8BitDo Micro"
		case .eightBitDoLite2: return "8BitDo Lite 2"
		case .eightBitDoLiteSE: return "8BitDo Lite SE"
		case .eightBitDoUltimate2: return "8BitDo Ultimate 2"
		case .appleTVRemote: return "Apple TV Remote"
		case .xiaomiRemote: return XiaomiRemoteIdentity.displayName
		case .ouraRing: return "Oura Ring"
		case .s29Ring: return "S29 Ring"
		case .footPedal: return FootPedalIdentity.displayName
		case .miniKeypad: return MiniKeypadIdentity.displayName
		case .mxMaster: return MXMasterIdentity.displayName
		case .surfaceDial: return SurfaceDialIdentity.displayName
		case .beamdeskHands: return "Beamdesk Hands"
		case .hidJoystick: return "Generic Joystick"
		case .azeronCyborg: return AzeronCyborgIdentity.displayName
		}
	}

	var platformLabel: String {
		switch self {
		case .active: return "Connected device"
		case .xbox: return "Xbox Series X|S / One"
		case .xboxElite: return "Xbox Elite Series 2"
		case .dualSense: return "PS5"
		case .dualSenseEdge: return "PS5 (Edge)"
		case .dualShock: return "PS4"
		case .nintendo: return "Switch Pro / Joy-Con pair"
		case .joyConLeft, .joyConRight: return "Single Joy-Con, vertical"
		case .joyConPair: return "Both Joy-Cons (L/R)"
		case .wiimote: return "Wii Remote (Bluetooth)"
		case .steam: return "Steam Controller"
		case .eightBitDoZero2: return "Keychain Bluetooth pad"
		case .eightBitDoMicro: return "Micro Bluetooth pad"
		case .eightBitDoLite2: return "Switch / D-input modes"
		case .eightBitDoLiteSE: return "Switch / D-input modes"
		case .eightBitDoUltimate2: return "Ultimate 2 Wireless"
		case .appleTVRemote: return "Apple TV Siri Remote"
		case .xiaomiRemote: return "RC003 Bluetooth remote"
		case .ouraRing: return "Oura Ring 3 / 4"
		case .s29Ring: return "Bluetooth button ring"
		case .footPedal: return "Three-pedal USB foot pedal"
		case .miniKeypad: return "Three-key USB macro keypad"
		case .mxMaster: return "Logitech MX Master 3 / 3S mouse"
		case .surfaceDial: return "Microsoft Surface Dial"
		case .beamdeskHands: return "Meta Quest hand tracking"
		case .hidJoystick: return "Button box / flight stick (numbered buttons)"
		case .azeronCyborg: return "One-handed gaming keypad"
		}
	}

	var systemImage: String {
		switch self {
		case .active: return "dot.radiowaves.left.and.right"
		case .xbox, .xboxElite: return "xbox.logo"
		case .dualSense, .dualSenseEdge, .dualShock: return "playstation.logo"
		case .nintendo: return "house"
		case .joyConLeft: return "l.joystick"
		case .joyConRight: return "r.joystick"
		case .joyConPair: return "gamecontroller"
		case .wiimote: return "av.remote"
		case .steam: return "gamecontroller"
		case .eightBitDoZero2, .eightBitDoMicro: return "gamecontroller.circle"
		case .eightBitDoLite2, .eightBitDoLiteSE: return "gamecontroller.circle.fill"
		case .eightBitDoUltimate2: return "gamecontroller.fill"
		case .appleTVRemote: return "appletvremote.gen3"
		case .xiaomiRemote: return "av.remote"
		case .ouraRing: return "circle.dashed"
		case .s29Ring: return "circle.circle"
		case .footPedal: return "shoeprints.fill"
		case .miniKeypad: return "keyboard.fill"
		case .mxMaster: return "computermouse.fill"
		case .surfaceDial: return "dial.medium.fill"
		case .beamdeskHands: return "hand.raised.fingers.spread"
		case .hidJoystick: return "button.programmable"
		case .azeronCyborg: return "hand.raised.fill"
		}
	}
}
