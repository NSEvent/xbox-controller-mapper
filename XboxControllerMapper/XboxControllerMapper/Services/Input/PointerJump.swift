import AppKit
import ApplicationServices

/// Quartz and Accessibility share display coordinates, with positive Y down.
nonisolated enum PointerJump: CGKeyCode, CaseIterable, Sendable {
	case left = 0xF060, up, down, right

	var label: String {
		switch self {
		case .left: "Left"
		case .up: "Up"
		case .down: "Down"
		case .right: "Right"
		}
	}

	func score(_ frame: CGRect, from origin: CGPoint) -> CGFloat? {
		guard frame.width >= 3, frame.height >= 3, !frame.contains(origin),
			  frame.midX.isFinite, frame.midY.isFinite else { return nil }
		let dx = frame.midX - origin.x
		let dy = frame.midY - origin.y
		let forward: CGFloat
		let lateral: CGFloat
		switch self {
		case .left: forward = -dx; lateral = abs(dy)
		case .right: forward = dx; lateral = abs(dy)
		case .up: forward = -dy; lateral = abs(dx)
		case .down: forward = dy; lateral = abs(dx)
		}
		guard forward > 0, lateral <= forward else { return nil }
		return hypot(forward, lateral) + lateral * 0.5
	}
}

/// Read control geometry only on an explicit jump request. No UI text, input
/// values or screenshots are collected. Never click, activate, or change focus.
@MainActor
enum PointerJumpService {
	private static var searching = false
	private static let worker = DispatchQueue(label: "ControllerKeys.pointerJump", qos: .userInitiated)

	static func request(_ direction: PointerJump, simulator: InputSimulator) {
		guard !searching, AXIsProcessTrusted(),
			  let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
			  let start = CGEvent(source: nil)?.location else { return }
		searching = true
		worker.async {
			let target = destination(direction, pid: pid, from: start)
			DispatchQueue.main.async {
				defer { searching = false }
				guard let target, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
					  let current = CGEvent(source: nil)?.location,
					  hypot(current.x - start.x, current.y - start.y) < 2,
					  NSEvent.pressedMouseButtons == 0,
					  !UniversalControlMouseRelay.shared.isRoutingToRemote else { return }
				simulator.warpMouseTo(point: target)
			}
		}
	}

	private nonisolated static func attribute(_ node: AXUIElement, _ key: String) -> CFTypeRef? {
		var result: CFTypeRef?
		guard AXUIElementCopyAttributeValue(node, key as CFString, &result) == .success else { return nil }
		return result
	}

	private nonisolated static func element(_ node: AXUIElement, _ key: String) -> AXUIElement? {
		guard let result = attribute(node, key), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
		return (result as! AXUIElement)
	}

	private nonisolated static func frame(_ node: AXUIElement) -> CGRect? {
		guard let position = attribute(node, kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
			  let size = attribute(node, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
		var rect = CGRect.zero
		guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
			  AXValueGetValue(size as! AXValue, .cgSize, &rect.size) else { return nil }
		return rect
	}

	private nonisolated static func destination(_ direction: PointerJump, pid: pid_t, from origin: CGPoint) -> CGPoint? {
		let deadline = ProcessInfo.processInfo.systemUptime + 0.3
		let app = AXUIElementCreateApplication(pid)
		AXUIElementSetMessagingTimeout(app, 0.04)
		guard let window = element(app, kAXFocusedWindowAttribute), let bounds = frame(window) else { return nil }
		let roles: Set<String> = [kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole,
			kAXTextFieldRole, kAXComboBoxRole, kAXSliderRole, kAXMenuButtonRole, "AXLink", "AXSwitch"]
		var queue = [window]
		var index = 0
		var candidates: [(score: CGFloat, point: CGPoint, control: AXUIElement)] = []
		while index < queue.count && ProcessInfo.processInfo.systemUptime < deadline {
			let node = queue[index]
			index += 1
			AXUIElementSetMessagingTimeout(node, 0.04)
			guard let role = attribute(node, kAXRoleAttribute) as? String else { continue }
			if roles.contains(role) {
				guard (attribute(node, kAXEnabledAttribute) as? Bool) != false,
					  let rect = frame(node), let score = direction.score(rect, from: origin) else { continue }
				let center = CGPoint(x: rect.midX, y: rect.midY)
				if bounds.contains(center) { candidates.append((score, center, node)) }
			} else if queue.count < 400 {
				var children: CFArray?
				if AXUIElementCopyAttributeValues(node, kAXChildrenAttribute as CFString, 0, 400 - queue.count, &children) == .success,
				   let list = children as? [AXUIElement] { queue.append(contentsOf: list) }
			}
		}

		// Skip controls behind sheets, outside scroll viewports or obscured by other windows.
		let system = AXUIElementCreateSystemWide()
		AXUIElementSetMessagingTimeout(system, 0.04)
		for target in candidates.sorted(by: { $0.score < $1.score }).prefix(8) {
			guard ProcessInfo.processInfo.systemUptime < deadline + 0.1 else { break }
			var hit: AXUIElement?
			guard AXUIElementCopyElementAtPosition(system, Float(target.point.x), Float(target.point.y), &hit) == .success else { continue }
			for _ in 0..<4 {
				guard let current = hit else { break }
				if CFEqual(current, target.control) { return target.point }
				AXUIElementSetMessagingTimeout(current, 0.04)
				hit = element(current, kAXParentAttribute)
			}
		}
		return nil
	}
}
