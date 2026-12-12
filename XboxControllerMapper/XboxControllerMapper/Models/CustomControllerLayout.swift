import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A local, visual-only controller layout. Coordinates use the image's unit square.
struct CustomControllerLayout: Decodable, Identifiable {
	struct Control: Decodable, Identifiable {
		let input: ControllerButton
		let x: Double
		let y: Double
		let width: Double
		let height: Double

		var id: ControllerButton { input }

		var isValid: Bool {
			x.isFinite && y.isFinite && width.isFinite && height.isFinite &&
			x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= 1 && y + height <= 1
		}
	}

	let version: Int
	let id: UUID
	let name: String
	let image: Data
	let controls: [Control]

	static let maximumFileSize = 6 * 1024 * 1024

	static func load(from url: URL) throws -> (layout: Self, data: Data) {
		let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
		guard values.isRegularFile == true, let size = values.fileSize, size <= maximumFileSize else {
			throw ImportError.fileSize
		}
		let data = try Data(contentsOf: url, options: [.mappedIfSafe])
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
		case fileSize, version, geometry, image, duplicate

		var errorDescription: String? {
			switch self {
			case .fileSize: return String(localized: "Choose a layout file smaller than 6 MB.")
			case .version: return String(localized: "This controller layout version is unsupported.")
			case .geometry: return String(localized: "Use a layout name and one valid region for each input.")
			case .image: return String(localized: "Use a PNG no larger than 2048 × 2048 pixels.")
			case .duplicate: return String(localized: "A different layout with this identifier is already installed.")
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

	func importLayout(from url: URL) throws -> CustomControllerLayout {
		let accessed = url.startAccessingSecurityScopedResource()
		defer { if accessed { url.stopAccessingSecurityScopedResource() } }

		let loaded = try CustomControllerLayout.load(from: url)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let destination = directory.appendingPathComponent(loaded.layout.id.uuidString).appendingPathExtension("json")
		let temporary = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
		try loaded.data.write(to: temporary, options: .atomic)
		defer { try? FileManager.default.removeItem(at: temporary) }
		do {
			try FileManager.default.linkItem(at: temporary, to: destination)
		} catch {
			guard FileManager.default.fileExists(atPath: destination.path) else { throw error }
			guard try CustomControllerLayout.load(from: destination).data == loaded.data else {
				throw CustomControllerLayout.ImportError.duplicate
			}
		}
		return loaded.layout
	}
}
