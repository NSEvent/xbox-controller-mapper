import SwiftUI

/// Toolbar displayed at the top of the main content area showing connection status,
/// mapping toggle, and settings button.
struct ContentToolbar: View {
    @EnvironmentObject var controllerService: ControllerService
	@EnvironmentObject var profileManager: ProfileManager
    @EnvironmentObject var mappingEngine: MappingEngine
    @ObservedObject private var license = LicenseManager.shared
    @Binding var showingSettingsSheet: Bool
	@Binding var profileSidebarVisible: Bool
	@Binding var showingCommandPalette: Bool
	/// Tap on the mapping toggle while the trial has expired — routes to the
	/// license sheet (buy is the primary action there), not Settings.
	var onLockedMappingTap: () -> Void

    var body: some View {
        HStack {
			ProfileToolbarMenu(profileSidebarVisible: $profileSidebarVisible)
			WorkflowSetupEntryView()

            Spacer()

			if controllerService.isConnected,
			   let mappingSource = controllerService.controllerMappingSource {
				Text(mappingSource)
					.font(.caption2)
					.foregroundColor(.secondary)
			}

			Button {
				showingCommandPalette = true
			} label: {
				HStack(spacing: 5) {
					Image(systemName: "magnifyingglass")
						.font(.system(size: 10, weight: .semibold))
					Text("⌘K")
						.font(.caption.bold())
				}
				.foregroundStyle(Color.white.opacity(0.6))
				.padding(.horizontal, 9)
				.padding(.vertical, 5)
				.background(Capsule(style: .continuous).fill(Color.white.opacity(0.08)))
				.overlay(
					Capsule(style: .continuous)
						.strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
				)
			}
			.buttonStyle(.plain)
			.help("Command Palette — jump to anything (⌘K)")
			.accessibilityLabel("Command Palette")

            // Connection status — sits on the right, just left of the toggle
            HStack(spacing: 8) {
                Circle()
                    .fill(controllerService.isConnected ? Color.green : Color.red)
                    .frame(width: 8, height: 8)
                    .shadow(color: (controllerService.isConnected ? Color.green : Color.red).opacity(0.6), radius: 4)

                Text(controllerService.isConnected ? controllerService.controllerName : "No Controller")
                    .font(.caption.bold())
                    .foregroundColor(controllerService.isConnected ? .white : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.3))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.1), lineWidth: 1)
            )
            .accessibilityElement(children: .combine)

            // Free-trial countdown pill (only while trialing)
            if case let .trial(days) = license.status {
                Button {
                    showingSettingsSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "hourglass")
                            .font(.system(size: 10, weight: .semibold))
                        Text(String(format: String(localized: "Trial · %lldd"), days))
                            .font(.caption.bold())
                    }
                    .foregroundStyle(days <= 3 ? Color.orange : Color.white.opacity(0.7))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help(String(format: String(localized: "%@ — click for license options"), trialDaysDescription(days)))
                .accessibilityLabel(trialDaysDescription(days))
            }

            // Enable/disable toggle
            MappingActiveToggle(isEnabled: $mappingEngine.isEnabled) {
                onLockedMappingTap()
            }

            Button {
                showingSettingsSheet = true
            } label: {
                Image(systemName: "gearshape")
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .hoverableIconButton()
            .help("Settings")
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // Transparent toolbar to let glass show through
    }

    /// Full-sentence singular/plural variants — .strings has no plural rules,
    /// and composing fragments breaks word order in other languages.
    private func trialDaysDescription(_ days: Int) -> String {
        days == 1
            ? String(localized: "Free trial: 1 day left")
            : String(format: String(localized: "Free trial: %lld days left"), days)
    }
}

private struct ProfileToolbarMenu: View {
	@EnvironmentObject var profileManager: ProfileManager
	@Binding var profileSidebarVisible: Bool

	var body: some View {
		Menu {
			ForEach(profileManager.profiles) { profile in
				Button {
					profileManager.setActiveProfile(profile)
				} label: {
					Label(
						profile.name,
						systemImage: profile.id == profileManager.activeProfileId ? "checkmark" : (profile.icon ?? "gamecontroller")
					)
				}
			}

			Divider()

			if profileManager.selectedEditingProfileID != nil {
				Button("Edit Active Profile", systemImage: "pencil") {
					profileManager.selectProfileForEditing(nil)
				}
			}

			Button {
				profileSidebarVisible.toggle()
			} label: {
				Label(
					profileSidebarVisible ? "Hide Profile Sidebar" : "Show Profile Sidebar",
					systemImage: "sidebar.leading"
				)
			}
			.keyboardShortcut("b", modifiers: .command)
		} label: {
			Label {
				if let active = profileManager.activeProfile {
					Text("Active: \(active.name)")
				} else {
					Text("Active Profile")
				}
			} icon: {
				Image(systemName: profileManager.activeProfile?.icon ?? "rectangle.stack")
			}
				.font(.caption.bold())
				.lineLimit(1)
				.padding(.horizontal, 12)
				.padding(.vertical, 6)
				.background(Color.black.opacity(0.3))
				.cornerRadius(12)
				.overlay(
					RoundedRectangle(cornerRadius: 12)
						.stroke(Color.white.opacity(0.1), lineWidth: 1)
				)
		}
		.menuStyle(.borderlessButton)
		.help("Profiles")
		.accessibilityLabel("Profiles")
		.fixedSize()
	}
}
