import Foundation
import IOKit.hidsystem

/// Turns off the keypad's own typing while ControllerKeys maps it.
///
/// A USB keyboard can't be seized without root, so the keypad is opened
/// shared and its native output is disabled with Apple's TN2450 key-mapping
/// API instead: on the keypad's keyboard services only, every Keyboard-page
/// usage maps to Keyboard Undefined. Raw input reports still reach
/// ControllerKeys. Other keyboards and the global key map are untouched.
///
/// The same lease/journal contract as `XiaomiRemoteNativeKeyMap`: release
/// restores the service's prior map while keeping changes another remapper
/// made in the meantime, and a journal recovers after a crash.
@MainActor
final class MiniKeypadNativeKeyMap {
	typealias Map = [[String: UInt64]]
	private struct Lease {
		let service: IOHIDServiceClient
		let id: String
		let previous: Map
		let installed: Map
	}

	static let sourceKey = "HIDKeyboardModifierMappingSrc"
	static let destinationKey = "HIDKeyboardModifierMappingDst"
	static let propertyKey = "UserKeyMapping" as CFString
	/// Keyboard page usage 0 (Keyboard Undefined): produces no event.
	static let blockedDestination: UInt64 = 0x7_0000_0000
	/// Every Keyboard-page usage a key can be programmed to send.
	static let blockedSources: [UInt64] = (UInt64(0x04)...UInt64(0xE7)).map { $0 | 0x7_0000_0000 }
	private static let journalKey = "MiniKeypadNativeKeyMapLeases"

	private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
	private let defaults: UserDefaults
	private var leases: [Lease] = []

	init(defaults: UserDefaults = .standard) { self.defaults = defaults }

	var isActive: Bool { !leases.isEmpty }

	static func blockingMap(previous: Map) -> Map {
		let sources = Set(blockedSources)
		return previous.filter { !sources.contains($0[sourceKey] ?? 0) }
			+ blockedSources.map { [sourceKey: $0, destinationKey: blockedDestination] }
	}

	/// Undo only our entries; preserve another remapper's changes made meanwhile.
	static func restoredMap(previous: Map, installed: Map, current: Map) -> Map {
		if current == installed { return previous }
		let sources = Set(blockedSources)
		let owned = installed.filter { sources.contains($0[sourceKey] ?? 0) && $0[destinationKey] == blockedDestination }
		let removed = Set(owned.filter { current.contains($0) }.compactMap { $0[sourceKey] })
		let remaining = current.filter { !owned.contains($0) }
		let remainingSources = Set(remaining.compactMap { $0[sourceKey] })
		return remaining + previous.filter {
			guard let source = $0[sourceKey] else { return false }
			return removed.contains(source) && !remainingSources.contains(source)
		}
	}

	/// Blocks native output on every connected keypad keyboard service not
	/// already leased. Safe to call again after another keypad connects.
	/// Returns false if a service refused the map.
	@discardableResult
	func acquire() -> Bool {
		let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
		var journal = defaults.dictionary(forKey: Self.journalKey) ?? [:]
		var allApplied = true
		for service in services where Self.matches(service) {
			let id = String(describing: IOHIDServiceClientGetRegistryID(service))
			guard !leases.contains(where: { $0.id == id }) else { continue }
			var previous = IOHIDServiceClientCopyProperty(service, Self.propertyKey) as? Map ?? []
			// Recover our prior lease after a crash without treating the
			// blocking map as the user's original configuration.
			if let saved = journal[id] as? [String: Map],
			   let original = saved["previous"], let installed = saved["installed"] {
				previous = Self.restoredMap(previous: original, installed: installed, current: previous)
			}
			let installed = Self.blockingMap(previous: previous)
			journal[id] = ["previous": previous, "installed": installed]
			defaults.set(journal, forKey: Self.journalKey)
			guard IOHIDServiceClientSetProperty(service, Self.propertyKey, installed as CFArray),
			      (IOHIDServiceClientCopyProperty(service, Self.propertyKey) as? Map) == installed else {
				if IOHIDServiceClientSetProperty(service, Self.propertyKey, previous as CFArray) {
					journal.removeValue(forKey: id)
				}
				defaults.set(journal, forKey: Self.journalKey)
				allApplied = false
				continue
			}
			leases.append(Lease(service: service, id: id, previous: previous, installed: installed))
		}
		return allApplied
	}

	func release() {
		var journal = defaults.dictionary(forKey: Self.journalKey) ?? [:]
		for lease in leases {
			if let current = IOHIDServiceClientCopyProperty(lease.service, Self.propertyKey) as? Map {
				let restored = Self.restoredMap(previous: lease.previous, installed: lease.installed, current: current)
				if !IOHIDServiceClientSetProperty(lease.service, Self.propertyKey, restored as CFArray) {
					NSLog("[ControllerKeys] Keypad native key map restoration failed; retaining recovery journal")
					continue
				}
			}
			// A replugged keypad gets fresh services with a default map, so a
			// vanished service needs no restoration.
			journal.removeValue(forKey: lease.id)
		}
		defaults.set(journal, forKey: Self.journalKey)
		leases.removeAll()
	}

	private static func matches(_ service: IOHIDServiceClient) -> Bool {
		MiniKeypadIdentity.matches(
			vendorID: IOHIDServiceClientCopyProperty(service, "VendorID" as CFString) as? Int,
			productID: IOHIDServiceClientCopyProperty(service, "ProductID" as CFString) as? Int
		) && IOHIDServiceClientConformsTo(service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)) != 0
	}
}
