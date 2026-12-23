import Combine
import Foundation
import ServiceManagement

/// Backs the "Launch at Login" switch with the real macOS login item.
///
/// Up to 2.12.6 the switch only stored a preference, so nothing opened the app
/// after a restart. `applySavedPreference()` honors that stored choice once;
/// afterwards macOS is the only source of truth, so turning the item off in
/// System Settings is never undone here.
@MainActor
final class LaunchAtLogin: ObservableObject {
	struct Item {
		var status: () -> SMAppService.Status
		var register: () throws -> Void
		var unregister: () throws -> Void
		var openSystemSettings: () -> Void

		static let mainApp = Item(
			status: { SMAppService.mainApp.status },
			register: { try SMAppService.mainApp.register() },
			unregister: { try SMAppService.mainApp.unregister() },
			openSystemSettings: { SMAppService.openSystemSettingsLoginItems() }
		)
	}

	static let legacyPreferenceKey = "launchAtLogin"
	static let shared = LaunchAtLogin()

	@Published private(set) var status: SMAppService.Status
	@Published private(set) var failed = false

	private let item: Item
	private let defaults: UserDefaults

	init(item: Item? = nil, defaults: UserDefaults = .standard) {
		let item = item ?? .mainApp
		self.item = item
		self.defaults = defaults
		status = item.status()
	}

	/// On while registered, including while macOS still wants the user's approval.
	var isOn: Bool { status == .enabled || status == .requiresApproval }
	var needsApproval: Bool { status == .requiresApproval }

	func refresh() { status = item.status() }

	func set(_ on: Bool) {
		do {
			if on { try item.register() } else { try item.unregister() }
			failed = false
		} catch {
			NSLog("[LaunchAtLogin] \(on ? "register" : "unregister") failed: \(error.localizedDescription)")
		}
		refresh()
		// Registering an item the user switched off in System Settings throws, but
		// leaves it waiting for approval: that is a next step, not a failure.
		failed = isOn != on
		if on, needsApproval { item.openSystemSettings() }
	}

	func openSystemSettings() { item.openSystemSettings() }

	func applySavedPreference() {
		guard defaults.bool(forKey: Self.legacyPreferenceKey) else { return }
		if item.status() == .notRegistered || item.status() == .notFound {
			do { try item.register() } catch {
				NSLog("[LaunchAtLogin] Saved preference not applied: \(error.localizedDescription)")
				return // Keep the stored choice, so the next launch tries again.
			}
		}
		defaults.removeObject(forKey: Self.legacyPreferenceKey)
		refresh()
	}
}
