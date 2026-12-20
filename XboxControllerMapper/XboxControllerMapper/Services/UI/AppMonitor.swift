import Foundation
import AppKit
import Combine

/// Monitors the frontmost application for per-app mapping overrides
@MainActor
class AppMonitor: ObservableObject {
    @Published var frontmostApp: NSRunningApplication?
    @Published var frontmostBundleId: String?
    @Published var frontmostAppName: String?
	@Published private(set) var nativeControllerFocused = false
	private var nativeControllerPaths = Set<String>()
	private var launcherIDs = [String: String]()
	/// Folder entries (lines ending in "/"), longest first so the most specific folder wins.
	private var nativeControllerFolders: [(prefix: String, launcherID: String?)] = []

    private var cancellables = Set<AnyCancellable>()
	private var appInfoCache: [String: AppInfo] = [:]
	private var unavailableBundleIds = Set<String>()

    /// Tests that script `frontmostBundleId` pass `observesWorkspace: false` so a
    /// real app activation elsewhere can't overwrite the scripted value.
	init(observesWorkspace: Bool = true, configDirectory: URL? = nil) {
		// Standalone game executables may have no bundle ID. Match only paths the
		// user opted into, never an unrelated process with the same filename.
		// A line ending in "/" opts in every executable beneath that folder, for
		// emulators that start each game as its own program.
		let directory = ProfileConfigPathResolver.resolve(
			fileManager: .default, configDirectoryOverride: configDirectory
		).configDirectory
		let file = directory.appendingPathComponent("native-controller-paths.txt")
		let contents = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
		for line in contents.split(whereSeparator: \.isNewline) {
			let fields = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
			guard let path = fields.first, !path.isEmpty else { continue }
			let launcherID = fields.count == 2 && !fields[1].isEmpty ? String(fields[1]) : nil
			if path.hasSuffix("/") {
				guard path.count > 1 else { continue }  // "/" alone would match every process.
				nativeControllerFolders.append((String(path), launcherID))
				continue
			}
			nativeControllerPaths.insert(String(path))
			if let launcherID { launcherIDs[String(path)] = launcherID }
		}
		nativeControllerFolders.sort { $0.prefix.count > $1.prefix.count }
        guard observesWorkspace else { return }
        setupNotifications()
        updateFrontmostApp()
    }

    private func setupNotifications() {
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    self?.setFrontmostApp(app)
                }
            }
            .store(in: &cancellables)
    }

    private func updateFrontmostApp() {
        if let app = NSWorkspace.shared.frontmostApplication {
            setFrontmostApp(app)
        }
    }

    private func setFrontmostApp(_ app: NSRunningApplication) {
		updateNativeControllerFocus(executableURL: app.executableURL, bundleID: app.bundleIdentifier)
        frontmostApp = app
        frontmostAppName = app.localizedName
    }

	func updateNativeControllerFocus(executableURL: URL?, bundleID: String? = nil) {
		let match = nativeControllerMatch(for: executableURL)
		let focused = match != nil
		// Keep output muted throughout both profile transitions.
		if focused && !nativeControllerFocused { nativeControllerFocused = true }
		frontmostBundleId = match?.launcherID ?? bundleID
		if !focused && nativeControllerFocused { nativeControllerFocused = false }
	}

	private struct NativeControllerMatch { let launcherID: String? }

	/// An exact path line wins over folder lines; among folders the longest prefix wins.
	private func nativeControllerMatch(for executableURL: URL?) -> NativeControllerMatch? {
		guard let path = executableURL?.path else { return nil }
		if nativeControllerPaths.contains(path) { return NativeControllerMatch(launcherID: launcherIDs[path]) }
		guard let folder = nativeControllerFolders.first(where: { path.hasPrefix($0.prefix) }) else { return nil }
		return NativeControllerMatch(launcherID: folder.launcherID)
	}

    /// Gets a list of all running applications (for UI picker)
    var runningApplications: [AppInfo] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> AppInfo? in
                guard let bundleId = app.bundleIdentifier,
                      let name = app.localizedName else { return nil }
                return AppInfo(
                    bundleIdentifier: bundleId,
                    name: name,
                    icon: app.icon
                )
            }
            .sorted { $0.name < $1.name }
    }

    /// Gets a list of installed applications (for UI picker)
    var installedApplications: [AppInfo] {
        let appDirectories = [
            "/Applications",
            "/Applications/Utilities",
            "/System/Applications",
            "/System/Applications/Utilities",  // Terminal, Activity Monitor, Disk Utility, etc.
            "/System/Library/CoreServices",    // Finder and other system utilities
            "/System/Cryptexes/App/System/Applications",  // Some system apps on newer macOS
            NSHomeDirectory() + "/Applications"
        ]

        var apps: [AppInfo] = []

        for directory in appDirectories {
            guard let contents = try? FileManager.default.contentsOfDirectory(atPath: directory) else {
                continue
            }

            for item in contents where item.hasSuffix(".app") {
                let path = (directory as NSString).appendingPathComponent(item)
                if let bundle = Bundle(path: path),
                   let bundleId = bundle.bundleIdentifier {
                    let name = (item as NSString).deletingPathExtension
                    let icon = NSWorkspace.shared.icon(forFile: path)
                    apps.append(AppInfo(bundleIdentifier: bundleId, name: name, icon: icon))
                }
            }
        }

        return apps.sorted { $0.name < $1.name }
    }

    /// Gets app info for a bundle identifier
    func appInfo(for bundleId: String) -> AppInfo? {
		if let cached = appInfoCache[bundleId] { return cached }
		if unavailableBundleIds.contains(bundleId) { return nil }

        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            let name = url.deletingPathExtension().lastPathComponent
            let icon = NSWorkspace.shared.icon(forFile: url.path)
			let info = AppInfo(bundleIdentifier: bundleId, name: name, icon: icon)
			appInfoCache[bundleId] = info
			return info
        }
		unavailableBundleIds.insert(bundleId)
        return nil
    }
}

/// Information about an application
struct AppInfo: Identifiable, Hashable {
    let bundleIdentifier: String
    let name: String
    let icon: NSImage?

    var id: String { bundleIdentifier }

    func hash(into hasher: inout Hasher) {
        hasher.combine(bundleIdentifier)
    }

    static func == (lhs: AppInfo, rhs: AppInfo) -> Bool {
        lhs.bundleIdentifier == rhs.bundleIdentifier
    }
}
