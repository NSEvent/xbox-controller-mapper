import Foundation

extension MappingEngine.EngineState {
	/// Shared by actual layer routing and physical sequence recognition.
	/// Only the top held layer can own a press. A latched layer can override
	/// a different layer's activator with an explicit mapping.
	func canActivateManualLayer(_ id: UUID, with button: ControllerButton) -> Bool {
		if let held = activeLayerIds.last, held != id { return false }
		if let latched = latchedLayerId, latched != id,
		   layersById[latched]?.buttonMappings[button]?.hasConfiguredBehavior == true { return false }
		return true
	}

	/// Called under the engine lock. The physical timeline is earlier than
	/// chord resolution. Derive a sequence-only scope without consuming a
	/// press, changing the live layer or interfering with chord matching.
	func receiveSequenceButtons(
		_ buttons: Set<ControllerButton>, at time: TimeInterval, remoteContext: Bool
	) -> [SequenceMapping] {
		let scope = sequenceScope(buttons, remoteContext: remoteContext)
		return sequenceDetector.receivePhysical(buttons, at: time, layerID: scope.id, heldActivator: scope.source)
	}

	private func sequenceScope(
		_ buttons: Set<ControllerButton>, remoteContext: Bool
	) -> (id: UUID?, source: ControllerButton?) {
		guard sequenceDetector.hasScopedSequences, let profile = activeProfile else { return (nil, nil) }
		let effective = effectiveActiveLayerIds
		if let held = activeLayerIds.last, let logical = layersById[held]?.activatorButton {
			// A paddle or remote button may have activated a logical alias.
			// Strip its actual source, not an unrelated logical button.
			let source = buttons.first { physicalButtonResolutions[$0] == logical }
			return (effective.last, source ?? logical)
		}

		// Until a hold resolves, consider only fresh presses or the hold we
		// already observed. A button held across a reset cannot start a layer.
		let previous = sequenceDetector.released.assembler.held
		var candidates: [(source: ControllerButton, logical: ControllerButton)] = []
		for source in buttons where source == sequenceDetector.physicalActivator || !previous.contains(source) {
			guard physicalButtonResolutions[source] == nil, !cancelledPhysicalButtonReleases.contains(source) else { continue }
			let logical = ButtonMappingResolutionPolicy.resolvedButton(
				button: source, profile: profile, activeLayerIds: effective,
				layerActivatorMap: layerActivatorMap, remoteContext: remoteContext
			)
			if layerActivatorMap[logical] != nil { candidates.append((source, logical)) }
		}
		// Match handleChord's deterministic precedence. A lock or toggle owns
		// its press but must never be treated as a momentary layer.
		for (source, logical) in candidates.sorted(by: { $0.logical.rawValue < $1.logical.rawValue }) {
			guard let id = layerActivatorMap[logical], let layer = layersById[id] else { continue }
			if profile.buttonMappings[logical]?.keyCode == KeyCodeMapping.controllerLock { break }
			guard canActivateManualLayer(id, with: logical) else { continue }
			guard layer.activationStyle == .hold, !pressConsumedByAction.contains(logical) else { break }
			return (id, source)
		}
		return (effective.last, nil)
	}
}
