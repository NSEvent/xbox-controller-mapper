import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A local, visual-only controller layout. Coordinates use the image's unit square.
struct CustomControllerLayout: Decodable, Identifiable, Equatable {
	enum ButtonStyle: String, Decodable {
		case xbox, playstation, nintendo
	}

	enum Arrangement: String, Decodable {
		case stack, cross
	}

	struct Panel: Decodable, Equatable {
		let dx: Double
		let dy: Double
		let group: String?
		let arrangement: Arrangement?
	}

	struct Control: Decodable, Identifiable, Equatable {
		let input: ControllerButton
		let label: String?
		let x: Double
		let y: Double
		let width: Double
		let height: Double
		let panel: Panel?
		let group: String?
		let arrangement: Arrangement?

		private enum CodingKeys: String, CodingKey {
			case input, label, x, y, width, height, panel, group, arrangement
		}

		init(from decoder: Decoder) throws {
			let fields = try decoder.container(keyedBy: CodingKeys.self)
			input = try fields.decode(ControllerButton.self, forKey: .input)
			x = try fields.decode(Double.self, forKey: .x)
			y = try fields.decode(Double.self, forKey: .y)
			width = try fields.decode(Double.self, forKey: .width)
			height = try fields.decode(Double.self, forKey: .height)
			panel = try fields.decodeIfPresent(Panel.self, forKey: .panel)
			group = try fields.decodeIfPresent(String.self, forKey: .group)
			arrangement = try fields.decodeIfPresent(Arrangement.self, forKey: .arrangement)
			// Older layouts can contain unrelated metadata called "label".
			// Compare unusable labels exactly like omitted ones on reimport.
			label = (try? fields.decode(String.self, forKey: .label)).flatMap(Self.normalizedLabel)
		}

		private static func normalizedLabel(_ raw: String) -> String? {
			guard raw.utf8.count <= 128 else { return nil }
			let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
			var hasVisibleBase = false
			for character in text {
				// Subdivision flags combine a black flag with invisible tag scalars.
				let scalars = character.unicodeScalars
				if scalars.first?.value == 0x1F3F4 && scalars.last?.value == 0xE007F &&
					scalars.dropFirst().allSatisfy({ (0xE0020...0xE007F).contains($0.value) }) {
					hasVisibleBase = true
					continue
				}
				for scalar in scalars {
					let properties = scalar.properties
					if properties.isJoinControl { continue }
					switch properties.generalCategory {
					case .control, .format, .lineSeparator, .paragraphSeparator:
						return nil
					case .spaceSeparator, .nonspacingMark, .spacingMark, .enclosingMark, .unassigned:
						continue
					default:
						// U+2800 (Braille blank) is a symbol, but has no visible dots.
						if !properties.isDefaultIgnorableCodePoint && scalar.value != 0x2800 { hasVisibleBase = true }
					}
				}
			}
			return hasVisibleBase ? text : nil
		}

		var groupName: String? { group ?? panel?.group }
		var region: CGRect { CGRect(x: x, y: y, width: width, height: height) }

		var id: ControllerButton { input }

		var isValid: Bool {
			if let panel, !panel.dx.isFinite || !panel.dy.isFinite { return false }
			if let groupName, groupName.count > 80 || groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
			return x.isFinite && y.isFinite && width.isFinite && height.isFinite &&
			x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= 1 && y + height <= 1
		}
	}

	struct MappingPanel: Identifiable {
		let id: ControllerButton
		let inputs: [ControllerButton]
		let center: CGPoint
		let arrangement: Arrangement
	}

	/// The first offset in file order positions the entire group relative
	/// to the combined regions, even when earlier members omit the offset.
	var panelPlan: (panels: [MappingPanel], list: [Control]) {
		guard controls.contains(where: { $0.panel != nil }) else { return ([], controls) }
		var panels: [MappingPanel] = []
		var assigned: Set<ControllerButton> = []
		for control in controls {
			guard let offset = control.panel, !assigned.contains(control.input) else { continue }
			let members = control.groupName.map { group in controls.filter { $0.groupName == group } } ?? [control]
			let bounds = members.reduce(CGRect.null) { $0.union($1.region) }
			let center = CGPoint(x: bounds.midX + offset.dx, y: bounds.midY + offset.dy)
			let inputs = members.map(\.input)
			assigned.formUnion(inputs)
			// The built-in cross always edits these four directions. Keep
			// partial or mixed groups intact rather than losing other inputs.
			let directions: [ControllerButton] = [.dpadUp, .dpadLeft, .dpadRight, .dpadDown]
			let requested = members.compactMap { $0.arrangement ?? $0.panel?.arrangement }.first
				?? (control.groupName?.lowercased() == "dpad" ? .cross : .stack)
			let cross = requested == .cross && Set(inputs) == Set(directions)
			panels.append(MappingPanel(
				id: control.input, inputs: cross ? directions : inputs,
				center: center, arrangement: cross ? .cross : .stack
			))
		}
		return (panels, controls.filter { !assigned.contains($0.input) })
	}

	let version: Int
	let id: UUID
	let name: String
	let image: Data
	let controls: [Control]
	var buttonStyle: ButtonStyle? = nil

	/// Key by physical input because a cross can reorder the controls.
	func labelOverride(for input: ControllerButton) -> String? {
		controls.first(where: { $0.input == input })?.label
	}

	static let maximumFileSize = 6 * 1024 * 1024

	static func load(from url: URL) throws -> (layout: Self, data: Data) {
		let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
		guard values.isRegularFile == true, let size = values.fileSize, size <= maximumFileSize else {
			throw ImportError.fileSize
		}
		let data = try Data(contentsOf: url)
		guard data.count <= maximumFileSize else { throw ImportError.fileSize }
		let layout = try JSONDecoder().decode(Self.self, from: data)
		try layout.validate()
		return (layout, data)
	}

	private func validate() throws {
		guard version == 1 else { throw ImportError.version }
		guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 80,
			  (1...64).contains(controls.count), controls.allSatisfy(\.isValid),
			  Set(controls.map(\.input)).count == controls.count else { throw ImportError.geometry }
		guard image.count <= 4 * 1024 * 1024,
			  let source = CGImageSourceCreateWithData(image as CFData, nil),
			  CGImageSourceGetType(source) as String? == UTType.png.identifier,
			  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
			  let width = properties[kCGImagePropertyPixelWidth as String] as? Int, (1...2048).contains(width),
			  let height = properties[kCGImagePropertyPixelHeight as String] as? Int, (1...2048).contains(height),
			  CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { throw ImportError.image }
	}

	enum ImportError: LocalizedError {
		case fileSize, version, geometry, image, changed

		var errorDescription: String? {
			switch self {
			case .fileSize: return String(localized: "Choose a layout file smaller than 6 MB.")
			case .version: return String(localized: "This controller layout version is unsupported.")
			case .geometry: return String(localized: "Use a layout name and one valid region for each input.")
			case .image: return String(localized: "Use a PNG no larger than 2048 × 2048 pixels.")
			case .changed: return String(localized: "The installed layout has changed. Please try again.")
			}
		}
	}
}

struct CustomControllerLayoutLibrary {
	let directory: URL

	func installedLayouts() -> [CustomControllerLayout] {
		let paths = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
		return paths.filter { $0.pathExtension == "json" }.compactMap { url -> CustomControllerLayout? in
			guard let loaded = try? CustomControllerLayout.load(from: url),
				  url.deletingPathExtension().lastPathComponent == loaded.layout.id.uuidString else { return nil }
			return loaded.layout
		}.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
	}

	/// Hold the validated bytes while the user decides, even if the source
	/// disappears or its security-scoped access ends.
	struct Replacement: Error {
		let installed: CustomControllerLayout
		let incoming: CustomControllerLayout
		fileprivate let data: Data
	}

	private func path(for id: UUID) -> URL {
		directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
	}

	private func verifiedPath(for layout: CustomControllerLayout) throws -> URL {
		let url = path(for: layout.id)
		guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
			  try CustomControllerLayout.load(from: url).layout == layout else {
			throw CustomControllerLayout.ImportError.changed
		}
		return url
	}

	func replace(_ replacement: Replacement) throws {
		let url = try verifiedPath(for: replacement.installed)
		try replacement.data.write(to: url, options: .atomic)
	}

	func delete(_ layout: CustomControllerLayout) throws {
		try FileManager.default.removeItem(at: verifiedPath(for: layout))
	}

	func importLayout(from url: URL) throws -> CustomControllerLayout {
		let accessed = url.startAccessingSecurityScopedResource()
		defer { if accessed { url.stopAccessingSecurityScopedResource() } }

		let loaded = try CustomControllerLayout.load(from: url)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let destination = path(for: loaded.layout.id)
		let temporary = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
		try loaded.data.write(to: temporary, options: .atomic)
		defer { try? FileManager.default.removeItem(at: temporary) }
		do {
			try FileManager.default.linkItem(at: temporary, to: destination)
		} catch {
			guard FileManager.default.fileExists(atPath: destination.path) else { throw error }
			let existing = try CustomControllerLayout.load(from: destination).layout
			guard existing.id == loaded.layout.id else { throw CustomControllerLayout.ImportError.changed }
			guard existing == loaded.layout else {
				throw Replacement(installed: existing, incoming: loaded.layout, data: loaded.data)
			}
		}
		return loaded.layout
	}
}
