import AppKit
import Combine
import SwiftUI

/// Value snapshot from the live routing context. The editor can be displaying
/// an unrelated profile, layer or controller while mappings run in the background.
struct MappingOverlaySnapshot: Equatable {
	struct Row: Equatable {
		let button: String
		let action: String
	}

	let profileName: String
	let layerName: String
	let compact: Bool
	let position: MappingOverlayPosition
	let rows: [Row]

	init?(profile: Profile, descriptor: ControllerVisualDescriptor, layerIDs: [UUID],
		  availableActivators: [ControllerButton: UUID], connected: Bool, enabled: Bool) {
		guard connected, enabled, profile.mappingOverlayMode != .off else { return nil }
		let index = MappingProfileIndex(profile: profile)
		let layer = layerIDs.last.flatMap { index.layersById[$0] }
		position = profile.mappingOverlayPosition
		compact = profile.mappingOverlayMode == .activeLayer
		guard !compact || layer != nil else { return nil }
		profileName = profile.name
		layerName = layer?.name ?? String(localized: "Base")
		guard !compact else { rows = []; return }

		let supported = descriptor.supportedButtons
		var result: [Row] = []
		for button in ControllerButton.allCases where supported.contains(button) {
			switch profile.touchpadInputMode {
			case .wholePad:
				if button.isTouchpadQuadrant { continue }
			case .quadrants:
				if [.touchpadButton, .touchpadTap, .leftTouchpadButton, .rightTouchpadButton,
					.leftTouchpadTap, .rightTouchpadTap].contains(button) { continue }
			}
			let logical = ButtonMappingResolutionPolicy.resolvedButton(
				button: button, profile: profile, activeLayerIds: layerIDs,
				layerActivatorMap: index.layerActivatorMap, remoteContext: descriptor.isAppleTVRemote
			)
			let label = descriptor.buttonLabel(button)
			if profile.buttonMappings[logical]?.keyCode == KeyCodeMapping.controllerLock {
				result.append(Row(button: label, action: String(localized: "Controller Lock")))
				continue
			}
			if let id = availableActivators[logical], let target = index.layersById[id] {
				result.append(Row(button: label, action: "\(target.activationStyle.displayName) · \(target.name)"))
				continue
			}
			guard let action = ButtonMappingResolutionPolicy.resolve(
				button: button, profile: profile, activeLayerIds: layerIDs,
				layerActivatorMap: index.layerActivatorMap, remoteContext: descriptor.isAppleTVRemote
			) else { continue }

			func append(_ action: any ExecutableAction, _ gesture: String? = nil) {
				let key = gesture.map { "\(label) · \($0)" } ?? label
				result.append(Row(button: key, action: Self.description(action, profile: profile)))
			}
			if !action.isEmpty { append(action) }
			if let hold = action.longHoldMapping, !hold.isEmpty { append(hold, String(localized: "Hold")) }
			if let twice = action.doubleTapMapping, !twice.isEmpty { append(twice, String(localized: "Twice")) }
			if let release = action.effectiveReleaseMapping { append(release, String(localized: "Release")) }
		}
		rows = result
	}

	private static func description(_ action: any ExecutableAction, profile: Profile) -> String {
		// A persistent, screen-share-visible window must never display command
		// strings, URLs, webhook parameters or credentials by default.
		if let hint = action.hint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty { return hint }
		return action.systemCommand?.redactedFeedback ?? MappingLabelMode.actions.label(for: action, in: profile).text
	}
}

@MainActor
final class MappingOverlayManager {
	static let shared = MappingOverlayManager()
	private var subscription: AnyCancellable?
	private var panel: Panel?
	private var lastSnapshot: MappingOverlaySnapshot?
	private var lastBounds: CGRect?

	private final class Panel: NSPanel {
		override var canBecomeKey: Bool { false }
		override var canBecomeMain: Bool { false }
	}

	/// Observe just the routing boundaries, never per-frame input or polling.
	func observe(_ engine: MappingEngine) {
		let changes: [AnyPublisher<Void, Never>] = [
			engine.profileManager.$activeProfile.map { _ in () }.eraseToAnyPublisher(),
			engine.controllerService.$isConnected.map { _ in () }.eraseToAnyPublisher(),
			engine.$activeRuntimeLayerId.map { _ in () }.eraseToAnyPublisher(),
			engine.$activeManualLayerId.map { _ in () }.eraseToAnyPublisher(),
			engine.$isEnabled.map { _ in () }.eraseToAnyPublisher(),
			engine.$isLocked.map { _ in () }.eraseToAnyPublisher(),
			engine.$inputPreviewCount.map { _ in () }.eraseToAnyPublisher(),
			NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
				.map { _ in () }.eraseToAnyPublisher()
		]
		// @Published emits in willSet. Read the settled values on the next turn.
		subscription = Publishers.MergeMany(changes)
			.receive(on: DispatchQueue.main)
			.sink { [weak self, weak engine] in
				guard let self, let engine else { return }
				self.present(Self.snapshot(for: engine))
			}
	}

	static func snapshot(for engine: MappingEngine) -> MappingOverlaySnapshot? {
		guard let profile = engine.profileManager.activeProfile, profile.mappingOverlayMode != .off else { return nil }
		let state = engine.state
		let (layers, activators) = state.lock.withLock {
			let available = state.layerActivatorMap.filter { state.canActivateManualLayer($0.value, with: $0.key) }
			return (state.effectiveActiveLayerIds, available)
		}
		return MappingOverlaySnapshot(
			profile: profile, descriptor: .active(using: engine.controllerService),
			layerIDs: layers, availableActivators: activators,
			connected: engine.controllerService.isConnected,
			enabled: engine.isEnabled && !engine.isLocked && engine.inputPreviewCount == 0
		)
	}

	private func present(_ snapshot: MappingOverlaySnapshot?) {
		guard let snapshot, let screen = NSScreen.main else {
			panel?.orderOut(nil)
			panel = nil
			lastSnapshot = nil
			return
		}
		let bounds = MappingOverlayPosition.bounds(
			visible: screen.visibleFrame, screen: screen.frame, safeTop: screen.safeAreaInsets.top
		)
		if let panel, snapshot == lastSnapshot, lastBounds == bounds,
		   panel.frame == snapshot.position.frame(for: panel.frame.size, in: bounds) { return }
		lastBounds = bounds

		let view = MappingGuide(snapshot: snapshot, available: bounds.size)
		let host = NSHostingView(rootView: view)
		let size = host.fittingSize
		let frame = snapshot.position.frame(for: size, in: bounds)
		let window = panel ?? Panel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
									backing: .buffered, defer: false)
		window.isOpaque = false
		window.backgroundColor = .clear
		window.level = .floating
		window.ignoresMouseEvents = true
		window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
		window.hidesOnDeactivate = false
		window.hasShadow = false
		window.title = "ControllerKeys Mapping Guide"
		window.contentView = host
		window.setFrame(frame, display: true)
		window.orderFrontRegardless()
		panel = window
		lastSnapshot = snapshot
	}
}

private struct MappingGuide: View {
	let snapshot: MappingOverlaySnapshot
	let available: CGSize

	var body: some View {
		VStack(alignment: .leading, spacing: 9) {
			HStack(spacing: 7) {
				Image(systemName: "square.3.layers.3d")
					.foregroundStyle(Color.mint)
				Text(snapshot.layerName)
					.fontWeight(.semibold)
				if !snapshot.compact {
					Spacer(minLength: 8)
					Text(snapshot.profileName).foregroundStyle(.white.opacity(0.72))
				}
			}
			.font(.system(size: 13, design: .rounded))
			.frame(maxWidth: 296, alignment: .leading)
			.fixedSize(horizontal: snapshot.compact, vertical: true)
			if !snapshot.compact {
				if snapshot.rows.isEmpty {
					Text("No mapped buttons").foregroundStyle(.secondary)
				} else {
					mappings
				}
			}
		}
		.lineLimit(1)
		.font(.system(size: 12, weight: .medium))
		.foregroundStyle(.white)
		.padding(.horizontal, 13)
		.padding(.vertical, 10)
		.background(Color(red: 0.065, green: 0.09, blue: 0.12).opacity(0.93),
					in: RoundedRectangle(cornerRadius: 12, style: .continuous))
		.fixedSize()
		.allowsHitTesting(false)
	}

	private var mappings: some View {
		let rowLimit = max(1, min(24, Int((available.height - 76) / 22)))
		let columnLimit = max(1, min(3, Int((available.width - 8) / 314)))
		let count = min(snapshot.rows.count, rowLimit * columnLimit)
		let columns = max(1, (count + rowLimit - 1) / rowLimit)
		let height = (count + columns - 1) / columns
		return VStack(alignment: .leading, spacing: 5) {
			HStack(alignment: .top, spacing: 18) {
				ForEach(0..<columns, id: \.self) { column in
					VStack(spacing: 0) {
						ForEach(0..<height, id: \.self) { offset in
							let index = column * height + offset
							if index < count {
								row(snapshot.rows[index])
							}
						}
					}
				}
			}
			if snapshot.rows.count > count {
				Text("+\(snapshot.rows.count - count) more in Buttons")
					.foregroundStyle(.white.opacity(0.72))
			}
		}
	}

	private func row(_ item: MappingOverlaySnapshot.Row) -> some View {
		HStack(spacing: 10) {
			Text(item.button)
				.foregroundStyle(Color.mint)
				.frame(width: 110, alignment: .leading)
			Text(item.action)
				.frame(width: 176, alignment: .leading)
		}
		.frame(height: 22)
	}
}
