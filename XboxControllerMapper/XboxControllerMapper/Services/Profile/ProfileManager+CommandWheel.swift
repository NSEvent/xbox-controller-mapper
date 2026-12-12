import Foundation
import SwiftUI

@MainActor
extension ProfileManager {
    @discardableResult
    private func mutateCommandWheelActions(
		layerId: UUID?,
		profileId: UUID? = nil,
		in target: Profile? = nil,
        _ mutate: (inout [CommandWheelAction]) -> Bool
    ) -> Bool {
		guard var profile = target ?? activeProfile else { return false }
		// An editor opened on one profile must not write into another one
		// that became active (e.g. by app auto-switch) while it was open.
		if let profileId, profile.id != profileId { return false }

		let didChange: Bool
		if let layerId {
			guard let layerIndex = profile.layers.firstIndex(where: { $0.id == layerId }) else {
				return false
			}
			var actions = profile.layers[layerIndex].commandWheelActions ?? profile.commandWheelActions
			didChange = mutate(&actions)
			if didChange {
				profile.layers[layerIndex].commandWheelActions = actions
			}
		} else {
			didChange = mutate(&profile.commandWheelActions)
		}

        if didChange {
            updateProfile(profile)
        }
        return didChange
    }

    // MARK: - Command Wheel Actions

    func commandWheelActions(layerId: UUID?, in target: Profile? = nil) -> [CommandWheelAction] {
		guard let profile = target ?? activeProfile else { return [] }
		guard let layerId,
			  let layer = profile.layers.first(where: { $0.id == layerId }) else {
			return profile.commandWheelActions
		}
		return layer.commandWheelActions ?? profile.commandWheelActions
    }

    func layerCommandWheelInheritsBase(layerId: UUID, in profile: Profile? = nil) -> Bool {
		(profile ?? activeProfile)?.layers.first(where: { $0.id == layerId })?.commandWheelActions == nil
    }

    func setLayerCommandWheelInheritsBase(_ inheritsBase: Bool, layerId: UUID, in target: Profile? = nil) {
		guard var profile = target ?? activeProfile,
			  let layerIndex = profile.layers.firstIndex(where: { $0.id == layerId }) else {
			return
		}

		if inheritsBase {
			profile.layers[layerIndex].commandWheelActions = nil
		} else if profile.layers[layerIndex].commandWheelActions == nil {
			profile.layers[layerIndex].commandWheelActions = profile.commandWheelActions
		} else {
			return
		}
		updateProfile(profile)
    }

    /// Pass `profileId` from an editor so the add is dropped if a different
    /// profile became active while it was open.
    func addCommandWheelAction(_ action: CommandWheelAction, layerId: UUID? = nil, profileId: UUID? = nil, in profile: Profile? = nil) {
		mutateCommandWheelActions(layerId: layerId, profileId: profileId, in: profile) { actions in
            actions.append(action)
            return true
        }
    }

    func removeCommandWheelAction(_ action: CommandWheelAction, layerId: UUID? = nil, in profile: Profile? = nil) {
		mutateCommandWheelActions(layerId: layerId, in: profile) { actions in
            actions.removeAll { $0.id == action.id }
            return true
        }
    }

    func updateCommandWheelAction(_ action: CommandWheelAction, layerId: UUID? = nil, profileId: UUID? = nil, in profile: Profile? = nil) {
		mutateCommandWheelActions(layerId: layerId, profileId: profileId, in: profile) { actions in
            guard let index = actions.firstIndex(where: { $0.id == action.id }) else {
                return false
            }
            actions[index] = action
            return true
        }
    }

    func moveCommandWheelActions(from source: IndexSet, to destination: Int, layerId: UUID? = nil, in profile: Profile? = nil) {
		mutateCommandWheelActions(layerId: layerId, in: profile) { actions in
            actions.move(fromOffsets: source, toOffset: destination)
            return true
        }
    }
}
