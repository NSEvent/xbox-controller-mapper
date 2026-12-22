import SwiftUI
import GameController
import UniformTypeIdentifiers

private struct ControllerCanvasContentSizePreferenceKey: PreferenceKey {
	static var defaultValue: CGSize = .zero

	static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
		let next = nextValue()
		guard next.width > 0, next.height > 0 else { return }
		value = next
	}
}

/// Sums the heights of the non-canvas sections (header block + chords/sequences)
/// so the canvas can size itself to fill the remaining viewport height. Multiple
/// measured subtrees contribute, so `reduce` adds rather than replaces.
private struct NonCanvasHeightPreferenceKey: PreferenceKey {
	static var defaultValue: CGFloat = 0

	static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
		value += nextValue()
	}
}

/// The main controller visual tab showing the button mapping diagram, layer bar,
/// and active chords/sequences.
struct ButtonMappingsTab: View {
    @EnvironmentObject var controllerService: ControllerService
    @EnvironmentObject var profileManager: ProfileManager
	@EnvironmentObject var mappingEngine: MappingEngine
    @Binding var selectedButton: ControllerButton?
    @Binding var configuringButton: ControllerButton?
    @Binding var selectedLayerId: UUID?
    @Binding var isSwapMode: Bool
    @Binding var swapFirstButton: ControllerButton?
	@Binding var controllerPreviewLayout: ControllerPreviewLayout
    @Binding var showingAddLayerSheet: Bool
    @Binding var editingLayerId: UUID?
    @Binding var editingChord: ChordMapping?
    @Binding var editingSequence: SequenceMapping?
    @Binding var isMagnifying: Bool
    var actionFeedbackEnabled: Binding<Bool>
    var streamOverlayEnabled: Binding<Bool>
	var physicalCapture: PhysicalInputCaptureSession? = nil
    @AppStorage("buttonsMappingLabelMode") private var mappingLabelMode = MappingLabelMode.hints
    @AppStorage(ButtonMappingsTabSection.hiddenDefaultsKey) private var hiddenSectionTags = ""

    // Canvas pan/zoom. The pan offset is view state (resets on relaunch);
    // the zoom factor is profileManager.uiScale (persisted in the config).
    @State private var canvasPan: CGSize = .zero
	@State private var pairingHintDismissed = false
	@State private var showingCopyMappingsSheet = false
	@State private var showingLayoutImporter = false
	@State private var layoutError: String?
	@State private var pendingLayoutDeletion: CustomControllerLayout?
	@State private var pendingLayoutReplacement: CustomControllerLayoutLibrary.Replacement?
	@State private var layoutImportProfileID: UUID?
	@State private var customLayouts: [CustomControllerLayout] = []

	private var layoutLibrary: CustomControllerLayoutLibrary {
		CustomControllerLayoutLibrary(
			directory: URL(fileURLWithPath: Config.configDirectory).appendingPathComponent("controller-layouts", isDirectory: true)
		)
	}

	private var selectedCustomLayout: CustomControllerLayout? {
		customLayouts.first { $0.id == profileManager.editingProfile?.customControllerLayoutID }
	}

	private func setCustomLayout(_ layout: CustomControllerLayout?) {
		guard var profile = profileManager.editingProfile else { return }
		guard profile.customControllerLayoutID != layout?.id else { return }
		profile.customControllerLayoutID = layout?.id
		profileManager.updateProfile(profile)
	}
    @State private var panDragBase: CGSize?
    @State private var pinchBase: (scale: CGFloat, pan: CGSize, anchor: CGPoint)?
    /// Bumped when a pinch begins, so the previous pinch's delayed
    /// `isMagnifying` reset can't end a newer pinch.
    @State private var pinchGeneration = 0
    @State private var canvasEventView: NSView?
    @State private var scrollPanMonitor: Any?
	@State private var measuredCanvasBaseSize: CGSize = .zero
	/// Combined height of the header block + chords/sequences sections, measured
	/// via `NonCanvasHeightPreferenceKey`. Drives the canvas's adaptive height.
	@State private var nonCanvasHeight: CGFloat = 0

	/// Floor for the controller canvas so it stays usable even when the
	/// surrounding sections are tall. Below this the whole tab scrolls instead
	/// of collapsing the canvas (which used to overflow the window and shove the
	/// toolbar / tab bar off the top edge when no controller was connected).
	private let minCanvasHeight: CGFloat = 240

    /// Posted by the View > Reset Zoom menu command so the pan offset
    /// clears along with the scale.
    static let resetCanvasNotification = Notification.Name("ControllerKeysResetCanvas")

    private var hiddenSections: Set<ButtonMappingsTabSection> {
        ButtonMappingsTabSection.hiddenSections(from: hiddenSectionTags)
    }

    private func isSectionVisible(_ section: ButtonMappingsTabSection) -> Bool {
        !hiddenSections.contains(section)
    }

    // MARK: - Canvas pan/zoom helpers

	private let fallbackCanvasBaseSize = CGSize(width: 980, height: 620)

	private var canvasBaseSize: CGSize {
		CanvasScrollPanPolicy.contentBaseSize(
			measuredSize: measuredCanvasBaseSize,
			fallbackSize: fallbackCanvasBaseSize
		)
	}

	private func autoScale(for viewportSize: CGSize) -> CGFloat {
		min(viewportSize.width / canvasBaseSize.width, viewportSize.height / canvasBaseSize.height)
	}

	private func finalScale(for viewportSize: CGSize) -> CGFloat {
		autoScale(for: viewportSize) * profileManager.uiScale * (AppRuntime.screenshotZoom ?? 1)
	}

	private func contentSize(for viewportSize: CGSize) -> CGSize {
		let scale = finalScale(for: viewportSize)
        return CGSize(
			width: canvasBaseSize.width * scale,
			height: canvasBaseSize.height * scale
		)
	}

	private func clampedPan(_ pan: CGSize, in viewportSize: CGSize) -> CGSize {
		CanvasScrollPanPolicy.clampedPan(
			pan,
			viewportSize: viewportSize,
			contentSize: contentSize(for: viewportSize)
        )
    }

	/// Canvas height: fill the viewport left over after the measured non-canvas
	/// sections, never below `minCanvasHeight`. When the leftover would be below
	/// the floor, the parent ScrollView scrolls instead of squeezing the canvas.
	private func canvasHeight(viewport: CGFloat) -> CGFloat {
		max(minCanvasHeight, viewport - nonCanvasHeight)
	}

	/// Transparent probe that reports its own height into
	/// `NonCanvasHeightPreferenceKey`. Placed behind the header block and the
	/// chords/sequences block so their combined height drives `canvasHeight`.
	private var nonCanvasHeightReader: some View {
		GeometryReader { proxy in
			Color.clear.preference(
				key: NonCanvasHeightPreferenceKey.self,
				value: proxy.size.height
			)
		}
	}

    /// Two-finger scroll over the canvas pans it (direct manipulation:
    /// content follows the fingers). Events outside the canvas pass through
    /// untouched so other scrollable areas keep working.
    private func installScrollPanMonitor() {
        guard scrollPanMonitor == nil else { return }
        scrollPanMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard let canvasEventView,
                  let canvasWindow = canvasEventView.window else { return event }

            let pointerInCanvas: Bool
            if event.window === canvasWindow {
                let point = canvasEventView.convert(event.locationInWindow, from: nil)
                pointerInCanvas = canvasEventView.bounds.contains(point)
            } else {
                pointerInCanvas = false
            }

            guard CanvasScrollPanPolicy.shouldHandleScroll(
                pointerInCanvas: pointerInCanvas,
                eventWindowNumber: event.window?.windowNumber,
                canvasWindowNumber: canvasWindow.windowNumber,
                eventWindowHasAttachedSheet: event.window?.attachedSheet != nil,
                eventWindowIsSheet: event.window?.sheetParent != nil
            ) else { return event }

            canvasPan = clampedPan(
                CGSize(width: canvasPan.width + event.scrollingDeltaX,
                       height: canvasPan.height + event.scrollingDeltaY),
                in: canvasEventView.bounds.size
            )
            return nil
        }
    }

    var body: some View {
        GeometryReader { outer in
            ScrollView {
                VStack(spacing: 0) {
				VStack(spacing: 6) {
					HStack(spacing: 8) {
						layoutPreviewMenu
						mappingLabelMenu

						LayerTabBar(
							selectedLayerId: $selectedLayerId,
							isSwapMode: $isSwapMode,
							swapFirstButton: $swapFirstButton,
							showingAddLayerSheet: $showingAddLayerSheet,
							editingLayerId: $editingLayerId,
							actionFeedbackEnabled: actionFeedbackEnabled,
							streamOverlayEnabled: streamOverlayEnabled
						)
					}

					if let physicalCapture { PhysicalInputCaptureBar(session: physicalCapture) }
					if let issue = controllerService.xiaomiRemoteInputIssue {
						HStack(spacing: 8) {
							Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
							Text(issue).font(.callout).fixedSize(horizontal: false, vertical: true)
						}
						.padding(.horizontal, 16).padding(.vertical, 6)
					}

					if profileManager.editingProfileID == profileManager.activeProfileId,
					   let runtimeLayerId = mappingEngine.activeRuntimeLayerId,
					   let runtimeLayer = profileManager.editingProfile?.layers.first(where: { $0.id == runtimeLayerId }) {
						Button {
							selectedLayerId = runtimeLayerId
						} label: {
							Label(
								String(format: String(localized: "Runtime: %@ · Editing: %@"), runtimeLayer.name, editingScopeName),
								systemImage: runtimeLayerId == selectedLayerId ? "checkmark.circle.fill" : "bolt.circle.fill"
							)
							.font(.caption)
						}
						.buttonStyle(.plain)
						.foregroundStyle(runtimeLayerId == selectedLayerId ? Color.secondary : Color.orange)
						.help("Edit the layer currently controlling input")
					}

				// Scope the connect/disconnect animation to just this card so it
				// doesn't also cross-fade the picker label / mismatch note / layer
				// bar, which change on the same `isConnected` flip.
				Group {
					if !controllerService.isConnected && !pairingHintDismissed && selectedCustomLayout == nil {
						ControllerPairingHintView(
							previewLayout: controllerPreviewLayout,
							onSelectLayout: { controllerPreviewLayout = $0 },
							onDismiss: { withAnimation(.easeInOut(duration: 0.25)) { pairingHintDismissed = true } }
						)
						.transition(.opacity.combined(with: .move(edge: .top)))
					}
				}
				.animation(.easeInOut(duration: 0.25), value: controllerService.isConnected)
				// Dismissal lasts until a controller connects again — the next
				// disconnect shows the card fresh.
				.onChange(of: controllerService.isConnected) { _, connected in
					if connected { pairingHintDismissed = false }
				}

                if isSectionVisible(.timeline) {
                    removableSection(.timeline) {
                        InputLogView()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 4)
            .background(nonCanvasHeightReader)

            GeometryReader { geometry in
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.13))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.07), lineWidth: 1)
                        }

						let finalScale = finalScale(for: geometry.size)

                    ControllerVisualView(
                        selectedButton: $selectedButton,
                        selectedLayerId: selectedLayerId,
                        swapFirstButton: swapFirstButton,
                        isSwapMode: isSwapMode,
						previewLayout: controllerPreviewLayout,
						customLayout: selectedCustomLayout,
                        onButtonTap: { button in
                            // Ignore taps during magnification gestures to prevent accidental triggers
                            guard !isMagnifying else { return }
							// Defer past layout without moving a tap to a new profile.
							let profileID = profileManager.editingProfileID
                            DispatchQueue.main.async {
								guard profileManager.editingProfileID == profileID else { return }
								handleButtonTap(button)
                            }
                        }
                    )
					.environment(\.mappingLabelMode, mappingLabelMode)
					.fixedSize()
					.background(
						GeometryReader { contentProxy in
							Color.clear.preference(
								key: ControllerCanvasContentSizePreferenceKey.self,
								value: contentProxy.size
							)
						}
					)
                    .scaleEffect(finalScale)
                    .offset(canvasPan)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .allowsHitTesting(!isMagnifying)
                }
                .contentShape(Rectangle())
                // Drag empty canvas (or card backgrounds) to pan. Child
                // controls' own gestures still win for taps and button drags.
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            if panDragBase == nil { panDragBase = canvasPan }
                            let base = panDragBase ?? .zero
                            canvasPan = clampedPan(
                                CGSize(width: base.width + value.translation.width,
                                       height: base.height + value.translation.height),
                                in: geometry.size
                            )
                        }
                        .onEnded { _ in panDragBase = nil }
                )
                // Pinch zooms toward the gesture location: the content point
                // under the fingers stays fixed while the scale changes.
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            isMagnifying = true
                            if pinchBase == nil {
                                pinchGeneration &+= 1
                                pinchBase = (profileManager.uiScale, canvasPan, value.startLocation)
                            }
                            guard let base = pinchBase else { return }
                            let newScale = min(max(base.scale * value.magnification, 0.5), 2.0)
                            let k = newScale / base.scale
                            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                            let anchor = CGPoint(x: base.anchor.x - center.x, y: base.anchor.y - center.y)
                            canvasPan = clampedPan(
                                CGSize(width: anchor.x * (1 - k) + base.pan.width * k,
                                       height: anchor.y * (1 - k) + base.pan.height * k),
                                in: geometry.size
                            )
								profileManager.uiScale = newScale
								canvasPan = clampedPan(canvasPan, in: geometry.size)
							}
                        .onEnded { _ in
                            pinchBase = nil
                            profileManager.setUiScale(profileManager.uiScale)
                            // Delay resetting isMagnifying to prevent tap events that fire at gesture end
                            let generation = pinchGeneration
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(100))
                                guard pinchGeneration == generation, pinchBase == nil else { return }
                                isMagnifying = false
                            }
                        }
                )
                // Double-click empty canvas to re-center and reset zoom
                .onTapGesture(count: 2) {
                    withAnimation(.easeOut(duration: 0.2)) {
                        canvasPan = .zero
                    }
                    profileManager.setUiScale(1.0)
                }
                .background(
                    CanvasScrollEventViewReader(view: $canvasEventView)
                )
            }
				.padding(.horizontal, 16)
				.padding(.top, 2)
				.frame(height: canvasHeight(viewport: outer.size.height))
				.clipped()

            // Mapped Chords + Sequences. Measured (like the header) so the canvas
            // can size to whatever viewport height is left over.
            VStack(spacing: 0) {
                // Mapped Chords Display
                if isSectionVisible(.activeChords) {
                    removableSection(.activeChords) {
                        ActiveChordsView(editingChord: $editingChord)
                    }
                }

                // Mapped Sequences Display
                if isSectionVisible(.activeSequences) {
                    removableSection(.activeSequences) {
                        ActiveSequencesView(editingSequence: $editingSequence)
                    }
                }
            }
            .background(nonCanvasHeightReader)
                }
                // Fill the viewport so content top-aligns; when the canvas hits its
                // floor and total content exceeds the viewport, the ScrollView scrolls.
                .frame(minHeight: outer.size.height)
            }
            .onAppear { installScrollPanMonitor() }
        .onDisappear {
            if let monitor = scrollPanMonitor {
                NSEvent.removeMonitor(monitor)
                scrollPanMonitor = nil
            }
            canvasEventView = nil
        }
			.onReceive(NotificationCenter.default.publisher(for: Self.resetCanvasNotification)) { _ in
				withAnimation(.easeOut(duration: 0.2)) {
					canvasPan = .zero
				}
			}
			.onChange(of: profileManager.uiScale) { _, _ in
				if let size = canvasEventView?.bounds.size {
					canvasPan = clampedPan(canvasPan, in: size)
				}
			}
			.onPreferenceChange(ControllerCanvasContentSizePreferenceKey.self) { newSize in
				scheduleCanvasBaseSizeUpdate(newSize)
			}
			.onPreferenceChange(NonCanvasHeightPreferenceKey.self) { newValue in
				scheduleNonCanvasHeightUpdate(newValue)
			}
        .sheet(isPresented: $showingAddLayerSheet) {
            AddLayerSheet()
        }
		.sheet(isPresented: $showingCopyMappingsSheet) {
			if let profileId = profileManager.editingProfileID {
				CopyControllerMappingsSheet(sourceProfileId: profileId, layout: controllerPreviewLayout)
			}
		}
        .sheet(item: $editingLayerId) { layerId in
			if let profile = profileManager.editingProfile,
               let layer = profile.layers.first(where: { $0.id == layerId }) {
                EditLayerSheet(layer: layer)
            }
        }
        }
    }

	private func scheduleCanvasBaseSizeUpdate(_ newSize: CGSize) {
		let normalized = LayoutMeasurementPolicy.normalizedSize(newSize)
		guard normalized.width > 0, normalized.height > 0 else { return }
		guard LayoutMeasurementPolicy.shouldUpdate(current: measuredCanvasBaseSize, proposed: normalized) else { return }

		DispatchQueue.main.async {
			guard LayoutMeasurementPolicy.shouldUpdate(current: measuredCanvasBaseSize, proposed: normalized) else { return }
			measuredCanvasBaseSize = normalized
			if let size = canvasEventView?.bounds.size {
				canvasPan = clampedPan(canvasPan, in: size)
			}
		}
	}

	private func scheduleNonCanvasHeightUpdate(_ newValue: CGFloat) {
		let normalized = LayoutMeasurementPolicy.normalizedDimension(newValue)
		guard LayoutMeasurementPolicy.shouldUpdate(current: nonCanvasHeight, proposed: normalized) else { return }

		DispatchQueue.main.async {
			guard LayoutMeasurementPolicy.shouldUpdate(current: nonCanvasHeight, proposed: normalized) else { return }
			nonCanvasHeight = normalized
		}
	}

	private func importLayout(_ result: Result<URL, Error>) {
		do {
			let layout = try layoutLibrary.importLayout(from: result.get())
			finishImport(layout)
		} catch let replacement as CustomControllerLayoutLibrary.Replacement {
			pendingLayoutReplacement = replacement
		} catch {
			layoutError = error.localizedDescription
		}
	}

	private func finishImport(_ layout: CustomControllerLayout) {
		customLayouts = layoutLibrary.installedLayouts()
		if profileManager.editingProfileID == layoutImportProfileID { setCustomLayout(layout) }
		layoutImportProfileID = nil
	}

	private func replaceLayout(_ replacement: CustomControllerLayoutLibrary.Replacement) {
		do {
			try layoutLibrary.replace(replacement)
			finishImport(replacement.incoming)
		} catch {
			customLayouts = layoutLibrary.installedLayouts()
			layoutError = error.localizedDescription
		}
	}

	private func deleteLayout(_ layout: CustomControllerLayout) {
		do {
			try layoutLibrary.delete(layout)
			profileManager.clearCustomControllerLayout(layout.id)
		} catch {
			layoutError = error.localizedDescription
		}
		customLayouts = layoutLibrary.installedLayouts()
	}

	private func layoutUsage(_ layout: CustomControllerLayout) -> String {
		let names = profileManager.profiles.filter { $0.customControllerLayoutID == layout.id }.map(\.name)
		guard !names.isEmpty else { return String(localized: "No profiles use this layout.") }
		let list = names.prefix(4).joined(separator: ", ")
		if names.count > 4 {
			return String(localized: "Used by \(list) and \(names.count - 4) more.")
		}
		return String(localized: "Used by \(list).")
	}

	private var mappingLabelMenu: some View {
		Menu {
			Picker("Mapping Labels", selection: $mappingLabelMode) {
				ForEach(MappingLabelMode.allCases) { mode in
					Text(mode.title).tag(mode)
				}
			}
		} label: {
			Image(systemName: "text.bubble")
		}
		.menuStyle(.borderlessButton)
		.fixedSize()
		.help("Mapping Labels")
		.accessibilityLabel("Mapping Labels")
	}

	private var layoutPreviewMenu: some View {
		HStack {
			Menu {
				ForEach(ControllerPreviewLayout.allCases) { layout in
					Button {
						setCustomLayout(nil)
						controllerPreviewLayout = layout
					} label: {
						if controllerPreviewLayout == layout {
							Label(layoutMenuTitle(for: layout), systemImage: "checkmark")
						} else {
							Label(layoutMenuTitle(for: layout), systemImage: layout.systemImage)
						}
					}
				}

				Divider()
				ForEach(customLayouts) { layout in
					Button {
						setCustomLayout(layout)
					} label: {
						Label(layout.name, systemImage: selectedCustomLayout?.id == layout.id ? "checkmark" : "photo")
					}
				}
				Button("Import Controller Layout…", systemImage: "square.and.arrow.down") {
					layoutImportProfileID = profileManager.editingProfileID
					showingLayoutImporter = true
				}

				if !customLayouts.isEmpty {
					Menu {
						ForEach(customLayouts) { layout in
							Button(layout.name) { pendingLayoutDeletion = layout }
						}
					} label: {
						Label("Delete Layout…", systemImage: "trash")
					}
				}

				Divider()
				if selectedCustomLayout != nil {
					Button("Show Built-in Layout", systemImage: "gamecontroller") { setCustomLayout(nil) }
				} else if profileManager.editingProfile?.pinnedControllerPreviewLayout != nil {
					Button("Follow Controller", systemImage: "pin.slash") {
						profileManager.setControllerPreviewPin(nil, in: profileManager.editingProfile)
					}
				} else {
					Button("Pin This Layout to Profile", systemImage: "pin") {
						profileManager.setControllerPreviewPin(controllerPreviewLayout, in: profileManager.editingProfile)
					}
					.disabled(controllerPreviewLayout == .active)
				}
			} label: {
				Label(
					selectedCustomLayout?.name ?? controllerPreviewLayout.displayName,
					systemImage: selectedCustomLayout != nil ? "photo" : profileManager.editingProfile?.pinnedControllerPreviewLayout == nil
						? controllerPreviewLayout.systemImage : "pin.fill"
				)
					.font(.system(size: 11, weight: .semibold))
					.padding(.horizontal, 10)
					.frame(height: 26)
					.background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
					.overlay(
						RoundedRectangle(cornerRadius: 7, style: .continuous)
							.stroke(Color.white.opacity(0.08), lineWidth: 1)
					)
			}
			.menuStyle(.borderlessButton)
			// Without fixedSize a borderlessButton menu expands to fill the row,
			// starving the LayerTabBar beside it of width (and forcing it compact
			// even on a wide window). Pin it to its label width instead.
			.fixedSize()
			.help("Preview controller layout")
			.onAppear { customLayouts = layoutLibrary.installedLayouts() }
			.fileImporter(isPresented: $showingLayoutImporter, allowedContentTypes: [.json], onCompletion: importLayout)
			.alert("Delete Layout?", isPresented: Binding(
				get: { pendingLayoutDeletion != nil },
				set: { if !$0 { pendingLayoutDeletion = nil } }
			), presenting: pendingLayoutDeletion) { layout in
				Button("Delete", role: .destructive) { deleteLayout(layout) }
				Button("Cancel", role: .cancel) {}
			} message: { layout in
				Text("Delete “\(layout.name)” from this Mac? \(layoutUsage(layout)) Profiles will return to their built-in previews. Button mappings will stay the same.")
			}
			.alert("Replace Layout?", isPresented: Binding(
				get: { pendingLayoutReplacement != nil },
				set: { if !$0 { pendingLayoutReplacement = nil } }
			), presenting: pendingLayoutReplacement) { replacement in
				Button("Replace", role: .destructive) { replaceLayout(replacement) }
				Button("Cancel", role: .cancel) {}
			} message: { replacement in
				Text("Replace “\(replacement.installed.name)” with “\(replacement.incoming.name)”? \(layoutUsage(replacement.installed)) All profiles using it will show the new layout. Button mappings will stay the same.")
			}
			.alert("Couldn’t Update Controller Layouts", isPresented: Binding(
				get: { layoutError != nil },
				set: { if !$0 { layoutError = nil } }
			)) {
				Button("OK") { layoutError = nil }
			} message: {
				Text(layoutError ?? "")
			}


			Button {
				showingCopyMappingsSheet = true
			} label: {
				Image(systemName: "square.on.square")
					.font(.system(size: 11, weight: .semibold))
					.frame(width: 26, height: 26)
					.background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
					.overlay(
						RoundedRectangle(cornerRadius: 7, style: .continuous)
							.stroke(Color.white.opacity(0.08), lineWidth: 1)
					)
					.contentShape(Rectangle())
			}
			.buttonStyle(.plain)
			.help("Copy these controller mappings to another profile")
			.accessibilityLabel("Copy controller mappings to another profile")
			.disabled(profileManager.profiles.count < 2 || selectedCustomLayout != nil)

			if let note = layoutPreviewMismatchNote {
				Label(note, systemImage: "exclamationmark.triangle.fill")
					.font(.system(size: 11, weight: .medium))
					.foregroundStyle(Color.yellow.opacity(0.9))
					.lineLimit(1)
					.truncationMode(.tail)
					.help(note)
			}
		}
	}

	private var layoutPreviewMismatchNote: String? {
		guard selectedCustomLayout == nil, controllerPreviewLayout != .active else { return nil }

		// When no controller is connected, the pairing-hint card owns the
		// messaging — suppress every mismatch warning so the two can't
		// contradict each other (the card says "No controller connected" while
		// this would say "Connected: …"). `connectedControllerPreviewLayouts` is
		// built from GCController / HID snapshots that aren't gated by
		// `isConnected`, so without this guard the non-empty branch below could
		// still fire mid-(dis)connect.
		guard controllerService.isConnected else { return nil }

		let connectedLayouts = connectedControllerPreviewLayouts
		guard !connectedLayouts.contains(controllerPreviewLayout) else { return nil }

		if connectedLayouts.isEmpty {
			return "No connected controller matches \(controllerPreviewLayout.displayName)"
		}

		let connectedNames = connectedLayouts
			.map(\.displayName)
			.sorted()
			.joined(separator: ", ")
		return "Connected: \(connectedNames); previewing \(controllerPreviewLayout.displayName)"
	}

	private func layoutMenuTitle(for layout: ControllerPreviewLayout) -> String {
		guard isLayoutCurrentlyConnected(layout) else { return layout.displayName }
		return "\(layout.displayName) 🟢"
	}

	private func isLayoutCurrentlyConnected(_ layout: ControllerPreviewLayout) -> Bool {
		guard layout != .active else { return false }
		return connectedControllerPreviewLayouts.contains(layout)
	}

	private var connectedControllerPreviewLayouts: Set<ControllerPreviewLayout> {
		var layouts = Set<ControllerPreviewLayout>()

		for controller in GCController.controllers() {
			layouts.formUnion(previewLayouts(for: controller))
		}

		if controllerService.isConnected {
			let presentationState = controllerService.threadSafeControllerPresentationState
			if presentationState.isAppleTVRemote {
				layouts.insert(.appleTVRemote)
			}
			if presentationState.isSteamController {
				layouts.insert(.steam)
			}
			if presentationState.isNintendo {
				layouts.insert(.nintendo)
			}
			if presentationState.isWiimote {
				layouts.insert(.wiimote)
			}
			if presentationState.isEightBitDoUltimate2 {
				layouts.insert(.eightBitDoUltimate2)
			} else if presentationState.isXboxElite {
				layouts.insert(.xboxElite)
			} else if controllerService.connectedController?.extendedGamepad is GCXboxGamepad {
				layouts.insert(.xbox)
			}
			if presentationState.isDualSenseEdge {
				layouts.insert(.dualSenseEdge)
			} else if presentationState.isDualSense {
				layouts.insert(.dualSense)
			}
			if presentationState.isDualShock {
				layouts.insert(.dualShock)
			}
			switch presentationState.numberedHIDDevice?.kind {
			case .azeronCyborg: layouts.insert(.azeronCyborg)
			case .joystick: layouts.insert(.hidJoystick)
			case .gamepadExtras, nil: break
			}
			// Small 8BitDo pads connected in D-input mode (the generic HID
			// path identifies them by SDL product name). In Switch mode they
			// are byte-perfect Pro Controller clones and land on .nintendo.
			switch presentationState.eightBitDoModel {
			case .zero2: layouts.insert(.eightBitDoZero2)
			case .micro: layouts.insert(.eightBitDoMicro)
			case .lite2: layouts.insert(.eightBitDoLite2)
			case .liteSE: layouts.insert(.eightBitDoLiteSE)
			case nil: break
			}
		}

		if controllerService.appleTVRemoteHIDDevice != nil || controllerService.appleTVRemoteHIDTouchDevice != nil {
			layouts.insert(.appleTVRemote)
		}
		// A Wiimote counts as connected whenever its raw HID interface is
		// registered — including when it joined as an auxiliary input while
		// another controller held the active slot.
		if !controllerService.wiimoteHIDRegistrations.isEmpty {
			layouts.insert(.wiimote)
		}
		if controllerService.isOuraRingConnected {
			layouts.insert(.ouraRing)
		}
		if controllerService.isS29RingConnected {
			layouts.insert(.s29Ring)
		}
		if controllerService.isFootPedalConnected {
			layouts.insert(.footPedal)
		}
		if controllerService.isMiniKeypadConnected {
			layouts.insert(.miniKeypad)
		}
		if controllerService.isMXMasterConnected {
			layouts.insert(.mxMaster)
		}
		if controllerService.isSurfaceDialConnected {
			layouts.insert(.surfaceDial)
		}
		if controllerService.isXiaomiRemoteConnected { layouts.insert(.xiaomiRemote) }

		return layouts
	}

	private func previewLayouts(for controller: GCController) -> Set<ControllerPreviewLayout> {
		if ControllerService.isAppleTVRemoteMetadata(
			vendorName: controller.vendorName,
			productCategory: controller.productCategory
		) {
			return [.appleTVRemote]
		}
		if ControllerService.isSteamControllerMetadata(
			vendorName: controller.vendorName,
			productCategory: controller.productCategory
		) {
			return [.steam]
		}
		if isNintendoMetadata(controller) {
			return [.nintendo]
		}
		if ControllerService.isEightBitDoUltimate2(
			vendorName: controller.vendorName,
			productCategory: controller.productCategory
		) {
			return [.eightBitDoUltimate2]
		}
		if controller.extendedGamepad is GCXboxGamepad {
			if ControllerService.isEliteControllerMetadata(
				vendorName: controller.vendorName,
				productCategory: controller.productCategory
			) {
				return [.xboxElite]
			}
			return [.xbox]
		}
		if controller.extendedGamepad is GCDualSenseGamepad {
			if isDualSenseEdgeMetadata(controller) {
				return [.dualSenseEdge]
			}
			return [.dualSense]
		}
		if controller.extendedGamepad is GCDualShockGamepad {
			return [.dualShock]
		}
		return []
	}

	private func isDualSenseEdgeMetadata(_ controller: GCController) -> Bool {
		let combined = metadataString(for: controller)
		return combined.contains("dualsense edge") || combined.contains("edge")
	}

	private func isNintendoMetadata(_ controller: GCController) -> Bool {
		let combined = metadataString(for: controller)
		return combined.contains("joy-con")
			|| combined.contains("joycon")
			|| combined.contains("pro controller")
			|| combined.contains("nintendo")
	}

	private func metadataString(for controller: GCController) -> String {
		"\(controller.vendorName ?? "") \(controller.productCategory)".lowercased()
	}

    // MARK: - Swap Mode

	private func handleButtonTap(_ button: ControllerButton) {
		let physicalButton = button
		let button = remoteBindingButton(for: button)
		if isSwapMode {
			handleSwapButtonTap(button)
			return
		}

		if let layer = layerToOpen(for: button) {
			selectedLayerId = layer.id
			selectedButton = nil
			configuringButton = nil
			return
		}

		selectedButton = physicalButton
		configuringButton = physicalButton
	}

	private func remoteBindingButton(for button: ControllerButton) -> ControllerButton {
		ButtonSwapSelection.bindingButton(
			for: button,
			descriptor: ControllerVisualDescriptor.resolved(previewLayout: controllerPreviewLayout, using: controllerService),
			profile: profileManager.editingProfile,
			layerId: selectedLayerId
		)
	}

	private func layerToOpen(for button: ControllerButton) -> Layer? {
		guard let profile = profileManager.editingProfile,
			  let layer = profile.layers.first(where: { $0.activatorButton == button }),
			  selectedLayerId == nil || selectedLayerId == layer.id else {
			return nil
		}
		return layer
	}

	private func activeButtonsContain(
		_ button: ControllerButton,
		in activeButtons: Set<ControllerButton>
	) -> Bool {
		activeButtons.contains(button) ||
			button.physicalEquivalentButtons.contains { activeButtons.contains($0) }
	}

    private func handleSwapButtonTap(_ button: ControllerButton) {
        if let pair = ButtonSwapSelection.pick(button, first: &swapFirstButton, isSwapMode: &isSwapMode) {
            ButtonSwapSelection.apply(pair, layerId: selectedLayerId, profileManager: profileManager)
        }
    }

	private var editingScopeName: String {
		guard let selectedLayerId else { return String(localized: "Base") }
		return profileManager.editingProfile?.layers.first(where: { $0.id == selectedLayerId })?.name
			?? String(localized: "Base")
	}

    @ViewBuilder
    private func removableSection<Content: View>(
        _ section: ButtonMappingsTabSection,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .overlay(alignment: .topTrailing) {
                Button {
                    hideSection(section)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 18, height: 18)
                        .foregroundStyle(.secondary)
                        .background(.regularMaterial, in: Circle())
                        .overlay {
                            Circle()
                                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .help("Hide \(section.label)")
                .accessibilityLabel("Hide \(section.label)")
                .padding(.top, 6)
                .padding(.trailing, 8)
            }
    }

    private func hideSection(_ section: ButtonMappingsTabSection) {
        var currentHiddenSections = hiddenSections
        currentHiddenSections.insert(section)
        hiddenSectionTags = ButtonMappingsTabSection.encodedHiddenSections(currentHiddenSections)
    }
}

enum ButtonMappingsTabSection: Int, CaseIterable, Identifiable {
    case timeline = 2
    case activeChords = 3
    case activeSequences = 4

    static let hiddenDefaultsKey = "hiddenButtonMappingsTabSectionTags"

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .timeline: return "Timeline"
        case .activeChords: return "Active Chords"
        case .activeSequences: return "Active Sequences"
        }
    }

    static func hiddenSections(from rawValue: String) -> Set<ButtonMappingsTabSection> {
        Set(rawValue
            .split(separator: ",")
            .compactMap { Int(String($0).trimmingCharacters(in: .whitespacesAndNewlines)) }
            .compactMap(ButtonMappingsTabSection.init(rawValue:))
        )
    }

    static func encodedHiddenSections(_ sections: Set<ButtonMappingsTabSection>) -> String {
        sections
            .map(\.rawValue)
            .sorted()
            .map { String($0) }
            .joined(separator: ",")
    }
}
