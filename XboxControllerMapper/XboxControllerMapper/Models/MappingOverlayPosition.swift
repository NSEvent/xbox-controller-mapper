import CoreGraphics
import Foundation

/// AppKit coordinates start at the lower left of each screen's frame.
enum MappingOverlayPosition: String, CaseIterable, Codable {
	case topLeft, topCenter, topRight
	case centerLeft, center, centerRight
	case bottomLeft, bottomCenter, bottomRight

	var title: String {
		switch self {
		case .topLeft: String(localized: "Top Left")
		case .topCenter: String(localized: "Top Center")
		case .topRight: String(localized: "Top Right")
		case .centerLeft: String(localized: "Center Left")
		case .center: String(localized: "Center")
		case .centerRight: String(localized: "Center Right")
		case .bottomLeft: String(localized: "Bottom Left")
		case .bottomCenter: String(localized: "Bottom Center")
		case .bottomRight: String(localized: "Bottom Right")
		}
	}

	/// The menu bar can be hidden, so visibleFrame alone may include the camera.
	static func bounds(visible: CGRect, screen: CGRect, safeTop: CGFloat) -> CGRect {
		var usable = visible
		usable.size.height = max(0, min(visible.maxY, screen.maxY - safeTop) - visible.minY)
		return usable.insetBy(dx: min(16, usable.width / 4), dy: min(16, usable.height / 4))
	}

	func frame(for size: CGSize, in bounds: CGRect) -> CGRect {
		let width = min(bounds.width, size.width)
		let height = min(bounds.height, size.height)
		let x: CGFloat
		let y: CGFloat
		switch self {
		case .topLeft, .centerLeft, .bottomLeft: x = bounds.minX
		case .topCenter, .center, .bottomCenter: x = bounds.minX + floor((bounds.width - width) / 2)
		case .topRight, .centerRight, .bottomRight: x = bounds.maxX - width
		}
		switch self {
		case .topLeft, .topCenter, .topRight: y = bounds.maxY - height
		case .centerLeft, .center, .centerRight: y = bounds.minY + floor((bounds.height - height) / 2)
		case .bottomLeft, .bottomCenter, .bottomRight: y = bounds.minY
		}
		return CGRect(x: x, y: y, width: width, height: height)
	}
}
