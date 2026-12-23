import XCTest
@testable import ControllerKeys

@MainActor
final class SystemCommandLifecycleTests: XCTestCase {
	private var directory: URL!
	private var profileManager: ProfileManager!
	private var frontmost: String?
	private var hidden: [String] = []
	private var opened: [URL] = []
	private var scripts: [String] = []
	private var executor: SystemCommandExecutor!

	override func setUp() async throws {
		try await super.setUp()
		directory = FileManager.default.temporaryDirectory
			.appendingPathComponent("controllerkeys-commands-\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		profileManager = ProfileManager(configDirectoryOverride: directory)
		executor = SystemCommandExecutor(
			profileManager: profileManager,
			appURLResolver: { URL(fileURLWithPath: "/Applications/\($0).app") },
			appOpener: { [weak self] url, _, completion in
				self?.opened.append(url)
				completion(nil, NSError(domain: "test", code: 1)) // stops before the Cmd+N delay
			},
			urlOpener: { _ in },
			appleScriptRunner: { [weak self] in self?.scripts.append($0); return nil },
			newWindowShortcutSender: {},
			frontmostAppHider: { [weak self] in
				guard let self, self.frontmost == $0 else { return false }
				self.hidden.append($0)
				return true
			}
		)
	}

	override func tearDown() async throws {
		executor = nil
		profileManager = nil
		try? FileManager.default.removeItem(at: directory)
		try await super.tearDown()
	}

	// MARK: - Launch App (771e72b3)

	func testLaunchingTheFrontmostAppHidesItInstead() async {
		frontmost = "com.example.front"
		await launch("com.example.front", newWindow: false)
		XCTAssertEqual(hidden, ["com.example.front"])
		XCTAssertEqual(opened, [])
	}

	func testLaunchingAnotherAppOrANewWindowStillOpens() async {
		frontmost = "com.example.front"
		await launch("com.example.other", newWindow: false)
		await launch("com.example.front", newWindow: true)
		XCTAssertEqual(hidden, [])
		XCTAssertEqual(opened.count, 2)
	}

	private func launch(_ id: String, newWindow: Bool) async {
		executor.execute(.launchApp(bundleIdentifier: id, newWindow: newWindow))
		await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
	}

	// MARK: - Terminal

	func testTerminalCommandUsesTheSharedEscapedScript() async {
		profileManager.setDefaultTerminalApp("iTerm")
		let command = #"echo "hi" && echo '\'"#
		executor.execute(.shellCommand(command: command, inTerminal: true))
		await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
		XCTAssertEqual(scripts, [TerminalAppleScript.source(command: command, sanitizedAppName: "iTerm")])
	}

	func testTerminalAppNameThatBreaksOutOfTheScriptRunsNothing() async {
		profileManager.setDefaultTerminalApp("Terminal\"\ndo shell script \"id")
		executor.execute(.shellCommand(command: "ls", inTerminal: true))
		await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
		XCTAssertEqual(scripts, [])
	}

	// MARK: - Silent shell commands

	/// More stderr than a pipe holds (64 KB) must be drained, or the command
	/// blocks on the write and never gets to its next step.
	func testCommandWithLargeErrorOutputFinishes() async {
		let path = directory.appendingPathComponent("after-stderr").path
		run("head -c 300000 /dev/zero | tr '\\0' x >&2; touch '\(path)'")
		let finished = await waitForMarker("after-stderr", timeout: 10)
		XCTAssertTrue(finished)
	}

	/// Silent commands and OBS requests share one serial queue.
	func testLongRunningCommandDoesNotBlockLaterCommands() async {
		run("exec sleep 6")
		let ranInTime = await runMarker("after-sleep", timeout: 4)
		XCTAssertTrue(ranInTime)
	}

	/// `command &` returns at once, but the child keeps the stderr pipe open.
	func testBackgroundedCommandDoesNotBlockLaterCommands() async {
		run("sleep 6 &")
		let ranInTime = await runMarker("after-background", timeout: 4)
		XCTAssertTrue(ranInTime)
	}

	/// The child outlives its shell and then writes to stderr. If the pipe had
	/// been closed, the write would kill it before it got to `touch`.
	func testBackgroundedCommandCanStillWriteErrorsLater() async {
		let path = directory.appendingPathComponent("survived").path
		run("(sleep 0.5; /bin/echo late >&2 && touch '\(path)') &")
		let survived = await waitForMarker("survived", timeout: 5)
		XCTAssertTrue(survived)
	}

	/// Step 2 may use what step 1 made, so a macro waits as long as it takes.
	/// Nothing outside that macro run does.
	func testSlowMacroStepsStayInOrderWithoutBlockingAnythingElse() async throws {
		let macros = MacroExecutor(inputSimulator: MockInputSimulator(), systemCommandExecutor: executor)
		let path = directory.appendingPathComponent("macro").path
		macros.execute(Macro(name: "Slow", steps: [
			.shellCommand(command: "sleep 3; echo 1 >> '\(path)'", inTerminal: false),
			.shellCommand(command: "echo 2 >> '\(path)'", inTerminal: false)
		]))
		let other = directory.appendingPathComponent("other-macro").path
		macros.execute(Macro(name: "Quick", steps: [.shellCommand(command: "touch '\(other)'", inTerminal: false)]))
		let buttonRan = await runMarker("button", timeout: 2)
		let otherMacroRan = await waitForMarker("other-macro", timeout: 2)
		XCTAssertTrue(buttonRan)
		XCTAssertTrue(otherMacroRan)
		XCTAssertFalse(FileManager.default.fileExists(atPath: path), "precondition: step 1 is still running")

		let read = { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }
		let finished = await waitForCondition(timeout: 10) { read().contains("2") }
		XCTAssertTrue(finished)
		XCTAssertEqual(read(), "1\n2\n")
	}

	func testQuickCommandsRunInOrder() async throws {
		let path = directory.appendingPathComponent("order").path
		run("sleep 0.1; echo 1 >> '\(path)'")
		run("echo 2 >> '\(path)'")
		run("echo 3 >> '\(path)'")
		let finished = await runMarker("order-done", timeout: 5)
		XCTAssertTrue(finished)
		XCTAssertEqual(try String(contentsOfFile: path, encoding: .utf8), "1\n2\n3\n")
	}

	private func run(_ command: String) {
		executor.execute(.shellCommand(command: command, inTerminal: false))
	}

	private func runMarker(_ name: String, timeout: TimeInterval) async -> Bool {
		run("touch '\(directory.appendingPathComponent(name).path)'")
		return await waitForMarker(name, timeout: timeout)
	}

	private func waitForMarker(_ name: String, timeout: TimeInterval) async -> Bool {
		let path = directory.appendingPathComponent(name).path
		return await waitForCondition(timeout: timeout) { FileManager.default.fileExists(atPath: path) }
	}
}
