import Foundation
import JavaScriptCore
import CoreGraphics
import AppKit

/// Thread-safe atomic boolean for timeout tracking between the timer (global queue) and
/// script execution (inputQueue). Replaces the previous UnsafeMutablePointer<Bool> which
/// had no synchronization and could leak on exceptions.
///
/// nonisolated: the project's default MainActor isolation gives classes an
/// isolated deinit, and the back-deploy shim intermittently crashes (bad free
/// in malloc) when the instance deallocates off-main — which this one does,
/// on inputQueue/global. Same failure signature as OuraGestureEventClassifier.
nonisolated private final class AtomicBool {
    private var _value: Bool
    private let lock = NSLock()

    init(_ value: Bool) {
        _value = value
    }

    var value: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock()
            _value = newValue
            lock.unlock()
        }
    }
}

/// JavaScriptCore's per-group execution time limit, declared in
/// JSContextRefPrivate.h rather than the public headers, so it is looked up at
/// runtime. Without it a script stuck in a loop never returns and wedges the
/// script queue; if the symbol is missing, scripts keep only the reported timeout.
nonisolated private enum JSExecutionTimeLimit {
	private typealias ShouldTerminate = @convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool
	private typealias SetLimit = @convention(c) (JSContextGroupRef?, Double, ShouldTerminate?, UnsafeMutableRawPointer?) -> Void

	private static let setLimit: SetLimit? = {
		// RTLD_DEFAULT, which Swift doesn't import.
		guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit") else {
			return nil
		}
		return unsafeBitCast(symbol, to: SetLimit.self)
	}()

	/// The exception message JavaScriptCore raises when it stops a script.
	static let terminationMessage = "JavaScript execution terminated."

	/// Every later entry into `context` from native code is stopped once its
	/// JavaScript has run for `seconds`. Time blocked in native calls such as
	/// delay() or shell() doesn't count. Returns false when the limit isn't available.
	@discardableResult
	static func apply(to context: JSContext, seconds: Double) -> Bool {
		guard let setLimit else { return false }
		setLimit(JSContextGetGroup(context.jsGlobalContextRef), seconds, nil, nil)
		return true
	}
}

/// JavaScript scripting engine that executes user-defined scripts triggered by controller input.
/// Uses JavaScriptCore (built into macOS) for lightweight, sandboxed script execution.
class ScriptEngine {
	let outputGate = ScriptOutputGate()
    private let context: JSContext
    private var scriptState: [UUID: [String: Any]] = [:]  // Per-script persistent state
    private let inputSimulator: InputSimulatorProtocol
    private let inputQueue: DispatchQueue
    private weak var controllerService: ControllerService?
    private weak var inputLogService: InputLogService?

    /// Dedicated serial queue for script execution — serializes JSContext access
    /// and isolates script blocking (delay/hold usleep) from callers' queues.
    private let scriptQueue = DispatchQueue(label: "com.controllerkeys.scriptexec", qos: .userInitiated)

    /// Whether this is a test execution (key presses are logged instead of executed)
    private var isTestMode = false
	private var stateGeneration = 0
    private var testLogs: [String] = []

    /// Hooks into the mapping engine's gyro activation state. Set by MappingEngine
    /// after construction; nil (e.g. the script-editor test engine) makes the
    /// gyro functions no-ops that return false.
    struct GyroControl {
        let toggle: () -> Bool
        let setActive: (Bool) -> Void
        let isActive: () -> Bool
    }
    var gyroControl: GyroControl?
	var toggleLayerHandler: (@Sendable (UUID, String) -> Bool)?

    /// Named key code mapping for pressKey()
    private static let namedKeys: [String: CGKeyCode] = [
        "space": 49, "return": 36, "enter": 36, "tab": 48, "escape": 53, "esc": 53,
        "delete": 51, "backspace": 51, "forwarddelete": 117,
        "up": 126, "down": 125, "left": 123, "right": 124,
        "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
        "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        "f13": 105, "f14": 107, "f15": 113,
        "volumeup": 72, "volumedown": 73, "mute": 74,
    ]

    private let terminationSeconds: Double

    init(inputSimulator: InputSimulatorProtocol, inputQueue: DispatchQueue,
         controllerService: ControllerService? = nil, inputLogService: InputLogService? = nil,
         terminationSeconds: Double = Config.scriptTerminationSeconds) {
        self.inputSimulator = inputSimulator
        self.inputQueue = inputQueue
        self.controllerService = controllerService
        self.inputLogService = inputLogService

        // JSContext() virtually never fails (only under extreme memory pressure).
        // Force-unwrap is appropriate here — there's no meaningful recovery path.
        self.context = JSContext()!
        self.terminationSeconds = terminationSeconds
        JSExecutionTimeLimit.apply(to: context, seconds: terminationSeconds)
    }

    // MARK: - Script Execution

	func execute(script: Script, trigger: ScriptTrigger, sourceProfileId: UUID? = nil) -> ScriptResult {
        // Run on dedicated script queue to serialize JSContext access
        var result: ScriptResult = .error("Script execution failed")
        scriptQueue.sync {
            self.isTestMode = false
			result = self.runScript(script: script, trigger: trigger, sourceProfileId: sourceProfileId)
        }
        return result
    }

    /// Execute in test mode - key presses are logged instead of executed
    func executeTest(script: Script, trigger: ScriptTrigger) -> (ScriptResult, [String]) {
        var result: ScriptResult = .error("Script execution failed")
        var logs: [String] = []
        scriptQueue.sync {
            self.isTestMode = true
            self.testLogs = []
            result = self.runScript(script: script, trigger: trigger)
            logs = self.testLogs
            self.isTestMode = false
            self.testLogs = []
        }
        return (result, logs)
    }

    /// Clear all script state (called on profile switch)
    /// Routed through scriptQueue to avoid racing with concurrent script execution.
    func clearState() {
        scriptQueue.async {
			self.stateGeneration &+= 1
            self.scriptState.removeAll()
        }
    }

    /// Remove persisted state for a specific script (call when a script is deleted)
    /// Routed through scriptQueue to avoid racing with concurrent script execution.
    func removeState(for scriptId: UUID) {
        scriptQueue.async {
            self.scriptState.removeValue(forKey: scriptId)
        }
    }

    // MARK: - Internal Execution

	private func runScript(script: Script, trigger: ScriptTrigger, sourceProfileId: UUID? = nil) -> ScriptResult {
        // Set up trigger context
        var triggerObj: [String: Any] = [
            "button": trigger.button.rawValue,
            "pressType": trigger.pressType.rawValue,
        ]
        if let holdDuration = trigger.holdDuration {
            triggerObj["holdDuration"] = holdDuration
        }
        context.setObject(triggerObj, forKeyedSubscript: "trigger" as NSString)

        // Per-script state namespace, passed to the script as its `state`
        // parameter so async callbacks keep the namespace of the script that
        // created them.
        let stateObject = makeStateObject(for: script.id)

        // Track exceptions captured by the exceptionHandler (which consumes them,
        // so context.exception is always nil when a custom handler is installed).
        var capturedExceptionMessage: String?
        context.exceptionHandler = { [weak self] _, exception in
            let msg = exception?.toString() ?? "Unknown error"
            capturedExceptionMessage = msg
            self?.logMessage("[JS Exception] \(msg)")
        }
        defer {
            context.exceptionHandler = nil
            context.exception = nil
        }

        // Set timeout flag - timer fires on global queue so it can set the flag
        // while the script blocks scriptQueue. Uses AtomicBool for thread-safe access
        // without manual pointer management (no leak risk on exceptions).
        let timedOut = AtomicBool(false)
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
        timer.schedule(deadline: .now() + .milliseconds(Int(Config.scriptExecutionTimeoutMs)))
        timer.setEventHandler {
            timedOut.value = true
        }
        timer.resume()
        defer {
            timer.cancel()
        }

        // Re-install APIs before each execution to prevent persistent overrides from prior scripts
        installAPI()

		// Like state, the hook belongs to this invocation. An async callback
		// must never inherit the profile or output generation of a later script.
		let generation = outputGate.currentGeneration
		let sourceGeneration = stateGeneration
		let toggleLayer: @convention(block) (JSValue?) -> Bool = { [weak self] value in
			guard let self, let value, value.isString, let target = value.toString(), !target.isEmpty else { return false }
			if self.isTestMode {
				self.testLogs.append("[toggleLayer] " + target)
				return false
			}
			guard let sourceProfileId, self.outputGate.permits(generation),
			      self.stateGeneration == sourceGeneration else { return false }
			return self.toggleLayerHandler?(sourceProfileId, target) ?? false
		}

		// Put the hook in an outer scope so existing scripts can still
		// declare a local variable named toggleLayer.
		if let factory = context.evaluateScript("(function(toggleLayer) { return function(state, trigger) {\n\(script.source)\n}; })"),
		   !factory.isUndefined,
		   let function = factory.call(withArguments: [unsafeBitCast(toggleLayer, to: AnyObject.self)]),
		   !function.isUndefined {
			function.call(withArguments: [stateObject as Any, triggerObj])
        }

        let didTimeout = timedOut.value

        // JavaScriptCore reports its time-limit stop as an exception.
        if capturedExceptionMessage == JSExecutionTimeLimit.terminationMessage {
            logMessage("[Script Timeout] \(script.name): stopped after \(terminationSeconds)s")
            return .error("Script stopped: still running after \(Int(terminationSeconds))s")
        }

        // Check for errors (captured by the exceptionHandler above)
        if let errorMessage = capturedExceptionMessage {
            logMessage("[Script Error] \(script.name): \(errorMessage)")
            return .error(errorMessage)
        }

        if didTimeout {
            logMessage("[Script Timeout] \(script.name): exceeded \(Config.scriptExecutionTimeoutMs)ms")
            return .error("Script timed out (\(Config.scriptExecutionTimeoutMs)ms limit)")
        }

        return .success(hintOverride: nil)
    }

    // MARK: - API Installation

    private func installAPI() {
        installInputAPI()
        installAppAPI()
        installSystemAPI()
        installFeedbackAPI()
        installLoggingAPI()
        // Note: exceptionHandler is set per-execution in runScript() so we can
        // capture exceptions and return them as ScriptResult.error values.
    }

    // MARK: - Input Simulation API

    private func installInputAPI() {
		let generation = outputGate.currentGeneration
        // press(keyCode) or press(keyCode, {modifiers})
        let press: @convention(block) (Int, JSValue?) -> Void = { [weak self] keyCode, modifiersVal in
			guard let self, self.isTestMode || self.outputGate.permits(generation) else { return }
            let flags = self.parseModifiers(modifiersVal)
            if self.isTestMode {
                self.testLogs.append("[press] keyCode=\(keyCode) modifiers=\(self.modifierString(flags))")
            } else {
                self.inputSimulator.pressKey(CGKeyCode(keyCode), modifiers: flags)
            }
        }
        context.setObject(press, forKeyedSubscript: "press" as NSString)

        // hold(keyCode, duration) or hold(keyCode, duration, {modifiers})
        let hold: @convention(block) (Int, Double, JSValue?) -> Void = { [weak self] keyCode, duration, modifiersVal in
			guard let self, self.isTestMode || self.outputGate.permits(generation) else { return }
            let flags = self.parseModifiers(modifiersVal)
            if self.isTestMode {
                self.testLogs.append("[hold] keyCode=\(keyCode) duration=\(duration)s modifiers=\(self.modifierString(flags))")
            } else {
                self.inputSimulator.keyDown(CGKeyCode(keyCode), modifiers: flags)
                // Clamp to [0, 2s]: lower bound stops a negative `duration`
                // from a script crashing the unsigned conversion.
                let durationUs = useconds_t(max(0, min(duration, 2.0)) * 1_000_000)
                usleep(durationUs)
                self.inputSimulator.keyUp(CGKeyCode(keyCode))
            }
        }
        context.setObject(hold, forKeyedSubscript: "hold" as NSString)

        // click() or click("right") or click("middle")
        let click: @convention(block) (JSValue?) -> Void = { [weak self] typeVal in
			guard let self, self.isTestMode || self.outputGate.permits(generation) else { return }
            let clickType = typeVal?.toString() ?? "left"
            let keyCode: CGKeyCode
            switch clickType {
            case "right": keyCode = KeyCodeMapping.mouseRightClick
            case "middle": keyCode = KeyCodeMapping.mouseMiddleClick
            default: keyCode = KeyCodeMapping.mouseLeftClick
            }
            if self.isTestMode {
                self.testLogs.append("[click] \(clickType)")
            } else {
                self.inputSimulator.pressKey(keyCode, modifiers: [])
            }
        }
        context.setObject(click, forKeyedSubscript: "click" as NSString)

        // type("text") - character-by-character typing via CGEvent unicode
        let typeText: @convention(block) (String) -> Void = { [weak self] text in
			guard let self, self.isTestMode || self.outputGate.permits(generation) else { return }
            if self.isTestMode {
                self.testLogs.append("[type] \"\(text)\"")
            } else {
                for char in text {
					guard self.outputGate.permits(generation) else { break }
                    var chars = Array(String(char).utf16)
                    let length = chars.count
                    if let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) {
                        event.keyboardSetUnicodeString(stringLength: length, unicodeString: &chars)
                        event.flags = []
                        event.post(tap: .cghidEventTap)
                    }
                    usleep(Config.keyPressDuration)
                    if let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) {
                        event.keyboardSetUnicodeString(stringLength: length, unicodeString: &chars)
                        event.flags = []
                        event.post(tap: .cghidEventTap)
                    }
                    usleep(Config.typingDelay)
                }
            }
        }
        context.setObject(typeText, forKeyedSubscript: "type" as NSString)

        // paste("text") - via clipboard
        let paste: @convention(block) (String) -> Void = { [weak self] text in
			guard let self, self.isTestMode || self.outputGate.permits(generation) else { return }
            if self.isTestMode {
                self.testLogs.append("[paste] \"\(text)\"")
            } else {
                ClipboardRestoreSession.shared.paste(text) {
                    self.inputSimulator.pressKey(9, modifiers: .maskCommand)
                }
            }
        }
        context.setObject(paste, forKeyedSubscript: "paste" as NSString)

        // pressKey("space"), pressKey("return"), etc.
        let pressKey: @convention(block) (String, JSValue?) -> Void = { [weak self] name, modifiersVal in
			guard let self, self.isTestMode || self.outputGate.permits(generation) else { return }
            guard let keyCode = ScriptEngine.namedKeys[name.lowercased()] else {
                self.logMessage("[Script Warning] Unknown key name: \(name)")
                return
            }
            let flags = self.parseModifiers(modifiersVal)
            if self.isTestMode {
                self.testLogs.append("[pressKey] \"\(name)\" modifiers=\(self.modifierString(flags))")
            } else {
                self.inputSimulator.pressKey(keyCode, modifiers: flags)
            }
        }
        context.setObject(pressKey, forKeyedSubscript: "pressKey" as NSString)
    }

    // MARK: - Application Context API

    private func installAppAPI() {
        // app object with name, bundleId, and is() method
        let appObj = JSValue(newObjectIn: context)!

        // app.name and app.bundleId are computed via getters
        let getName: @convention(block) () -> String = {
            if let app = NSWorkspace.shared.frontmostApplication {
                return app.localizedName ?? ""
            }
            return ""
        }

        let getBundleId: @convention(block) () -> String = {
            if let app = NSWorkspace.shared.frontmostApplication {
                return app.bundleIdentifier ?? ""
            }
            return ""
        }

        // Use defineProperty for getters
        context.evaluateScript("""
        Object.defineProperty(this, '_appGetName', { value: function() { return ''; }, writable: true, configurable: true });
        Object.defineProperty(this, '_appGetBundleId', { value: function() { return ''; }, writable: true, configurable: true });
        """)
        context.setObject(getName, forKeyedSubscript: "_appGetName" as NSString)
        context.setObject(getBundleId, forKeyedSubscript: "_appGetBundleId" as NSString)

        context.evaluateScript("""
        var app = {
            get name() { return _appGetName(); },
            get bundleId() { return _appGetBundleId(); },
            is: function(bid) { return _appGetBundleId() === bid; }
        };
        """)
    }

    // MARK: - System Integration API

    private func installSystemAPI() {
        // clipboard.get() / clipboard.set()
        context.evaluateScript("""
        var clipboard = {
            get: function() { return _clipboardGet(); },
            set: function(text) { _clipboardSet(text); }
        };
        """)

        let clipGet: @convention(block) () -> String = {
            NSPasteboard.general.string(forType: .string) ?? ""
        }
        context.setObject(clipGet, forKeyedSubscript: "_clipboardGet" as NSString)

        let clipSet: @convention(block) (String) -> Void = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        context.setObject(clipSet, forKeyedSubscript: "_clipboardSet" as NSString)

        // shell("command") - synchronous, returns stdout+stderr
        let shell: @convention(block) (String) -> String = { [weak self] command in
            guard let self else { return "" }
            if self.isTestMode {
                self.testLogs.append("[shell] \"\(command)\"")
                return "(test mode - shell not executed)"
            }

            // Skip empty commands; no other pre-execution screening (a shell
            // pattern blocklist is trivially bypassable — see
            // SystemCommandExecutor.executeSilently for the same rationale).
            guard !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.logMessage("[Script Shell] Skipping empty command")
                return ""
            }

            // Log all shell command executions for auditability
            self.logMessage("[Script Shell] Executing: \(command)")

            let process = Process()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", command]
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            do {
                try process.run()

                // Read pipe data concurrently on background threads to avoid deadlock.
                // If the process writes >64KB to a pipe, readDataToEndOfFile() will block
                // until the pipe buffer is drained. Reading before waitUntilExit() prevents
                // a deadlock where the process blocks writing and we block waiting for exit.
                var stdoutData = Data()
                var stderrData = Data()
                let readGroup = DispatchGroup()

                readGroup.enter()
                DispatchQueue.global().async {
                    stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    readGroup.leave()
                }
                readGroup.enter()
                DispatchQueue.global().async {
                    stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    readGroup.leave()
                }

                // Timeout: wait for reads + process exit
                let timeoutResult = readGroup.wait(timeout: .now() + .seconds(Int(Config.shellCommandTimeoutSeconds)))
                if timeoutResult == .timedOut {
                    process.terminate()
                    self.logMessage("[Script Shell] Timed out: \(command)")
                    return "(shell command timed out)"
                }

                process.waitUntilExit()

                // Combine stdout and stderr (stdout first, stderr appended)
                var combinedData = stdoutData
                if !stderrData.isEmpty {
                    combinedData.append(stderrData)
                }

                let output = String(data: combinedData.prefix(10240), encoding: .utf8) ?? "" // 10KB limit
                let exitCode = process.terminationStatus
                if exitCode != 0 {
                    self.logMessage("[Script Shell] Exit code \(exitCode): \(command)")
                }
                return output.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                self.logMessage("[Script Shell] Failed to launch: \(command) - \(error.localizedDescription)")
                return ""
            }
        }
        context.setObject(shell, forKeyedSubscript: "shell" as NSString)

        // shellAsync("command", callback?) - runs in background, doesn't block controller input
        let generation = outputGate.currentGeneration
		let stateGeneration = self.stateGeneration
        let shellAsync: @convention(block) (String, JSValue?) -> Void = { [weak self] command, callback in
            guard let self else { return }
            if self.isTestMode {
                self.testLogs.append("[shellAsync] \"\(command)\"")
                return
            }

            guard !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.logMessage("[Script ShellAsync] Skipping empty command")
                return
            }

            DispatchQueue.global().async { [weak self] in
                let process = Process()
                let pipe = Pipe()
                process.executableURL = URL(fileURLWithPath: "/bin/sh")
                process.arguments = ["-c", command]
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice

                do {
                    try process.run()

                    // Read pipe data BEFORE waitUntilExit to avoid deadlock when
                    // process output exceeds the pipe buffer size (~64KB).
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()

                    let output = String(data: data.prefix(10240), encoding: .utf8) ?? ""
                    let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)

					self?.runShellAsyncCallback(callback, output: trimmed, generation: generation, stateGeneration: stateGeneration)
                } catch {
					self?.runShellAsyncCallback(callback, output: "", generation: generation, stateGeneration: stateGeneration)
                }
            }
        }
        context.setObject(shellAsync, forKeyedSubscript: "shellAsync" as NSString)

        // openURL("https://...")
        let openURL: @convention(block) (String) -> Void = { [weak self] urlString in
            guard let url = URL(string: urlString),
                  let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme) else {
                NSLog("[ScriptEngine] openURL blocked non-http(s) scheme: %@", urlString)
                return
            }
            if self?.isTestMode == true {
                self?.testLogs.append("[openURL] \"\(urlString)\"")
                return
            }
            DispatchQueue.main.async {
                NSWorkspace.shared.open(url)
            }
        }
        context.setObject(openURL, forKeyedSubscript: "openURL" as NSString)

        // openApp("com.apple.Safari")
        let openApp: @convention(block) (String) -> Void = { [weak self] bundleId in
            if self?.isTestMode == true {
                self?.testLogs.append("[openApp] \"\(bundleId)\"")
                return
            }
            DispatchQueue.main.async {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        }
        context.setObject(openApp, forKeyedSubscript: "openApp" as NSString)

        // expand("{date} {time} - {app}") - variable expansion
        let expand: @convention(block) (String) -> String = { text in
            VariableExpander.expand(text)
        }
        context.setObject(expand, forKeyedSubscript: "expand" as NSString)

        // delay(seconds)
        let delay: @convention(block) (Double) -> Void = { [weak self] seconds in
            if self?.isTestMode == true {
                self?.testLogs.append("[delay] \(seconds)s")
                return
            }
            let clamped = min(max(seconds, 0), 2.0) // Max 2 seconds
            usleep(useconds_t(clamped * 1_000_000))
        }
        context.setObject(delay, forKeyedSubscript: "delay" as NSString)

        // screenshotWindow() - capture focused window to clipboard (returns true/false)
        // screenshotWindow("~/Desktop/shot.png") - capture focused window to file
        let screenshotWindow: @convention(block) (JSValue?) -> Bool = { [weak self] pathVal in
            guard let self else { return false }
            if self.isTestMode {
                let dest = (pathVal != nil && !pathVal!.isUndefined && !pathVal!.isNull)
                    ? (pathVal!.toString() ?? "clipboard") : "clipboard"
                self.testLogs.append("[screenshotWindow] destination=\(dest)")
                return true
            }

            // Check screen recording permission
            if !CGPreflightScreenCaptureAccess() {
                self.logMessage("[Script] screenshotWindow: Screen Recording permission required")
                CGRequestScreenCaptureAccess()
                return false
            }

            // Get frontmost window CGWindowID
            guard let frontApp = NSWorkspace.shared.frontmostApplication else {
                self.logMessage("[Script] screenshotWindow: No frontmost application")
                return false
            }
            guard let windowList = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
            ) as? [[String: Any]] else {
                self.logMessage("[Script] screenshotWindow: Could not get window list")
                return false
            }

            let pid = frontApp.processIdentifier
            var windowID: CGWindowID = 0
            for info in windowList {
                guard let ownerPID = info[kCGWindowOwnerPID as String] as? Int32,
                      let layer = info[kCGWindowLayer as String] as? Int,
                      ownerPID == pid, layer == 0,
                      let wid = info[kCGWindowNumber as String] as? Int else { continue }
                windowID = CGWindowID(wid)
                break
            }
            guard windowID != 0 else {
                self.logMessage("[Script] screenshotWindow: No focused window found")
                return false
            }

            // Capture window image
            guard let image = CGWindowListCreateImage(
                .null, .optionIncludingWindow, windowID, .bestResolution
            ) else {
                self.logMessage("[Script] screenshotWindow: Capture failed (Screen Recording permission may be needed)")
                return false
            }

            // Determine destination
            let hasPath = pathVal != nil && !pathVal!.isUndefined && !pathVal!.isNull
            if let path = hasPath ? pathVal!.toString() : nil, !path.isEmpty {
                // Save to file
                var resolvedPath = path
                if resolvedPath.hasPrefix("~/") {
                    resolvedPath = NSString(string: resolvedPath).expandingTildeInPath
                }
                let bitmap = NSBitmapImageRep(cgImage: image)
                guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
                    self.logMessage("[Script] screenshotWindow: Failed to create PNG data")
                    return false
                }
                do {
                    // .atomic so a partial write (e.g., script terminated
                    // mid-flush) can't leave a half-written PNG that crashes
                    // a downstream NSImage(contentsOfFile:) reader.
                    try AtomicFileWriter.write(pngData, to: URL(fileURLWithPath: resolvedPath))
                    return true
                } catch {
                    self.logMessage("[Script] screenshotWindow: \(error.localizedDescription)")
                    return false
                }
            } else {
                // Copy to clipboard
                let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([nsImage])
                return true
            }
        }
        context.setObject(screenshotWindow, forKeyedSubscript: "screenshotWindow" as NSString)
    }

    // MARK: - Feedback API

    private func installFeedbackAPI() {
        // haptic() or haptic("light") or haptic("heavy")
        let haptic: @convention(block) (JSValue?) -> Void = { [weak self] intensityVal in
            guard let self else { return }
            if self.isTestMode {
                self.testLogs.append("[haptic] \(intensityVal?.toString() ?? "default")")
                return
            }
            let intensityStr = intensityVal?.toString() ?? "default"
            let intensity: Float
            let sharpness: Float
            switch intensityStr {
            case "light":
                intensity = 0.15
                sharpness = 0.8
            case "heavy":
                intensity = 0.6
                sharpness = 0.3
            default:
                intensity = 0.3
                sharpness = 0.6
            }
            self.controllerService?.playHaptic(intensity: intensity, sharpness: sharpness, duration: 0.08)
        }
        context.setObject(haptic, forKeyedSubscript: "haptic" as NSString)

        // notify("message") - floating HUD text
        let notify: @convention(block) (String) -> Void = { [weak self] message in
            if self?.isTestMode == true {
                self?.testLogs.append("[notify] \"\(message)\"")
                return
            }
            DispatchQueue.main.async {
                ActionFeedbackIndicator.shared.show(action: message, type: .singlePress)
            }
        }
        context.setObject(notify, forKeyedSubscript: "notify" as NSString)

        // gyroToggle() -> Bool — flip the gyro toggle latch; returns the new latch state
        let gyroToggleFn: @convention(block) () -> Bool = { [weak self] in
            guard let self else { return false }
            if self.isTestMode {
                self.testLogs.append("[gyroToggle]")
                return false
            }
            return self.gyroControl?.toggle() ?? false
        }
        context.setObject(gyroToggleFn, forKeyedSubscript: "gyroToggle" as NSString)

        // gyroSetActive(bool) — set the gyro toggle latch directly
        let gyroSetActiveFn: @convention(block) (Bool) -> Void = { [weak self] on in
            guard let self else { return }
            if self.isTestMode {
                self.testLogs.append("[gyroSetActive] \(on)")
                return
            }
            self.gyroControl?.setActive(on)
        }
        context.setObject(gyroSetActiveFn, forKeyedSubscript: "gyroSetActive" as NSString)

        // gyroIsActive() -> Bool — whether gyro aiming is driving the mouse right now
        let gyroIsActiveFn: @convention(block) () -> Bool = { [weak self] in
            guard let self else { return false }
            if self.isTestMode {
                self.testLogs.append("[gyroIsActive]")
                return false
            }
            return self.gyroControl?.isActive() ?? false
        }
        context.setObject(gyroIsActiveFn, forKeyedSubscript: "gyroIsActive" as NSString)
    }

    // MARK: - Logging API

    private func installLoggingAPI() {
        let log: @convention(block) (JSValue) -> Void = { [weak self] value in
            let message = value.toString() ?? ""
            self?.logMessage("[Script] \(message)")
            if self?.isTestMode == true {
                self?.testLogs.append(message)
            }
        }
        context.setObject(log, forKeyedSubscript: "log" as NSString)
    }

    /// Runs a `shellAsync` callback on the script queue, like every other
    /// JSContext access, and only while output is still on the gate generation
    /// its script ran under; `press()` alone resolves to the newest generation.
	private func runShellAsyncCallback(_ callback: JSValue?, output: String, generation: Int, stateGeneration: Int) {
        scriptQueue.async { [weak self] in
			guard let self, self.outputGate.permits(generation), self.stateGeneration == stateGeneration,
				let callback, !callback.isUndefined, !callback.isNull else { return }
            callback.call(withArguments: [output])
        }
    }

    // MARK: - Per-Script State

    private func makeStateObject(for scriptId: UUID) -> JSValue? {
        // Initialize state storage if needed
        if scriptState[scriptId] == nil {
            scriptState[scriptId] = [:]
        }

        // Install state functions that reference this script's namespace
        let stateGet: @convention(block) (String) -> Any? = { [weak self] key in
            return self?.scriptState[scriptId]?[key]
        }

        let stateSet: @convention(block) (String, Any) -> Void = { [weak self] key, value in
            self?.scriptState[scriptId]?[key] = value
        }

        let stateToggle: @convention(block) (String) -> Bool = { [weak self] key in
            let current = self?.scriptState[scriptId]?[key] as? Bool ?? false
            let newValue = !current
            self?.scriptState[scriptId]?[key] = newValue
            return newValue
        }

        // The wrappers close over this script's native functions, not globals
        // that the next script would replace.
        let makeState = context.evaluateScript("""
        (function(get, set, toggle) {
            return {
                get: function(key) { return get(key); },
                set: function(key, value) { set(key, value); },
                toggle: function(key) { return toggle(key); }
            };
        })
        """)
        return makeState?.call(withArguments: [
            unsafeBitCast(stateGet, to: AnyObject.self),
            unsafeBitCast(stateSet, to: AnyObject.self),
            unsafeBitCast(stateToggle, to: AnyObject.self),
        ])
    }

    // MARK: - Helpers

    private func parseModifiers(_ jsValue: JSValue?) -> CGEventFlags {
        guard let val = jsValue, !val.isUndefined, !val.isNull else { return [] }
        var flags: CGEventFlags = []
        if val.objectForKeyedSubscript("command")?.toBool() == true { flags.insert(.maskCommand) }
        if val.objectForKeyedSubscript("option")?.toBool() == true { flags.insert(.maskAlternate) }
        if val.objectForKeyedSubscript("shift")?.toBool() == true { flags.insert(.maskShift) }
        if val.objectForKeyedSubscript("control")?.toBool() == true { flags.insert(.maskControl) }
        return flags
    }

    private func modifierString(_ flags: CGEventFlags) -> String {
        var parts: [String] = []
        if flags.contains(.maskCommand) { parts.append("Cmd") }
        if flags.contains(.maskAlternate) { parts.append("Opt") }
        if flags.contains(.maskShift) { parts.append("Shift") }
        if flags.contains(.maskControl) { parts.append("Ctrl") }
        return parts.isEmpty ? "none" : parts.joined(separator: "+")
    }

    private func logMessage(_ message: String) {
        NSLog("%@", message)
        if let logService = inputLogService {
            DispatchQueue.main.async {
                logService.log(buttons: [], type: .singlePress, action: message)
            }
        }
    }
}
