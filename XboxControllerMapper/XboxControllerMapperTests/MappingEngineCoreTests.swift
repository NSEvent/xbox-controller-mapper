import XCTest
import Combine
import CoreGraphics
import Carbon.HIToolbox
import SwiftUI
import AppKit
@testable import ControllerKeys

/// Core MappingEngine behavior: modifier holds, chords vs individual presses, long hold, quick taps, and engine enable/disable basics.
/// Split from the original XboxControllerMapperTests.swift monolith.
final class MappingEngineCoreTests: MappingEngineTestCase {

    func testModifierCombinationMapping() async throws {
        await MainActor.run {
            let lbMapping = KeyMapping.holdModifier(.command)
            let aMapping = KeyMapping(keyCode: 1)
            profileManager.setActiveProfile(Profile(name: "Test", buttonMappings: [.leftBumper: lbMapping, .a: aMapping]))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks()

        await MainActor.run {
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskCommand), "Command modifier should be held")
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()
        
        await MainActor.run {
            // MappingExecutor.executeAction() calls pressKey directly, not executeMapping
            XCTAssertTrue(mockInputSimulator.events.contains { event in
                if case .pressKey(let code, _) = event { return code == 1 }
                return false
            }, "Expected pressKey with keyCode 1")
        }
    }

    func testSimultaneousPressWithNoChordMapping() async throws {
        await MainActor.run {
            let lbMapping = KeyMapping.holdModifier(.command)
            let aMapping = KeyMapping(keyCode: 1)
            profileManager.setActiveProfile(Profile(name: "Test", buttonMappings: [.leftBumper: lbMapping, .a: aMapping]))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
            controllerService.buttonPressed(.a)
        }
        await waitForTasks(0.3)
        
        await MainActor.run {
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskCommand), "LB should be held after fallback")
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()
        
        await MainActor.run {
            // MappingExecutor.executeAction() calls pressKey directly
            XCTAssertTrue(mockInputSimulator.events.contains { event in
                if case .pressKey(let code, _) = event { return code == 1 }
                return false
            }, "Expected pressKey with keyCode 1")
        }
    }

	@MainActor
	func testDoubleTapWithHeldModifier() async throws {
		var action = KeyMapping(keyCode: 1)
		action.doubleTapMapping = DoubleTapMapping(keyCode: 2, threshold: 0.2)
		let profile = Profile(name: "DT", buttonMappings: [.leftBumper: .holdModifier(.command), .a: action])
		profileManager.setActiveProfile(profile)
		let ready = await waitForCondition {
			self.mappingEngine.state.lock.withLock { self.mappingEngine.state.activeProfile?.id == profile.id }
		}
		XCTAssertTrue(ready, "Double-tap profile did not settle")
		controllerService.emitInputEvent(.buttonPressed(.leftBumper))
		defer { controllerService.emitInputEvent(.buttonReleased(.leftBumper, holdDuration: 0.5)) }
		let held = await waitForCondition { self.mockInputSimulator.heldModifiers.contains(.maskCommand) }
		XCTAssertTrue(held, "Command should be held before the taps")

		// Enqueue both taps together. A suspended test task can overshoot the
		// 200 ms double-tap window even when it only requests a 100 ms sleep.
		for _ in 0..<2 {
			controllerService.emitInputEvent(.buttonPressed(.a))
			controllerService.emitInputEvent(.buttonReleased(.a, holdDuration: 0.05))
		}
		let fired = await waitForCondition {
			self.mockInputSimulator.events.contains { event in
				if case .pressKey(let code, _) = event { return code == 2 }
				return false
			}
		}
		XCTAssertTrue(fired, "Double tap should execute")
		// Wait past the single-tap deadline and check actual key output.
		await waitForTasks(0.3)
		let keys = mockInputSimulator.events.compactMap { event -> CGKeyCode? in
			if case .pressKey(let code, _) = event, code == 1 || code == 2 { return code }
			return nil
		}
		XCTAssertEqual(keys, [2], "Only the double-tap action should execute, once")
	}

    func testChordMappingPrecedence() async throws {
        await MainActor.run {
            let chordMapping = ChordMapping(buttons: [.a, .b], keyCode: 3)
            profileManager.setActiveProfile(Profile(name: "Chord", buttonMappings: [.a: .key(1), .b: .key(2)], chordMappings: [chordMapping]))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            controllerService.emitInputEvent(.chordDetected([.a, .b]))
        }
        await waitForTasks()
        
        await MainActor.run {
            XCTAssertTrue(mockInputSimulator.events.contains { event in
                if case .pressKey(let code, _) = event { return code == 3 }
                return false
            })
		}
	}

	func testChordCanToggleBetweenProfiles() async throws {
		let gamingId = UUID()
		let desktopId = UUID()

		await MainActor.run {
			let gaming = Profile(
				id: gamingId,
				name: "Gaming",
				isDefault: true,
				chordMappings: [
					ChordMapping(
						buttons: [.view, .menu],
						systemCommand: .switchProfile(profileId: desktopId, profileName: "Desktop")
					)
				]
			)
			let desktop = Profile(
				id: desktopId,
				name: "Desktop",
				chordMappings: [
					ChordMapping(
						buttons: [.view, .menu],
						systemCommand: .switchProfile(profileId: gamingId, profileName: "Gaming")
					)
				]
			)

			profileManager.profiles = [gaming, desktop]
			profileManager.setActiveProfile(gaming)
		}

		try? await Task.sleep(nanoseconds: 10_000_000)

		await MainActor.run {
			controllerService.emitInputEvent(.chordDetected([.view, .menu]))
		}
		await waitForTasks()

		await MainActor.run {
			XCTAssertEqual(profileManager.activeProfileId, desktopId)
			controllerService.emitInputEvent(.chordDetected([.view, .menu]))
		}
		await waitForTasks()

		await MainActor.run {
			XCTAssertEqual(profileManager.activeProfileId, gamingId)
        }
    }

	func testChordCanToggleLastUsedProfile() async throws {
		let gamingId = UUID()
		let desktopId = UUID()

		await MainActor.run {
			let toggleChord = ChordMapping(
				buttons: [.leftThumbstick, .rightThumbstick],
				systemCommand: .navigateProfile(.lastUsed)
			)
			let gaming = Profile(id: gamingId, name: "Gaming", isDefault: true, chordMappings: [toggleChord])
			let desktop = Profile(id: desktopId, name: "Desktop", chordMappings: [toggleChord])
			profileManager.profiles = [desktop, gaming]
			profileManager.setActiveProfile(desktop)
			profileManager.setActiveProfile(gaming)
			profileManager.flushPendingSaves()

			mappingEngine.disable()
			mappingEngine = nil
			profileManager = ProfileManager(configDirectoryOverride: testConfigDirectory)
			mappingEngine = MappingEngine(
				controllerService: controllerService,
				profileManager: profileManager,
				appMonitor: appMonitor,
				inputSimulator: mockInputSimulator,
				midiService: mockMIDIService
			)
			mappingEngine.enable()
			XCTAssertEqual(profileManager.activeProfileId, gamingId)
			XCTAssertEqual(profileManager.lastActiveProfileId, desktopId)
		}

		try? await Task.sleep(nanoseconds: 10_000_000)

		await MainActor.run {
			controllerService.emitInputEvent(.chordDetected([.leftThumbstick, .rightThumbstick]))
		}
		await waitForTasks()
		await MainActor.run {
			XCTAssertEqual(profileManager.activeProfileId, desktopId)
			controllerService.emitInputEvent(.chordDetected([.leftThumbstick, .rightThumbstick]))
		}
		await waitForTasks()
		await MainActor.run {
			XCTAssertEqual(profileManager.activeProfileId, gamingId)
		}
	}
    
    func testLongHold() async throws {
        await MainActor.run {
            var aMapping = KeyMapping(keyCode: 1)
            aMapping.longHoldMapping = LongHoldMapping(keyCode: 2, threshold: 0.1)
            profileManager.setActiveProfile(Profile(name: "Hold", buttonMappings: [.a: aMapping]))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            controllerService.buttonPressed(.a)
        }
        let held = await waitForCondition {
            self.mockInputSimulator.events.contains { event in
                if case .pressKey(let code, _) = event { return code == 2 }
                return false
            }
        }
        XCTAssertTrue(held)

        await MainActor.run {
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()
        
        await MainActor.run {
            XCTAssertFalse(mockInputSimulator.events.contains { event in
                if case .executeMapping(let mapping) = event { return mapping.keyCode == 1 }
                return false
            })
        }
    }
    
    func testEngineDisablingReleasesModifiers() async throws {
        await MainActor.run {
            profileManager.setActiveProfile(Profile(name: "T", buttonMappings: [.leftBumper: .holdModifier(.command)]))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            controllerService.emitInputEvent(.buttonPressed(.leftBumper))
        }
        await waitForTasks()
        
        await MainActor.run {
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskCommand))
            mappingEngine.disable()
        }
        await waitForTasks()
        
        await MainActor.run {
            XCTAssertFalse(mockInputSimulator.heldModifiers.contains(.maskCommand))
        }
    }
    
    func testOverlappingModifierHoldBug() async throws {
        await MainActor.run {
            let lbMapping = KeyMapping.holdModifier(.command)
            let rbMapping = KeyMapping.holdModifier(ModifierFlags(command: true, shift: true))
            profileManager.setActiveProfile(Profile(name: "O", buttonMappings: [.leftBumper: lbMapping, .rightBumper: rbMapping]))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks()
        
        await MainActor.run {
            controllerService.buttonPressed(.rightBumper)
        }
        await waitForTasks()
        
        await MainActor.run {
            controllerService.buttonReleased(.leftBumper)
        }
        await waitForTasks()
        
        await MainActor.run {
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskCommand), "Command should still be held by RB")
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskShift), "Shift should still be held by RB")
        }
    }
    
    func testQuickTapLostBug() async throws {
        await MainActor.run {
            profileManager.setActiveProfile(Profile(name: "Q", buttonMappings: [.leftBumper: .holdModifier(.command)]))
            controllerService.chordWindow = 0.2
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks(0.05)
        await MainActor.run {
            controllerService.buttonReleased(.leftBumper)
        }
        await waitForTasks(0.3)
        
        await MainActor.run {
            XCTAssertTrue(mockInputSimulator.events.contains { event in
                if case .startHoldMapping = event { return true }
                return false
            }, "Quick tap should not be lost")
        }
    }
    
    func testHyperKeyWithArrow() async throws {
        await MainActor.run {
            // Setup: LB -> Hold Cmd + Opt + Ctrl (Hyper Key)
            let hyperMapping = KeyMapping.holdModifier(ModifierFlags(command: true, option: true, control: true))

            // Setup: DpadUp -> Up Arrow
            let upMapping = KeyMapping.key(KeyCodeMapping.upArrow)

            profileManager.setActiveProfile(Profile(
                name: "Hyper",
                buttonMappings: [
                    .leftBumper: hyperMapping,
                    .dpadUp: upMapping
                ]
            ))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            // 1. Press LB (Hyper)
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks()
        
        await MainActor.run {
            // Verify Hyper modifiers are held
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains([.maskCommand, .maskAlternate, .maskControl]))
            
            // 2. Press DpadUp
            controllerService.buttonPressed(.dpadUp)
        }
        await waitForTasks()
        
        await MainActor.run {
            // 3. Release DpadUp (Trigger)
            controllerService.buttonReleased(.dpadUp)
        }
        await waitForTasks()
        
        await MainActor.run {
            // Verify: Up Arrow was executed (MappingExecutor calls pressKey directly)
            XCTAssertTrue(mockInputSimulator.events.contains { event in
                if case .pressKey(let code, _) = event {
                    return code == KeyCodeMapping.upArrow
                }
                return false
            }, "Up Arrow should have been executed")

            // Verify: Modifiers were still held at the end of the sequence
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains([.maskCommand, .maskAlternate, .maskControl]), "Hyper modifiers should remain held")
        }
    }

    func testCommandDeleteShortcut() async throws {
        await MainActor.run {
            // Setup: Menu button -> Cmd + Delete
            let mapping = KeyMapping.combo(KeyCodeMapping.delete, modifiers: .command)

            profileManager.setActiveProfile(Profile(
                name: "DeleteTest",
                buttonMappings: [.menu: mapping]
            ))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            // 1. Press Menu
            controllerService.buttonPressed(.menu)
        }
        await waitForTasks()
        
        await MainActor.run {
            // 2. Release Menu
            controllerService.buttonReleased(.menu)
        }
        await waitForTasks()
        
        await MainActor.run {
            // Verify: pressKey was called with Cmd + Delete
            XCTAssertTrue(mockInputSimulator.events.contains { event in
                if case .pressKey(let code, let modifiers) = event {
                    return code == KeyCodeMapping.delete && modifiers.contains(.maskCommand)
                }
                return false
            }, "Cmd + Delete should have been executed")
        }
    }

    func testHeldModifierWithDelete() async throws {
        await MainActor.run {
            // Setup: LB -> Hold Cmd, A -> Delete
            profileManager.setActiveProfile(Profile(
                name: "HeldDelete",
                buttonMappings: [
                    .leftBumper: .holdModifier(.command),
                    .a: .key(KeyCodeMapping.delete)
                ]
            ))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            // 1. Press LB (Cmd)
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks()
        
        await MainActor.run {
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskCommand))
            
            // 2. Press A (Delete)
            controllerService.buttonPressed(.a)
        }
        await waitForTasks()
        
        await MainActor.run {
            // 3. Release A
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()
        
        await MainActor.run {
            // Verify: Delete was executed (MappingExecutor calls pressKey directly)
            XCTAssertTrue(mockInputSimulator.events.contains { event in
                if case .pressKey(let code, _) = event {
                    return code == KeyCodeMapping.delete
                }
                return false
            }, "Delete should have been executed")

            // Verify: Cmd was held during execution
            XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskCommand))
        }
    }

    func testChordPreventsIndividualActions() async throws {
        await MainActor.run {
            // Setup: A -> key 1, B -> key 2, [A, B] -> key 3 (Chord)
            let aMapping = KeyMapping.key(1)
            let bMapping = KeyMapping.key(2)
            let chordMapping = ChordMapping(buttons: [.a, .b], keyCode: 3)

            profileManager.setActiveProfile(Profile(
                name: "ChordTest",
                buttonMappings: [.a: aMapping, .b: bMapping],
                chordMappings: [chordMapping]
            ))
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000) // 10ms
        await MainActor.run {
            // 1. Simulate fast tap of A and B (released before chord timer)
            // This represents the race condition where release happens before the 50ms window

            // We simulate what MappingEngine sees:
            // 1. A release (engine doesn't know about chord yet)
            controllerService.emitInputEvent(.buttonReleased(.a, holdDuration: 0.02))
            // 2. B release
            controllerService.emitInputEvent(.buttonReleased(.b, holdDuration: 0.02))
            // 3. Chord detected (timer finally fired)
            controllerService.emitInputEvent(.chordDetected([.a, .b]))
        }
        await waitForTasks()
        
        await MainActor.run {
            // Verify individual actions DID NOT execute
            // CURRENTLY THIS WILL FAIL because the engine executes them immediately on release if not already in activeChordButtons
            XCTAssertFalse(mockInputSimulator.events.contains { event in
                if case .executeMapping(let mapping) = event { return mapping.keyCode == 1 }
                return false
            }, "Button A action should NOT execute")
            
            XCTAssertFalse(mockInputSimulator.events.contains { event in
                if case .executeMapping(let mapping) = event { return mapping.keyCode == 2 }
                return false
            }, "Button B action should NOT execute")

            // Verify chord action executed
            XCTAssertTrue(mockInputSimulator.events.contains { event in
                if case .pressKey(let code, _) = event { return code == 3 }
                return false
            }, "Chord action should execute")
        }
    }

}
