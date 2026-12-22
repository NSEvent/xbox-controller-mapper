import SwiftUI

struct ProfileCommandSelection: Equatable {
	enum Mode: String, CaseIterable, Identifiable {
		case specific
		case toggleLayer
		case lastUsed
		case next
		case previous

		var id: String { rawValue }

		var displayName: String {
			switch self {
			case .specific: return String(localized: "Specific Profile")
			case .toggleLayer: return String(localized: "Toggle Layer")
			case .lastUsed: return ProfileNavigationAction.lastUsed.displayName
			case .next: return ProfileNavigationAction.next.displayName
			case .previous: return ProfileNavigationAction.previous.displayName
			}
		}

		var navigationAction: ProfileNavigationAction? {
			switch self {
			case .specific, .toggleLayer: return nil
			case .lastUsed: return .lastUsed
			case .next: return .next
			case .previous: return .previous
			}
		}

		init(navigationAction: ProfileNavigationAction) {
			switch navigationAction {
			case .lastUsed: self = .lastUsed
			case .next: self = .next
			case .previous: self = .previous
			}
		}
	}

	var mode: Mode = .specific
	var profileId: UUID?
	var profileName: String?
	var layerId: UUID?
	var layerName: String?

	var systemCommand: SystemCommand? {
		if mode == .toggleLayer {
			guard let layerId else { return nil }
			return .toggleLayer(layerId: layerId, layerName: layerName)
		}
		if let navigationAction = mode.navigationAction {
			return .navigateProfile(navigationAction)
		}
		guard let profileId else { return nil }
		return .switchProfile(profileId: profileId, profileName: profileName)
	}

	mutating func load(_ command: SystemCommand) {
		switch command {
		case .toggleLayer(let id, let name):
			mode = .toggleLayer
			layerId = id
			layerName = name
			profileId = nil
			profileName = nil
		case .switchProfile(let profileId, let profileName):
			layerId = nil
			layerName = nil
			mode = .specific
			self.profileId = profileId
			self.profileName = profileName
		case .navigateProfile(let action):
			layerId = nil
			layerName = nil
			mode = Mode(navigationAction: action)
			profileId = nil
			profileName = nil
		default:
			break
		}
	}
}

struct ProfileCommandPicker: View {
	@Binding var selection: ProfileCommandSelection
	@EnvironmentObject var profileManager: ProfileManager

	var body: some View {
		VStack(alignment: .leading, spacing: 8) {
			Picker("Profile Action", selection: $selection.mode) {
				ForEach(ProfileCommandSelection.Mode.allCases) { mode in
					Text(mode.displayName).tag(mode)
				}
			}

			if selection.mode == .toggleLayer {
				let layers = profileManager.editingProfile?.layers ?? []
				Picker("Layer", selection: Binding<UUID?>(
					get: { selection.layerId },
					set: { id in
						selection.layerId = id
						selection.layerName = layers.first { $0.id == id }?.name
					}
				)) {
					Text("Select Layer…").tag(nil as UUID?)
					if let id = selection.layerId, !layers.contains(where: { $0.id == id }) {
						Text("Layer unavailable").tag(id as UUID?)
					}
					ForEach(layers) { layer in
						Text(layer.name).tag(layer.id as UUID?)
					}
				}
				.disabled(layers.isEmpty)
				if layers.isEmpty {
					Text("Create a layer in Buttons first. You can leave its activator unassigned.")
						.font(.caption)
						.foregroundStyle(.secondary)
				} else {
					Text("Trigger once to keep this layer active. Trigger again to turn it off. Held layers take priority.")
						.font(.caption)
						.foregroundStyle(.secondary)
				}
			} else if let navigationAction = selection.mode.navigationAction {
				Text(navigationAction.helpText)
					.font(.caption)
					.foregroundColor(.secondary)
			} else {
				ProfileSelectionPicker(
					selection: $selection.profileId,
					selectedName: $selection.profileName
				)
			}
		}
		.frame(maxWidth: .infinity, alignment: .leading)
	}
}

struct ProfileSelectionPicker: View {
	@EnvironmentObject var profileManager: ProfileManager
	@Binding var selection: UUID?
	let selectedName: Binding<String?>?

	init(selection: Binding<UUID?>, selectedName: Binding<String?>? = nil) {
		self._selection = selection
		self.selectedName = selectedName
	}

	var body: some View {
		Picker("Profile", selection: $selection) {
			Text("Select Profile...").tag(nil as UUID?)
			ForEach(profileManager.profiles) { profile in
				Text(profile.name).tag(profile.id as UUID?)
			}
		}
		.labelsHidden()
		.frame(maxWidth: .infinity)
		.onAppear(perform: syncSelectedName)
		.onChange(of: selection) { _, _ in syncSelectedName() }
	}

	private func syncSelectedName() {
		guard let selectedName else { return }
		guard let selection,
		      let profile = profileManager.profiles.first(where: { $0.id == selection }) else {
			selectedName.wrappedValue = nil
			return
		}
		selectedName.wrappedValue = profile.name
	}
}
