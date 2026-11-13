import Foundation
import IOKit.hid

/// Identity of the Logitech MX Master 3 family (MX Master 3, 3 for Mac, 3S,
/// 3S for Mac), over direct Bluetooth or a Unifying / Bolt receiver.
///
/// ControllerKeys never seizes the mouse: pointer motion stays native. It
/// talks HID++ 2.0 on the mouse's vendor collection (usage page 0xFF43 over
/// Bluetooth, 0xFF00 on a receiver) to divert its buttons and the wheels the
/// active profile maps, and to apply DPI and per-wheel scroll direction on
/// the device itself. Left/right click come from `MXMasterClickTap`.
nonisolated enum MXMasterIdentity {
	static let vendorID = 0x046D
	static let displayName = "MX Master 3"

	/// Bluetooth product IDs: MX Master 3, 3 for Mac, 3S, 3S for Mac.
	static let bluetoothProductIDs: Set<Int> = [0xB023, 0xB028, 0xB034, 0xB043]
	/// Unifying (C52B) and Bolt (C548) receivers; the paired mouse is found
	/// by asking each receiver slot for its name.
	static let receiverProductIDs: Set<Int> = [0xC52B, 0xC548]

	static let bluetoothHIDPPUsagePage = 0xFF43
	static let receiverHIDPPUsagePage = 0xFF00

	enum Connection: Equatable {
		case bluetooth
		case receiver
	}

	static func connection(vendorID: Int?, productID: Int?) -> Connection? {
		guard vendorID == Self.vendorID, let productID else { return nil }
		if bluetoothProductIDs.contains(productID) { return .bluetooth }
		if receiverProductIDs.contains(productID) { return .receiver }
		return nil
	}

	static func connection(for device: IOHIDDevice) -> Connection? {
		connection(
			vendorID: IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int,
			productID: IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int
		)
	}

	/// Receiver slots report the paired device's marketing name, e.g.
	/// "MX Master 3S" or "MX Master 3 for Mac".
	static func isMXMaster3(name: String) -> Bool {
		name.range(of: "MX Master 3", options: [.caseInsensitive]) != nil
	}

	/// Whether a HID service that sent a click is an MX Master: the mouse
	/// over Bluetooth, or a Logitech receiver (which may also carry another
	/// Logitech mouse; clicks only matter while left / right is mapped).
	static func isMXMasterService(vendorID: Int?, productID: Int?, product: String?) -> Bool {
		guard vendorID == Self.vendorID else { return false }
		if let product, isMXMaster3(name: product) { return true }
		guard let productID else { return false }
		return bluetoothProductIDs.contains(productID) || receiverProductIDs.contains(productID)
	}

	static var matchingCriteria: [[String: Int]] {
		bluetoothProductIDs.sorted().map {
			[kIOHIDVendorIDKey: vendorID, kIOHIDProductIDKey: $0, kIOHIDDeviceUsagePageKey: bluetoothHIDPPUsagePage]
		} + receiverProductIDs.sorted().map {
			[kIOHIDVendorIDKey: vendorID, kIOHIDProductIDKey: $0, kIOHIDDeviceUsagePageKey: receiverHIDPPUsagePage]
		}
	}
}
