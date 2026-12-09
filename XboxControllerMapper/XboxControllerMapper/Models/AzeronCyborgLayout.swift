import Foundation
import Combine
import CoreGraphics

/// Which part of the hand a Cyborg key sits under.
enum AzeronFinger: String, CaseIterable, Codable, Sendable {
	case thumb, index, middle, ring, pinky

	var displayName: String {
		switch self {
		case .thumb: return "Thumb"
		case .index: return "Index"
		case .middle: return "Middle"
		case .ring: return "Ring"
		case .pinky: return "Pinky"
		}
	}
}

/// One physical key on the Cyborg drawing. Azeron keys emit whatever joystick
/// button the user's Azeron profile assigns, so a key has no fixed button;
/// `AzeronCyborgCalibration` records which button each key sends.
struct AzeronCyborgKey: Identifiable, Equatable, Sendable {
	enum Shape: Sendable {
		/// Fingertip cap at the end of a tower.
		case cap
		/// Flat pad the fingertip presses down.
		case pad
		/// Slim side paddle.
		case paddle
		/// Hook the fingertip pulls back toward the palm.
		case hook
		/// Block jutting out beside the index or pinky tower.
		case block
		/// Round button (thumb nub, stick press).
		case round
	}

	let id: String
	let finger: AzeronFinger
	let name: String
	/// Center in right-hand canvas coordinates (`AzeronCyborgLayout.canvasSize`).
	let center: CGPoint
	let size: CGSize
	var shape: Shape = .pad
	/// Tilt in degrees for the right hand, following its tower's fan.
	var angle: Double = 0

	var displayName: String { "\(finger.displayName) · \(name)" }
}

/// Key geometry for a right-hand Cyborg viewed from above, fingers pointing
/// up: the thumb arm (stick, thumb nub, thumb paddle) on the left and the
/// index → pinky towers fanning out over the palm rest, after Azeron's
/// product photos. Index and pinky towers carry six keys, middle and ring
/// five. The stick's 4-way (hat) mode is drawn as chevrons around it. A
/// left-hand unit is the mirror image. Keys the drawing has but a unit lacks
/// are skipped during calibration; buttons it has but the drawing lacks stay
/// mappable as "Other Buttons".
enum AzeronCyborgLayout {
	static let canvasSize = CGSize(width: 360, height: 320)

	struct Tower: Sendable {
		let finger: AzeronFinger
		/// Where the tower meets the palm rest.
		let base: CGPoint
		let length: CGFloat
		/// Fan angle in degrees; negative leans toward the thumb.
		let angle: Double
		static let width: CGFloat = 46
	}

	/// The middle finger reaches furthest, the pinky sits lowest.
	static let towers: [Tower] = [
		Tower(finger: .index, base: CGPoint(x: 146, y: 186), length: 122, angle: -7),
		Tower(finger: .middle, base: CGPoint(x: 198, y: 180), length: 142, angle: -2),
		Tower(finger: .ring, base: CGPoint(x: 249, y: 184), length: 130, angle: 4),
		Tower(finger: .pinky, base: CGPoint(x: 297, y: 196), length: 122, angle: 10),
	]

	static let stickCenter = CGPoint(x: 72, y: 184)
	static let stickHousingRadius: CGFloat = 32
	/// Thumb arm: from under the stick housing out to the paddle.
	static let thumbArmStart = CGPoint(x: 96, y: 214)
	static let thumbArmEnd = CGPoint(x: 40, y: 272)

	/// Calibration order: thumb, then each tower from fingertip to palm.
	static let keys: [AzeronCyborgKey] = thumbKeys + towers.flatMap(towerKeys)

	private static let thumbKeys: [AzeronCyborgKey] = [
		AzeronCyborgKey(id: "thumb.upper", finger: .thumb, name: "Upper",
			center: CGPoint(x: 90, y: 136), size: CGSize(width: 20, height: 20), shape: .round),
		AzeronCyborgKey(id: "thumb.lower", finger: .thumb, name: "Lower",
			center: CGPoint(x: 38, y: 276), size: CGSize(width: 36, height: 22), shape: .cap, angle: -40),
		AzeronCyborgKey(id: "thumb.stickPress", finger: .thumb, name: "Stick Press",
			center: stickCenter, size: CGSize(width: 26, height: 26), shape: .round),
	]

	/// Point `along` the tower from its base (toward the tip) and `across` it
	/// (positive toward the pinky side).
	static func point(on tower: Tower, along: CGFloat, across: CGFloat) -> CGPoint {
		let radians = tower.angle * .pi / 180
		return CGPoint(
			x: tower.base.x + along * CGFloat(sin(radians)) + across * CGFloat(cos(radians)),
			y: tower.base.y - along * CGFloat(cos(radians)) + across * CGFloat(sin(radians))
		)
	}

	private static func towerKeys(_ tower: Tower) -> [AzeronCyborgKey] {
		let tip = tower.length
		func key(_ slot: String, _ name: String, along: CGFloat, across: CGFloat = 0,
		         _ size: CGSize, _ shape: AzeronCyborgKey.Shape) -> AzeronCyborgKey {
			AzeronCyborgKey(id: "\(tower.finger.rawValue).\(slot)", finger: tower.finger, name: name,
				center: point(on: tower, along: along, across: across), size: size, shape: shape, angle: tower.angle)
		}
		var keys = [
			key("forward", "Forward", along: tip - 13, CGSize(width: 40, height: 24), .cap),
			key("left", "Left", along: tip - 48, across: -17, CGSize(width: 13, height: 28), .paddle),
			key("top", "Top", along: tip - 48, CGSize(width: 18, height: 28), .pad),
			key("right", "Right", along: tip - 48, across: 17, CGSize(width: 13, height: 28), .paddle),
			key("pull", "Pull", along: tip - 82, CGSize(width: 34, height: 16), .hook),
		]
		switch tower.finger {
		case .index:
			keys.append(key("outer", "Outer", along: tip - 82, across: -30, CGSize(width: 18, height: 26), .block))
		case .pinky:
			keys.append(key("outer", "Outer", along: tip - 82, across: 30, CGSize(width: 18, height: 26), .block))
		default:
			break
		}
		return keys
	}

	static func key(id: String) -> AzeronCyborgKey? {
		keys.first { $0.id == id }
	}

	/// Tower key slots from fingertip to palm, the rows of the Buttons tab's
	/// finger grid. Only the index and pinky towers have an outer key.
	static let towerSlots = ["forward", "left", "top", "right", "pull", "outer"]

	/// Fingers in the order the hand meets them, thumb side first. A left-hand
	/// unit is held mirrored, so its pinky is leftmost.
	static func fingerOrder(leftHanded: Bool) -> [AzeronFinger] {
		let fingers: [AzeronFinger] = [.index, .middle, .ring, .pinky]
		return leftHanded ? fingers.reversed() : fingers
	}

	/// One row per tower slot, one cell per finger, so keys at the same spot
	/// on each tower line up. Rows with no calibrated key are dropped.
	static func fingerGridRows<Value>(_ fingers: [AzeronFinger],
		value: (AzeronCyborgKey) -> Value?) -> [[Value?]] {
		towerSlots.compactMap { slot in
			let row = fingers.map { finger in key(id: "\(finger.rawValue).\(slot)").flatMap(value) }
			return row.contains { $0 != nil } ? row : nil
		}
	}

	static func keys(for finger: AzeronFinger) -> [AzeronCyborgKey] {
		keys.filter { $0.finger == finger }
	}

	/// The key's center for the hand the user holds the Cyborg with.
	static func center(of key: AzeronCyborgKey, leftHanded: Bool) -> CGPoint {
		mirrored(key.center, leftHanded: leftHanded)
	}

	static func angle(of key: AzeronCyborgKey, leftHanded: Bool) -> Double {
		leftHanded ? -key.angle : key.angle
	}

	static func mirrored(_ point: CGPoint, leftHanded: Bool) -> CGPoint {
		leftHanded ? CGPoint(x: canvasSize.width - point.x, y: point.y) : point
	}
}

/// Which numbered button each Cyborg key sends, as recorded by the user's
/// calibration. Stored per Mac rather than per profile: it describes the
/// keypad's on-device Azeron profile, which every ControllerKeys profile sees
/// the same way.
@MainActor
final class AzeronCyborgCalibration: ObservableObject {
	static let shared = AzeronCyborgCalibration()

	/// Key id → HID button number.
	@Published private(set) var assignments: [String: Int]
	@Published var isLeftHanded: Bool {
		didSet { defaults?.set(isLeftHanded, forKey: Self.leftHandedKey) }
	}

	/// Nil for a draft, which never saves.
	private let defaults: UserDefaults?
	static let assignmentsKey = "azeronCyborg.keyAssignments"
	static let leftHandedKey = "azeronCyborg.leftHanded"

	init(defaults: UserDefaults = .standard) {
		self.defaults = defaults
		assignments = (defaults.dictionary(forKey: Self.assignmentsKey) as? [String: Int]) ?? [:]
		isLeftHanded = defaults.bool(forKey: Self.leftHandedKey)
	}

	private init(draftOf source: AzeronCyborgCalibration) {
		defaults = nil
		assignments = source.assignments
		isLeftHanded = source.isLeftHanded
	}

	/// An unsaved copy for the calibration sheet to edit; `adopt(_:)` keeps it.
	func draft() -> AzeronCyborgCalibration {
		AzeronCyborgCalibration(draftOf: self)
	}

	func adopt(_ draft: AzeronCyborgCalibration) {
		save(draft.assignments)
		isLeftHanded = draft.isLeftHanded
	}

	var isCalibrated: Bool { !assignments.isEmpty }

	func button(for key: AzeronCyborgKey) -> ControllerButton? {
		assignments[key.id].flatMap(ControllerButton.hidButton(number:))
	}

	func key(for button: ControllerButton) -> AzeronCyborgKey? {
		guard let number = button.hidButtonNumber,
		      let id = assignments.first(where: { $0.value == number })?.key else { return nil }
		return AzeronCyborgLayout.key(id: id)
	}

	/// Assigns a button to a key. A button belongs to one key at a time, so
	/// any key that previously held it is cleared.
	func assign(_ button: ControllerButton, to key: AzeronCyborgKey) {
		guard let number = button.hidButtonNumber else { return }
		var updated = assignments.filter { $0.value != number }
		updated[key.id] = number
		save(updated)
	}

	func clear(_ key: AzeronCyborgKey) {
		var updated = assignments
		updated[key.id] = nil
		save(updated)
	}

	func replaceAll(with assignments: [String: Int]) {
		save(assignments)
	}

	/// Numbered buttons the device reports that no key on the drawing holds.
	func unplacedButtons(from buttons: [ControllerButton]) -> [ControllerButton] {
		let placed = Set(assignments.values)
		return buttons.filter { button in
			guard let number = button.hidButtonNumber else { return false }
			return !placed.contains(number)
		}
	}

	private func save(_ updated: [String: Int]) {
		assignments = updated
		defaults?.set(updated, forKey: Self.assignmentsKey)
	}
}
