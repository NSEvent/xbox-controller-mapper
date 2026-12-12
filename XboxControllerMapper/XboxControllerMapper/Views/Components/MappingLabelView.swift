import SwiftUI
import AppKit

/// Tooltip position relative to the hover target
enum TooltipPosition {
    case right      // Vertically centered, to the right
    case topRight   // Above and to the right
}

/// Custom NSView that shows a tooltip window on hover
class TooltipNSView: NSView {
    var tooltipText: String = ""
    var position: TooltipPosition = .right
    private var tooltipWindow: NSWindow?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        showTooltip()
    }

    override func mouseExited(with event: NSEvent) {
        hideTooltip()
    }

    override func removeFromSuperview() {
        hideTooltip()
        super.removeFromSuperview()
    }

    private func showTooltip() {
        guard !tooltipText.isEmpty, tooltipWindow == nil else { return }

        let label = NSTextField(labelWithString: tooltipText)
        label.font = NSFont.systemFont(ofSize: 11)
        label.textColor = .labelColor
        label.backgroundColor = .clear
        label.sizeToFit()

        let padding: CGFloat = 6
        let windowSize = NSSize(
            width: label.frame.width + padding * 2,
            height: label.frame.height + padding * 2
        )

        let window = NSPanel(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.hasShadow = true
        window.ignoresMouseEvents = true

        let container = NSView(frame: NSRect(origin: .zero, size: windowSize))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        container.layer?.cornerRadius = 4
        container.layer?.borderWidth = 0.5
        container.layer?.borderColor = NSColor.separatorColor.cgColor

        label.frame.origin = NSPoint(x: padding, y: padding)
        container.addSubview(label)
        window.contentView = container

        // Position relative to the hover target
        if let screenFrame = self.window?.convertToScreen(self.convert(self.bounds, to: nil)) {
            let x = screenFrame.maxX + 4
            let y: CGFloat
            switch position {
            case .topRight:
                y = screenFrame.maxY + 2
            case .right:
                y = screenFrame.midY - windowSize.height / 2
            }
            window.setFrameOrigin(NSPoint(x: x, y: y))
        }

        window.orderFrontRegardless()
        tooltipWindow = window
    }

    private func hideTooltip() {
        tooltipWindow?.orderOut(nil)
        tooltipWindow = nil
    }
}

/// SwiftUI wrapper for the custom tooltip view
struct TooltipView: NSViewRepresentable {
    let tooltip: String
    var position: TooltipPosition = .right

    func makeNSView(context: Context) -> TooltipNSView {
        let view = TooltipNSView()
        view.tooltipText = tooltip
        view.position = position
        return view
    }

    func updateNSView(_ nsView: TooltipNSView, context: Context) {
        nsView.tooltipText = tooltip
        nsView.position = position
    }
}

extension View {
    @ViewBuilder
    func tooltipIfPresent(_ text: String?, position: TooltipPosition = .right) -> some View {
        if let text = text, !text.isEmpty {
            self.overlay(TooltipView(tooltip: text, position: position))
        } else {
            self
        }
    }
}

enum MappingLabelMode: String, CaseIterable, Identifiable {
    case hints, actions, both

    var id: Self { self }

    var title: LocalizedStringKey {
		switch self {
		case .hints: "Hints"
		case .actions: "Actions"
		case .both: "Both"
		}
    }

    func label(for action: any ExecutableAction, in profile: Profile?) -> (text: String, tooltip: String?) {
		let actionName: String
		if let command = action.systemCommand {
			actionName = command.displayName
		} else if let id = action.macroId {
			actionName = profile?.macroDisplayName(for: id) ?? action.displayString
		} else if let id = action.scriptId {
			actionName = profile?.scripts.first(where: { $0.id == id })?.name ?? action.displayString
		} else {
			actionName = action.displayString
		}

		guard let hint = action.hint?.trimmingCharacters(in: .whitespacesAndNewlines),
			  !hint.isEmpty, hint != actionName else { return (actionName, nil) }
		switch self {
		case .hints: return (hint, actionName)
		case .actions: return (actionName, hint)
		case .both: return ("\(hint) · \(actionName)", nil)
		}
    }
}

private struct MappingLabelModeKey: EnvironmentKey {
    static let defaultValue = MappingLabelMode.hints
}

extension EnvironmentValues {
    var mappingLabelMode: MappingLabelMode {
		get { self[MappingLabelModeKey.self] }
		set { self[MappingLabelModeKey.self] = newValue }
    }
}

/// A view that displays a key mapping with colored icons for long hold and double tap
struct MappingLabelView: View {
    let mapping: KeyMapping
	var profile: Profile? = nil
    var horizontal: Bool = false
    var font: Font = .system(size: 16, weight: .bold, design: .rounded)
    var foregroundColor: Color = .primary
    
    @Environment(\.mappingLabelMode) private var mode

    var body: some View {
        if horizontal {
            HStack(spacing: 16) {
                content
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                content
            }
        }
    }

    @ViewBuilder
    private var content: some View {
		if mapping.systemCommand != nil {
			actionRow(mapping, icon: "SYS", color: .green)
		} else if mapping.macroId != nil {
			actionRow(mapping, icon: "▶", color: .purple)
        } else if !mapping.isEmpty {
			actionRow(mapping, icon: mapping.isHoldModifier ? "▼" : nil, color: .purple)
        } else if (mapping.longHoldMapping?.isEmpty ?? true) && (mapping.doubleTapMapping?.isEmpty ?? true)
                    && (mapping.releaseMapping?.isEmpty ?? true) {
            Text("Unmapped")
                .font(font)
                .foregroundColor(.secondary)
                .italic()
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
        }

        if let longHold = mapping.longHoldMapping, !longHold.isEmpty {
			actionRow(longHold, icon: "⏱", color: .orange)
        }
        if let doubleTap = mapping.doubleTapMapping, !doubleTap.isEmpty {
			actionRow(doubleTap, icon: "2×", color: .cyan)
        }
        if let release = mapping.effectiveReleaseMapping {
			actionRow(release, icon: "↑", color: .indigo)
        }
    }

    private func actionRow(_ action: any ExecutableAction, icon: String?, color: Color) -> some View {
		let label = mode.label(for: action, in: profile)
		return labelRow(text: label.text, icon: icon, color: color, tooltip: label.tooltip)
    }

    @ViewBuilder
    private func labelRow(text: String, icon: String?, color: Color, tooltip: String?) -> some View {
        HStack(spacing: 8) {
            if let icon = icon {
                Text(icon)
                    .font(.system(size: 9, weight: .black))
                    .foregroundColor(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(color)
                    .cornerRadius(3)
            }

            Text(text)
                .font(font)
                .foregroundColor(foregroundColor)
				.lineLimit(mode == .both ? 2 : 1)
                .minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.primary.opacity(0.15), lineWidth: 1)
        )
        .fixedSize(horizontal: false, vertical: true)
        .tooltipIfPresent(tooltip)
    }
}
