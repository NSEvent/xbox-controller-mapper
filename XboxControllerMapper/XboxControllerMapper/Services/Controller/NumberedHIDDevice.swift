import Foundation

/// A generic HID device whose buttons map as numbered buttons ("Button 1"…)
/// instead of, or in addition to, a gamepad layout. Azeron keypads always map
/// this way, since their keys emit whatever joystick button the user assigned
/// in Azeron's software; so do button boxes with no stick or hat for the
/// inferred gamepad mapping to use. Unknown gamepads keep the inferred
/// mapping and expose only the buttons it can't name as numbered extras.
struct NumberedHIDDevice: Equatable, Sendable {
	enum Kind: Equatable, Sendable {
		/// Every button numbered, on the generic joystick layout.
		case joystick
		case azeronCyborg
		/// An inferred gamepad; only `buttonNumbers` beyond its named buttons
		/// are numbered, listed under the gamepad drawing as extras.
		case gamepadExtras
	}

	let kind: Kind
	/// HID Button-page usages the device reports that fit `Button 1…32`,
	/// ascending. Usages can skip numbers, so this is not always 1…N.
	let buttonNumbers: [Int]
	/// The first two axes drive the left stick.
	var hasStick: Bool = true
	/// The hat drives the d-pad.
	var hasHat: Bool = true

	/// The numbered buttons this device can produce.
	var buttons: [ControllerButton] {
		buttonNumbers.compactMap(ControllerButton.hidButton(number:))
	}

	static func resolve(
		vendorID: Int,
		productID: Int,
		layout: HIDElementLayout?,
		hasSDLMapping: Bool
	) -> NumberedHIDDevice? {
		guard let layout else { return nil }
		let hasStick = layout.axisCount >= 2
		if AzeronCyborgIdentity.matches(vendorID: vendorID, productID: productID) {
			return NumberedHIDDevice(kind: .azeronCyborg, buttonNumbers: numbers(layout.buttonUsages),
			                         hasStick: hasStick, hasHat: layout.hasHat)
		}
		guard !hasSDLMapping else { return nil }
		if isButtonBox(layout) {
			return NumberedHIDDevice(kind: .joystick, buttonNumbers: numbers(layout.buttonUsages),
			                         hasStick: hasStick, hasHat: layout.hasHat)
		}
		// Buttons are named by index, so the ones past the named set are extras.
		let extras = numbers(Array(layout.buttonUsages.dropFirst(GenericHIDController.inferredButtonNameCount)))
		guard !extras.isEmpty else { return nil }
		return NumberedHIDDevice(kind: .gamepadExtras, buttonNumbers: extras)
	}

	/// Buttons only: no stick or hat for the inferred gamepad mapping to use.
	static func isButtonBox(_ layout: HIDElementLayout) -> Bool {
		layout.axisCount < 2 && !layout.hasHat && !numbers(layout.buttonUsages).isEmpty
	}

	private static func numbers(_ usages: [Int]) -> [Int] {
		Array(Set(usages.filter { (1...ControllerButton.maxHIDButtonNumber).contains($0) })).sorted()
	}
}

/// Azeron Cyborg and Cyborg II one-handed keypads. VID 0x16D0 is a shared
/// pid.codes block, so match exact product IDs only. Product IDs from the
/// 2026 Linux xpad patch adding Azeron devices; the Cyborg (0x113C) is
/// confirmed from a customer's Controller Support Dump.
enum AzeronCyborgIdentity {
	static let vendorID = 0x16D0
	static let cyborgProductID = 0x113C
	static let cyborgIIProductID = 0x12F7
	static let displayName = "Azeron Cyborg"

	static func matches(vendorID: Int, productID: Int) -> Bool {
		vendorID == Self.vendorID && [cyborgProductID, cyborgIIProductID].contains(productID)
	}

	static func controllerName(productID: Int) -> String {
		productID == cyborgIIProductID ? "Azeron Cyborg II" : displayName
	}
}
