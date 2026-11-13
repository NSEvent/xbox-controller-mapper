import SwiftUI

/// Outlines of the MX Master 3 seen from above, traced on a grid laid over
/// an overhead product photo and mapped into preview coordinates (240×300)
/// by `p`. The shell is long and narrow at the nose, broad and squared at
/// the heel; the thumb-rest wing flares off the left flank and sweeps
/// diagonally into the heel. The left click panel runs deeper than the
/// right, and the steel wheel sits in a recessed channel between them.
enum MXMasterGeometry {
	/// A point on the tracing grid (≈8.6 mm per unit) in preview coordinates.
	static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
		CGPoint(x: 12.65 * x + 20.5, y: 12.65 * y - 5)
	}

	private static func rect(_ x: CGFloat, _ y: CGFloat, _ maxX: CGFloat, _ maxY: CGFloat) -> CGRect {
		CGRect(origin: p(x, y), size: CGSize(width: 12.65 * (maxX - x), height: 12.65 * (maxY - y)))
	}

	static let body: Path = {
		var path = Path()
		path.move(to: p(8.75, 1.55))
		path.addCurve(to: p(12.6, 2.4), control1: p(10.5, 1.5), control2: p(11.8, 1.9))
		path.addCurve(to: p(13.9, 4.2), control1: p(13.3, 2.8), control2: p(13.7, 3.4))
		path.addCurve(to: p(15.1, 13), control1: p(14.4, 6.5), control2: p(15.0, 9.5))
		path.addCurve(to: p(14.3, 20.6), control1: p(15.3, 16.5), control2: p(15.0, 19.2))
		path.addCurve(to: p(11, 23.0), control1: p(13.4, 21.7), control2: p(12.2, 22.7))
		path.addCurve(to: p(8, 22.6), control1: p(10, 23.2), control2: p(9, 23.1))
		path.addCurve(to: p(4.7, 15), control1: p(5.5, 21), control2: p(4.7, 18))
		path.addCurve(to: p(4.4, 3.2), control1: p(4.5, 11), control2: p(4.3, 6))
		path.addCurve(to: p(5.6, 1.6), control1: p(4.4, 2.2), control2: p(4.8, 1.65))
		path.addCurve(to: p(8.75, 1.55), control1: p(6.8, 1.55), control2: p(7.8, 1.5))
		path.closeSubpath()
		return path
	}()

	/// The thumb rest. It shares the shell's top surface, so the two are lit
	/// as one `silhouette`; the wing only adds its ribs and rim.
	static let wing: Path = {
		var path = Path()
		path.move(to: p(4.6, 9.2))
		path.addCurve(to: p(1.3, 10.5), control1: p(3.2, 9.4), control2: p(2.0, 9.8))
		path.addCurve(to: p(0.6, 12.5), control1: p(0.8, 11.0), control2: p(0.6, 11.7))
		path.addCurve(to: p(0.7, 18.0), control1: p(0.55, 14.5), control2: p(0.55, 16.5))
		path.addCurve(to: p(2.2, 19.6), control1: p(0.8, 18.8), control2: p(1.4, 19.3))
		path.addCurve(to: p(11, 23.0), control1: p(5, 21.2), control2: p(8.5, 23.2))
		path.addLine(to: p(11, 18))
		path.closeSubpath()
		return path
	}()

	static let silhouette = body.union(wing)

	/// The soft crease where the thumb flank meets the wing.
	static let thumbCrease: Path = {
		var path = Path()
		path.move(to: p(4.5, 9.4))
		path.addCurve(to: p(7.2, 21.8), control1: p(4.8, 14), control2: p(5.2, 19))
		return path
	}()

	static let wheelWell = Path(roundedRect: rect(7.95, 2.6, 10.4, 6.5), cornerRadius: 7, style: .continuous)
	static let wheel = Path(roundedRect: rect(8.45, 3.0, 9.85, 5.5), cornerRadius: 6, style: .continuous)
	/// The raised oval pod on the thumb flank that holds the thumb wheel.
	static let thumbPod = Path(roundedRect: rect(3.35, 8.5, 5.0, 11.75), cornerRadius: 9, style: .continuous)
	static let thumbWheelRecess = Path(roundedRect: rect(3.5, 8.75, 4.95, 11.4), cornerRadius: 5, style: .continuous)
	static let thumbWheel = Path(roundedRect: rect(3.6, 8.9, 4.9, 11.3), cornerRadius: 4, style: .continuous)

	// Seams around the click panels; the panels are these outlines closed
	// off past the body edge and clipped to it.
	static let leftClickSeam: [CGPoint] = [
		p(8.75, 0), p(8.75, 2.6), p(7.95, 2.6), p(7.95, 6.5), p(4.4, 7.3), p(2, 7.8),
	]
	static let rightClickSeam: [CGPoint] = [
		p(8.75, 0), p(8.75, 2.6), p(10.4, 2.6), p(10.4, 6.6), p(13.9, 8.3), p(13.1, 0),
	]

	static let leftClick = roundedPolygon(leftClickSeam + [p(0, 7.8), p(0, 0)], radius: 6)
		.intersection(body)
	static let rightClick = roundedPolygon(rightClickSeam, radius: 6).intersection(body)

	static func outline(for button: ControllerButton) -> Path {
		let wheelSplit = p(0, 4.25).y
		let thumbSplit = p(4.25, 0).x
		switch button {
		case .mxMasterLeftClick: return leftClick
		case .mxMasterRightClick: return rightClick
		case .mxMasterWheelUp: return wheel.intersection(Path(CGRect(x: 0, y: 0, width: 240, height: wheelSplit)))
		case .mxMasterWheelDown: return wheel.intersection(Path(CGRect(x: 0, y: wheelSplit, width: 240, height: 300)))
		case .mxMasterMiddle: return roundedRect(rect(8.4, 5.65, 9.9, 6.3), radius: 3.5)
		case .mxMasterModeShift: return roundedRect(rect(8.85, 6.8, 9.95, 7.9), radius: 3.5)
		case .mxMasterThumbWheelLeft: return thumbWheel.intersection(Path(CGRect(x: 0, y: 0, width: thumbSplit, height: 300)))
		case .mxMasterThumbWheelRight: return thumbWheel.intersection(Path(CGRect(x: thumbSplit, y: 0, width: 240, height: 300)))
		case .mxMasterGesture: return roundedRect(rect(1.2, 14.5, 3.9, 17.3), radius: 8)
		// Long, narrow keys one behind the other along the side, just below
		// the thumb pod: forward toward the nose, back behind it.
		case .mxMasterForward: return roundedRect(rect(2.6, 10.1, 3.3, 11.75), radius: 4.4)
		case .mxMasterBack: return roundedRect(rect(2.6, 11.95, 3.3, 13.6), radius: 4.4)
		default: return Path()
		}
	}

	private static func roundedRect(_ rect: CGRect, radius: CGFloat) -> Path {
		Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
	}

	/// A polyline through `points` with each interior corner rounded.
	static func roundedPolyline(_ points: [CGPoint], radius: CGFloat, closed: Bool = false) -> Path {
		var path = Path()
		guard let first = points.first else { return path }
		path.move(to: closed ? midpoint(points[points.count - 1], first) : first)
		let corners = closed ? points.indices : points.indices.dropFirst().dropLast()
		for index in corners {
			let next = points[(index + 1) % points.count]
			path.addArc(tangent1End: points[index], tangent2End: next, radius: radius)
		}
		if closed {
			path.closeSubpath()
		} else if let last = points.last {
			path.addLine(to: last)
		}
		return path
	}

	private static func roundedPolygon(_ points: [CGPoint], radius: CGFloat) -> Path {
		roundedPolyline(points, radius: radius, closed: true)
	}

	private static func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
		CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
	}
}

/// Wraps a fixed path so it can take shape modifiers.
struct MXMasterPathShape: Shape {
	let path: Path
	func path(in rect: CGRect) -> Path { path }
}

/// The non-interactive rendering: studio-lit matte graphite with a soft
/// floor shadow, darkened edges where the shell rolls away, steel wheels,
/// and recessed seams. Controls are drawn on top by `MXMasterMinimapView`.
struct MXMasterArtwork: View {
	private typealias G = MXMasterGeometry

	var body: some View {
		ZStack {
			floorShadow
			shell
			wing
			clickPanels
			wheelChannel
			thumbWheel
			sideButtons
		}
		.allowsHitTesting(false)
	}

	private var floorShadow: some View {
		ZStack {
			shape(G.silhouette).fill(Color.black.opacity(0.5)).blur(radius: 10).offset(y: 8)
			shape(G.silhouette).fill(Color.black.opacity(0.35)).blur(radius: 2.5).offset(y: 2)
		}
	}

	private var wing: some View {
		ZStack {
			// Slightly darker sculpted rest, blending into the palm.
			shape(G.wing).fill(Color.black.opacity(0.16)).blur(radius: 3)
			shape(G.thumbCrease).stroke(Color.black.opacity(0.55), lineWidth: 3).blur(radius: 2.5)
			shape(G.thumbCrease).stroke(Color.white.opacity(0.06), lineWidth: 1).blur(radius: 1).offset(x: 1.5)
			// Ribs sweep across the rest and fade out over the heel.
			ZStack {
				shape(wingRibs).stroke(Color.black.opacity(0.4), lineWidth: 0.8)
				shape(wingRibs).stroke(Color.white.opacity(0.06), lineWidth: 0.6).offset(x: 0.6, y: 0.8)
			}
			.mask(LinearGradient(
				colors: [.white, .white.opacity(0.5), .clear],
				startPoint: UnitPoint(x: 0.05, y: 0.75), endPoint: UnitPoint(x: 0.7, y: 0.85)
			))
			// The lighter bevel along its outer edge.
			shape(G.silhouette).stroke(
				LinearGradient(colors: [Color(white: 0.5), Color(white: 0.32)], startPoint: .top, endPoint: .bottom),
				lineWidth: 1.6
			)
			.mask(shape(G.wing).offset(x: -1))
		}
		.mask(shape(G.silhouette))
	}

	/// The sculpted diagonal ribs across the thumb rest and heel.
	private var wingRibs: Path {
		var path = Path()
		for step in 0..<10 {
			let y = 10 + CGFloat(step) * 1.35
			path.move(to: G.p(0, y))
			path.addQuadCurve(to: G.p(12, y + 6.5), control: G.p(5, y + 1.8))
		}
		return path
	}

	private var shell: some View {
		ZStack {
			shape(G.silhouette).fill(RadialGradient(
				colors: [Color(white: 0.33), Color(white: 0.24), Color(white: 0.14)],
				center: UnitPoint(x: 0.52, y: 0.5), startRadius: 8, endRadius: 170
			))
			// Edge falloff where the shell curves down toward the desk.
			shape(G.silhouette).stroke(Color.black.opacity(0.7), lineWidth: 22).blur(radius: 11)
				.mask(shape(G.silhouette))
			// Key light catching the front lip and left shoulder.
			shape(G.silhouette).stroke(Color.white.opacity(0.22), lineWidth: 1.2).blur(radius: 0.6)
				.mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35)))
				.mask(shape(G.silhouette))
			Ellipse().fill(Color.white.opacity(0.07)).frame(width: 100, height: 160)
				.blur(radius: 20).position(G.p(9.5, 11.5))
		}
	}

	private var clickPanels: some View {
		ZStack {
			ForEach([G.leftClick, G.rightClick].indices, id: \.self) { index in
				shape([G.leftClick, G.rightClick][index]).fill(LinearGradient(
					colors: [Color.white.opacity(0.07), Color.white.opacity(0.0)],
					startPoint: .top, endPoint: .bottom
				))
			}
			seams.stroke(Color.white.opacity(0.07), lineWidth: 1).offset(x: 0.7, y: 0.9)
			seams.stroke(Color.black.opacity(0.75), lineWidth: 1.2)
		}
		.mask(shape(G.body))
	}

	private var seams: MXMasterPathShape {
		var path = G.roundedPolyline(G.leftClickSeam, radius: 6)
		path.addPath(G.roundedPolyline(G.rightClickSeam, radius: 6))
		return shape(path)
	}

	private var wheelChannel: some View {
		ZStack {
			shape(G.wheelWell).fill(Color(white: 0.11))
			shape(G.wheelWell).stroke(Color.black.opacity(0.8), lineWidth: 5).blur(radius: 2.5).mask(shape(G.wheelWell))
			// The wheel-click block below the wheel, and the mode-shift key.
			plasticKey(G.outline(for: .mxMasterMiddle), tone: 0.15)
			plasticKey(G.outline(for: .mxMasterModeShift), tone: 0.22)
			steelWheel(G.wheel, ribSpacing: 1.7, bands: [125])
		}
	}

	private var thumbWheel: some View {
		ZStack {
			plasticKey(G.thumbPod, tone: 0.2)
			shape(G.thumbWheelRecess).fill(Color(white: 0.06))
			shape(G.thumbWheelRecess).stroke(Color.black, lineWidth: 4).blur(radius: 2).mask(shape(G.thumbWheelRecess))
			steelWheel(G.thumbWheel, ribSpacing: 1.7, bands: [])
		}
	}

	private var sideButtons: some View {
		ZStack {
			let gesture = G.outline(for: .mxMasterGesture)
			shape(gesture).fill(Color.white.opacity(0.04))
			shape(gesture).stroke(Color.black.opacity(0.55), lineWidth: 1)
			shape(gesture).stroke(Color.white.opacity(0.06), lineWidth: 0.6).offset(x: 0.6, y: 0.8)
			// The side keys sit in a shared dark slot.
			shape(sideKeySlot).fill(Color.black.opacity(0.7)).blur(radius: 0.6)
			plasticKey(G.outline(for: .mxMasterForward), tone: 0.2)
			plasticKey(G.outline(for: .mxMasterBack), tone: 0.2)
		}
	}

	private var sideKeySlot: Path {
		G.outline(for: .mxMasterForward).boundingRect.union(G.outline(for: .mxMasterBack).boundingRect)
			.insetBy(dx: -1.2, dy: -1.2)
			.pathRounded(radius: 5.5)
	}

	private func plasticKey(_ outline: Path, tone: Double) -> some View {
		ZStack {
			shape(outline).fill(Color.black.opacity(0.5)).blur(radius: 1.2).offset(y: 1.2)
			shape(outline).fill(LinearGradient(
				colors: [Color(white: tone + 0.07), Color(white: tone - 0.04)],
				startPoint: .top, endPoint: .bottom
			))
			shape(outline).stroke(Color.white.opacity(0.12), lineWidth: 0.6)
		}
	}

	/// A knurled steel cylinder seen from above: bright where its crown faces
	/// the light, falling off toward the front and back, with polished bands.
	private func steelWheel(_ outline: Path, ribSpacing: CGFloat, bands: [CGFloat]) -> some View {
		let bounds = outline.boundingRect
		var ribs = Path()
		var y = bounds.minY + ribSpacing / 2
		while y < bounds.maxY {
			ribs.move(to: CGPoint(x: bounds.minX, y: y))
			ribs.addLine(to: CGPoint(x: bounds.maxX, y: y))
			y += ribSpacing
		}
		var bandPath = Path()
		for x in bands { bandPath.addRect(CGRect(x: x - 0.9, y: bounds.minY, width: 1.8, height: bounds.height)) }

		return ZStack {
			shape(outline).fill(LinearGradient(
				stops: [
					.init(color: Color(white: 0.08), location: 0),
					.init(color: Color(white: 0.42), location: 0.25),
					.init(color: Color(white: 0.88), location: 0.42),
					.init(color: Color(white: 0.5), location: 0.6),
					.init(color: Color(white: 0.16), location: 0.85),
					.init(color: Color(white: 0.06), location: 1),
				],
				startPoint: .top, endPoint: .bottom
			))
			shape(ribs).stroke(Color.black.opacity(0.45), lineWidth: 0.6)
			shape(ribs).stroke(Color.white.opacity(0.12), lineWidth: 0.4).offset(y: 0.6)
			shape(bandPath).fill(Color.black.opacity(0.4))
			// Specular streak where the crown faces the key light.
			Rectangle().fill(Color.white.opacity(0.55))
				.frame(width: bounds.width, height: bounds.height * 0.08)
				.blur(radius: 1.2)
				.position(x: bounds.midX, y: bounds.minY + bounds.height * 0.4)
			// Rounded edges of the rim.
			shape(outline).fill(LinearGradient(
				colors: [Color.black.opacity(0.55), .clear, .clear, Color.black.opacity(0.55)],
				startPoint: .leading, endPoint: .trailing
			))
		}
		.mask(shape(outline))
	}

	private func shape(_ path: Path) -> MXMasterPathShape { MXMasterPathShape(path: path) }
}

private extension CGRect {
	func pathRounded(radius: CGFloat) -> Path {
		Path(roundedRect: self, cornerRadius: radius, style: .continuous)
	}
}
