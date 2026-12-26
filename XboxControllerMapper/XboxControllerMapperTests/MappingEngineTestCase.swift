import XCTest
import Combine
import CoreGraphics
import Carbon.HIToolbox
import SwiftUI
import AppKit
@testable import ControllerKeys

/// Waits for an observable asynchronous effect instead of assuming a fixed
/// dispatch delay. Clean CI runners can take longer while under build load.
func waitForCondition(
	timeout: TimeInterval = 3.0,
	_ condition: @escaping () -> Bool
) async -> Bool {
	let deadline = Date().addingTimeInterval(timeout)
	while Date() < deadline {
		if condition() { return true }
		try? await Task.sleep(nanoseconds: 10_000_000)
	}
	return condition()
}

/// Waits until input already on the controller and engine queues has been handled,
/// so a slow machine isn't read too early. Work goes controller -> input -> polling.
/// The short delay lets timers that are already due run first.
@MainActor
func drainInputQueues(_ controllerService: ControllerService?, _ mappingEngine: MappingEngine?) async {
	for queue in [controllerService?.controllerQueue, mappingEngine?.inputQueue, mappingEngine?.pollingQueue] {
		guard let queue else { continue }
		await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
			queue.asyncAfter(deadline: .now() + 0.002) { done.resume() }
		}
	}
}

/// Shared fixture for MappingEngine integration tests.
/// Split out of the original monolithic XboxControllerMapperTests.swift; the
/// concrete test classes (MappingEngineCoreTests, LayerTests, etc.) inherit
/// this setUp/tearDown and the `waitForTasks` helper.
class MappingEngineTestCase: XCTestCase {

    var controllerService: ControllerService!
    var profileManager: ProfileManager!
    var appMonitor: AppMonitor!
    var mockInputSimulator: MockInputSimulator!
    var mockMIDIService: MockMIDIService!
    var mappingEngine: MappingEngine!
	var testConfigDirectory: URL!
    
    override func setUp() async throws {
        testConfigDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("controllerkeys-tests-\(UUID().uuidString)", isDirectory: true)

        await MainActor.run {
            controllerService = ControllerService(enableHardwareMonitoring: false)
            // Reduce chord window for faster test execution (50ms should be safe)
            controllerService.chordWindow = 0.05
            profileManager = ProfileManager(configDirectoryOverride: testConfigDirectory)
            appMonitor = AppMonitor()
            mockInputSimulator = MockInputSimulator()
			mockMIDIService = MockMIDIService()

            mappingEngine = MappingEngine(
                controllerService: controllerService,
                profileManager: profileManager,
                appMonitor: appMonitor,
				inputSimulator: mockInputSimulator,
				midiService: mockMIDIService
            )

            mappingEngine.enable()
        }
    }

    override func tearDown() async throws {
        // Disable engine and clean up to prevent state leakage between tests
        await MainActor.run {
            mappingEngine?.disable()
        }
        // Wait for any pending async work to complete
        try? await Task.sleep(nanoseconds: 100_000_000) // 100ms
        await MainActor.run {
            mockInputSimulator?.releaseAllModifiers()
            controllerService?.onInputEvent = nil
            controllerService?.cleanup() // Clean up HID resources before deallocation
            // Reset PlayStation controller flags to prevent LED code from running
            UserDefaults.standard.removeObject(forKey: Config.lastControllerWasDualSenseKey)
            UserDefaults.standard.removeObject(forKey: Config.lastControllerWasDualShockKey)
            mappingEngine = nil
            controllerService = nil
            profileManager = nil
            appMonitor = nil
            mockInputSimulator = nil
			mockMIDIService = nil
        }
        // Extra delay to let deallocation complete
        try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
    }

    func waitForTasks(_ delay: TimeInterval = 0.4) async {
        await Task.yield()
        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        await drainInputQueues(controllerService, mappingEngine)
        await Task.yield()
    }
}
