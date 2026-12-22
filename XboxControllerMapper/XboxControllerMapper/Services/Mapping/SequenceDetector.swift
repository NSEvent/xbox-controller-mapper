import Foundation

/// Detects button sequences (e.g., A -> B -> X) with configurable per-step timeouts.
/// Extracted from MappingEngine.advanceSequenceTracking() for testability and reuse.
///
/// Thread safety: This class is NOT thread-safe. Callers must synchronize access externally
/// (e.g., via the MappingEngine's state lock).
final class SequenceDetector: GestureDetecting {
    typealias Input = ControllerButton
    typealias Result = SequenceMapping

    /// Explicit nonisolated deinit prevents Swift 6 from inferring MainActor
    /// isolation. SequenceDetector is held as a stored property of
    /// `EngineState`, which is nested inside `@MainActor MappingEngine`; the
    /// inferred isolated-deinit hop double-frees in libmalloc when the parent
    /// is torn down off the main thread (e.g., in test bodies). See
    /// `EngineState.deinit` for the parallel fix.
    nonisolated deinit { }

    /// Tracks progress through a single sequence mapping.
    struct SequenceProgress {
        let sequenceId: UUID
        let steps: [ControllerButton]
        let stepTimeout: TimeInterval
        var matchedCount: Int
        var lastStepTime: TimeInterval
    }

    /// Currently active (partially matched) sequences.
    private(set) var activeSequences: [SequenceProgress] = []

    /// The configured sequence mappings to detect.
    private var sequences: [SequenceMapping] = []
	let released = ReleasedSequenceDetector()
	private let scoped = ReleasedSequenceDetector()
	private var byLayer: [UUID: [SequenceMapping]] = [:]
	private var trackingLayerID: UUID?
	private(set) var physicalActivator: ControllerButton?
	var hasScopedSequences: Bool { !byLayer.isEmpty }
	private(set) var resetTime = CFAbsoluteTimeGetCurrent()

    /// Additional time tolerance added to each step timeout (accounts for chord detection window).
    var chordWindowTolerance: TimeInterval = 0

    /// Configure the detector with the available sequence mappings.
    func configure(sequences: [SequenceMapping]) {
		let global = sequences.filter { $0.layerID == nil }
		self.sequences = global.filter { !$0.usesReleaseSteps }
		released.configure(global)
		byLayer.removeAll()
		for sequence in sequences {
			if let id = sequence.layerID { byLayer[id, default: []].append(sequence) }
		}
		trackingLayerID = nil
		physicalActivator = nil
		scoped.configure([])
		resetTime = CFAbsoluteTimeGetCurrent()
        activeSequences.removeAll()
    }

	/// Global recognition keeps the unmodified physical timeline. A second assembler
	/// ignores the held activator and discards partial matches at layer boundaries.
	func receivePhysical(_ buttons: Set<ControllerButton>, at time: TimeInterval,
						 layerID: UUID?, heldActivator: ControllerButton?) -> [SequenceMapping] {
		let previous = released.assembler.held
		var matches = released.receive(buttons, at: time)
		guard !byLayer.isEmpty else { return matches }
		var visible = buttons
		var scope = layerID
		if let heldActivator, visible.remove(heldActivator) == nil {
			// Physical release may arrive ahead of the routed button-up callback.
			scope = nil
		}
		physicalActivator = scope == nil ? nil : heldActivator
		if scope != trackingLayerID {
			trackingLayerID = scope
			scoped.configure(scope.flatMap { byLayer[$0] } ?? [])
			scoped.reset(initiallyHeld: previous.intersection(visible))
		}
		if let scope, byLayer[scope] != nil {
			scoped.chordWindow = released.chordWindow
			matches += scoped.receive(visible, at: time)
		}
		return matches
	}

	func resetPhysical(initiallyHeld: Set<ControllerButton>) {
		released.reset(initiallyHeld: initiallyHeld)
		trackingLayerID = nil
		physicalActivator = nil
		scoped.reset(initiallyHeld: [])
	}

    /// Process a button press and check if any sequence completed.
    ///
    /// - Parameters:
    ///   - button: The button that was pressed.
    ///   - time: Current timestamp (any monotonic time source).
    /// - Returns: The completed SequenceMapping if a sequence was fully matched, nil otherwise.
    func process(_ button: ControllerButton, at time: TimeInterval) -> SequenceMapping? {
        var survivingSequences: [SequenceProgress] = []
        for var seq in activeSequences {
            let sinceLastStep = time - seq.lastStepTime
            let effectiveTimeout = seq.stepTimeout + chordWindowTolerance
            if sinceLastStep <= effectiveTimeout && seq.matchedCount < seq.steps.count
                && Self.matches(actual: button, expected: seq.steps[seq.matchedCount]) {
                seq.matchedCount += 1
                seq.lastStepTime = time
                survivingSequences.append(seq)
            }
        }

        let trackedIds = Set(survivingSequences.map { $0.sequenceId })
        for seq in sequences where seq.isValid {
            if !trackedIds.contains(seq.id) && Self.matches(actual: button, expected: seq.steps[0]) {
                survivingSequences.append(SequenceProgress(
                    sequenceId: seq.id,
                    steps: seq.steps,
                    stepTimeout: seq.stepTimeout,
                    matchedCount: 1,
                    lastStepTime: time
                ))
            }
        }

        if let completedIdx = survivingSequences.firstIndex(where: { $0.matchedCount == $0.steps.count }) {
            let completed = survivingSequences[completedIdx]
            let sequence = sequences.first { $0.id == completed.sequenceId }

            survivingSequences.remove(at: completedIdx)
            activeSequences = survivingSequences
            return sequence
        }

        activeSequences = survivingSequences
        return nil
    }

    /// Reset all tracking state.
    func reset() {
		resetPhysical(initiallyHeld: released.assembler.held)
		resetTime = CFAbsoluteTimeGetCurrent()
        activeSequences.removeAll()
    }

    /// Match check that respects `ControllerButton.chordSequenceAlias`. A
    /// sequence step authored with `.touchpadButton` matches a quadrant click
    /// event because the click button's alias is `.touchpadButton`.
    /// Symmetric: an expected step of `.touchpadRegion*Click` only matches
    /// the literal button (no implicit alias from `.touchpadButton`).
    private static func matches(actual: ControllerButton, expected: ControllerButton) -> Bool {
        if actual == expected { return true }
        if actual.chordSequenceAlias == expected { return true }
        return false
    }
}
