import AppKit
import SwiftUI
import XCTest
@testable import ControllerKeys

/// The Connection Guides window has a fixed dark tint, so its text must stay
/// light even when the system is in Light Mode. Before the fix, `.primary`
/// resolved to black on the near-black cards. OCR still reads that dim text,
/// so this counts bright neutral (white-ish text) pixels instead: ~1.8% of the
/// window with the fix, 0 without it.
@MainActor
final class ConnectionGuidesContrastTests: XCTestCase {
	func testGuideTextStaysLightInLightMode() async throws {
		let bitmap = try await renderInLightMode(ConnectionGuidesView(), name: "connection-guides-light")
		var bright = 0
		var sampled = 0
		for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
			for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
				sampled += 1
				guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.8 else { continue }
				if min(color.redComponent, color.greenComponent, color.blueComponent) > 0.67 { bright += 1 }
			}
		}
		XCTAssertGreaterThan(Double(bright) / Double(max(sampled, 1)), 0.005,
			"Light Mode guide text rendered dark on the dark cards (\(bright) of \(sampled) samples bright)")
	}

	private func renderInLightMode<Content: View>(_ content: Content, name: String) async throws -> NSBitmapImageRep {
		let host = NSHostingView(rootView: content.environment(\.colorScheme, .light))
		let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		window.appearance = NSAppearance(named: .aqua)
		window.contentView = host
		host.frame = CGRect(origin: .zero, size: host.fittingSize)
		defer { window.close() }
		try await Task.sleep(nanoseconds: 200_000_000)
		host.layoutSubtreeIfNeeded()
		let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
		host.cacheDisplay(in: host.bounds, to: bitmap)
		if let directory = ProcessInfo.processInfo.environment["CONTROLLERKEYS_AUDIT_SNAPSHOTS"] {
			let folder = URL(fileURLWithPath: directory, isDirectory: true)
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
			try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
				.write(to: folder.appendingPathComponent("\(name).png"))
		}
		return bitmap
	}
}
