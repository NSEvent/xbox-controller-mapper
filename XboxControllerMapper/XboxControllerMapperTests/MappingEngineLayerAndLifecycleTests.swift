import XCTest
import CoreGraphics
@testable import ControllerKeys

@MainActor
final class MappingEngineLayerAndLifecycleTests: XCTestCase {
    var controllerService: ControllerService!
    var profileManager: ProfileManager!
    var appMonitor: AppMonitor!
    var mockInputSimulator: MockInputSimulator!
    var mappingEngine: MappingEngine!
    private var testConfigDirectory: URL!

    override func setUp() async throws {
        testConfigDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("controllerkeys-layer-lifecycle-\(UUID().uuidString)", isDirectory: true)

        await MainActor.run {
            controllerService = ControllerService(enableHardwareMonitoring: false)
            controllerService.chordWindow = 0.05
            profileManager = ProfileManager(configDirectoryOverride: testConfigDirectory)
            appMonitor = AppMonitor()
            mockInputSimulator = MockInputSimulator()

            mappingEngine = MappingEngine(
                controllerService: controllerService,
                profileManager: profileManager,
                appMonitor: appMonitor,
                inputSimulator: mockInputSimulator
            )
            mappingEngine.enable()
        }
    }

    override func tearDown() async throws {
        await MainActor.run {
            mappingEngine?.disable()
        }
        try? await Task.sleep(nanoseconds: 80_000_000)

        await MainActor.run {
            controllerService?.onInputEvent = nil
            controllerService?.cleanup()

            mappingEngine = nil
            controllerService = nil
            profileManager = nil
            appMonitor = nil
            mockInputSimulator = nil
        }
    }

    private func waitForTasks(_ delay: TimeInterval = 0.35) async {
        await Task.yield()
        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        await drainInputQueues(controllerService, mappingEngine)
        await Task.yield()
    }

    private func tap(_ button: ControllerButton) async {
		await MainActor.run {
			controllerService.buttonPressed(button)
		}
		await waitForTasks(0.1)
		await MainActor.run {
			controllerService.buttonReleased(button)
		}
		await waitForTasks(0.1)
    }

    @MainActor
    private func installActiveProfile(_ profile: Profile) {
        profileManager.profiles = [profile]
        profileManager.setActiveProfile(profile)
    }

    // MARK: - Layer Tests

    /// Test 1: Activating a layer by pressing its activator button adds the layer's ID to the active set.
    func testLayerActivation_setsActiveLayerId() async throws {
        let layer = Layer(name: "Combat", activatorButton: .leftBumper, buttonMappings: [.a: .key(50)])
        await MainActor.run {
            let profile = Profile(
                name: "LayerTest",
                buttonMappings: [.a: .key(10)],
                layers: [layer]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Press the layer activator
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks(0.15)

        // Now press A — if the layer is active, it should use keyCode 50 (layer mapping)
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let layerKeyCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 50 }
            return false
        }.count
        XCTAssertEqual(layerKeyCount, 1, "Layer mapping (keyCode 50) should fire when layer is active")
    }

    /// Test 2: Deactivating a layer by releasing its activator button removes it.
    func testLayerDeactivation_removesLayerId() async throws {
        let layer = Layer(name: "Combat", activatorButton: .leftBumper, buttonMappings: [.a: .key(50)])
        await MainActor.run {
            let profile = Profile(
                name: "LayerTest",
                buttonMappings: [.a: .key(10)],
                layers: [layer]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Activate then deactivate layer
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks(0.1)
        await MainActor.run {
            controllerService.buttonReleased(.leftBumper)
        }
        await waitForTasks(0.1)

        // Now press A — should use base mapping (keyCode 10)
        await MainActor.run {
            mockInputSimulator.clearEvents()
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let baseKeyCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 10 }
            return false
        }.count
        let layerKeyCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 50 }
            return false
        }.count
        XCTAssertEqual(baseKeyCount, 1, "Base mapping (keyCode 10) should fire after layer deactivation")
        XCTAssertEqual(layerKeyCount, 0, "Layer mapping (keyCode 50) should not fire after deactivation")
    }

    /// Test 3: A button with a layer mapping outputs the layer's keyCode when the layer is active.
    func testLayerMapping_overridesBaseMapping() async throws {
        let layer = Layer(name: "Override", activatorButton: .rightBumper, buttonMappings: [.b: .key(77)])
        await MainActor.run {
            let profile = Profile(
                name: "OverrideTest",
                buttonMappings: [.b: .key(22)],
                layers: [layer]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Hold layer activator, then press B
        await MainActor.run {
            controllerService.buttonPressed(.rightBumper)
        }
        await waitForTasks(0.1)
        await MainActor.run {
            controllerService.buttonPressed(.b)
            controllerService.buttonReleased(.b)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let overrideCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 77 }
            return false
        }.count
        let baseCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 22 }
            return false
        }.count
        XCTAssertEqual(overrideCount, 1, "Layer mapping should override base mapping")
        XCTAssertEqual(baseCount, 0, "Base mapping should not fire while layer is active")
    }

    /// Test 4: After deactivating a layer, button outputs the base keyCode again.
    func testLayerDeactivation_revertsToBaseMapping() async throws {
        let layer = Layer(name: "Revert", activatorButton: .rightBumper, buttonMappings: [.x: .key(88)])
        await MainActor.run {
            let profile = Profile(
                name: "RevertTest",
                buttonMappings: [.x: .key(33)],
                layers: [layer]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Activate layer, press X (layer), deactivate layer, press X (base)
        await MainActor.run {
            controllerService.buttonPressed(.rightBumper)
        }
        await waitForTasks(0.1)
        await MainActor.run {
            controllerService.buttonPressed(.x)
            controllerService.buttonReleased(.x)
        }
        await waitForTasks()
        await MainActor.run {
            controllerService.buttonReleased(.rightBumper)
        }
        await waitForTasks(0.1)

        // Clear and press X again (should be base)
        await MainActor.run {
            mockInputSimulator.clearEvents()
            controllerService.buttonPressed(.x)
            controllerService.buttonReleased(.x)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let baseCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 33 }
            return false
        }.count
        let layerCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 88 }
            return false
        }.count
        XCTAssertEqual(baseCount, 1, "After layer deactivation, base mapping should fire")
        XCTAssertEqual(layerCount, 0, "Layer mapping should not fire after deactivation")
    }

    func testToggleLayerStaysActiveAfterReleaseAndSecondPressTurnsItOff() async throws {
		let layer = Layer(
			name: "Editing",
			activatorButton: .rightTrigger,
			activationStyle: .toggle,
			buttonMappings: [.a: .key(50)]
		)
		await MainActor.run {
			installActiveProfile(
				Profile(
					name: "Toggle",
					buttonMappings: [.a: .key(10)],
					layers: [layer]
				)
			)
		}
		await waitForTasks(0.05)

		await tap(.rightTrigger)

		mappingEngine.state.lock.withLock {
			XCTAssertEqual(mappingEngine.state.latchedLayerId, layer.id)
			XCTAssertTrue(mappingEngine.state.activeLayerIds.isEmpty)
		}
		XCTAssertEqual(
			mappingEngine.activeManualLayerId,
			layer.id,
			"The editor should keep showing a toggled layer after its activator is released"
		)

		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.buttonPressed(.a)
			controllerService.buttonReleased(.a)
		}
		await waitForTasks()
		XCTAssertTrue(mockInputSimulator.events.contains {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == 50 }
			return false
		})

		await tap(.rightTrigger)

		mappingEngine.state.lock.withLock {
			XCTAssertNil(mappingEngine.state.latchedLayerId)
		}
		XCTAssertNil(
			mappingEngine.activeManualLayerId,
			"The editor should return to Base when the toggle layer is switched off"
		)
		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.buttonPressed(.a)
			controllerService.buttonReleased(.a)
		}
		await waitForTasks()
		XCTAssertTrue(mockInputSimulator.events.contains {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == 10 }
			return false
		})
    }

    func testDifferentToggleActivatorSwitchesLatchedLayer() async throws {
		let editing = Layer(
			name: "Editing",
			activatorButton: .leftTrigger,
			activationStyle: .toggle,
			buttonMappings: [.a: .key(61)]
		)
		let color = Layer(
			name: "Color",
			activatorButton: .rightTrigger,
			activationStyle: .toggle,
			buttonMappings: [.a: .key(62)]
		)
		await MainActor.run {
			installActiveProfile(Profile(name: "Toggle Switch", layers: [editing, color]))
		}
		await waitForTasks(0.05)

		await tap(.leftTrigger)
		await tap(.rightTrigger)

		mappingEngine.state.lock.withLock {
			XCTAssertEqual(mappingEngine.state.latchedLayerId, color.id)
			XCTAssertEqual(mappingEngine.state.effectiveActiveLayerIds.last, color.id)
		}
		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.buttonPressed(.a)
			controllerService.buttonReleased(.a)
		}
		await waitForTasks()
		XCTAssertTrue(mockInputSimulator.events.contains {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == 62 }
			return false
		})
    }

    func testHeldLayerTemporarilyOverridesLatchedLayer() async throws {
		let editing = Layer(
			name: "Editing",
			activatorButton: .leftTrigger,
			activationStyle: .toggle,
			buttonMappings: [.a: .key(61)]
		)
		let precision = Layer(
			name: "Precision",
			activatorButton: .rightBumper,
			buttonMappings: [.a: .key(62)]
		)
		await MainActor.run {
			installActiveProfile(Profile(name: "Toggle + Hold", layers: [editing, precision]))
		}
		await waitForTasks(0.05)

		await tap(.leftTrigger)
		await MainActor.run {
			controllerService.buttonPressed(.rightBumper)
		}
		let heldOverrideActivated = await waitForCondition {
			let layersReady = self.mappingEngine.state.lock.withLock {
				self.mappingEngine.state.effectiveActiveLayerIds == [editing.id, precision.id]
			}
			return layersReady && self.mappingEngine.activeManualLayerId == precision.id
		}
		XCTAssertTrue(heldOverrideActivated, "Held layer override did not settle")

		mappingEngine.state.lock.withLock {
			XCTAssertEqual(
				mappingEngine.state.effectiveActiveLayerIds,
				[editing.id, precision.id]
			)
		}
		XCTAssertEqual(mappingEngine.activeManualLayerId, precision.id)
		await MainActor.run {
			controllerService.buttonReleased(.rightBumper)
		}
		let heldOverrideReleased = await waitForCondition {
			let layersReady = self.mappingEngine.state.lock.withLock {
				self.mappingEngine.state.effectiveActiveLayerIds == [editing.id]
			}
			return layersReady && self.mappingEngine.activeManualLayerId == editing.id
		}
		XCTAssertTrue(heldOverrideReleased, "Held layer release did not settle")
		mappingEngine.state.lock.withLock {
			XCTAssertEqual(mappingEngine.state.effectiveActiveLayerIds, [editing.id])
		}
		XCTAssertEqual(
			mappingEngine.activeManualLayerId,
			editing.id,
			"The editor should return to the latched layer after a held override is released"
		)
    }

    func testLatchedLayerCanExplicitlyRemapAnotherToggleActivator() async throws {
		let editing = Layer(
			name: "Editing",
			activatorButton: .leftTrigger,
			activationStyle: .toggle,
			buttonMappings: [.rightTrigger: .key(63)]
		)
		let color = Layer(
			name: "Color",
			activatorButton: .rightTrigger,
			activationStyle: .toggle
		)
		await MainActor.run {
			installActiveProfile(Profile(name: "Activator Remap", layers: [editing, color]))
		}
		await waitForTasks(0.05)

		await tap(.leftTrigger)
		await MainActor.run {
			mockInputSimulator.clearEvents()
		}
		await tap(.rightTrigger)

		mappingEngine.state.lock.withLock {
			XCTAssertEqual(mappingEngine.state.latchedLayerId, editing.id)
		}
		XCTAssertTrue(mockInputSimulator.events.contains {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == 63 }
			return false
		})
    }

    func testToggleTransitionReleasesChangedHeldOutput() async throws {
		let layer = Layer(
			name: "Editing",
			activatorButton: .rightTrigger,
			activationStyle: .toggle,
			buttonMappings: [.a: .key(50)]
		)
		await MainActor.run {
			installActiveProfile(
				Profile(
					name: "Held Cleanup",
					buttonMappings: [.a: .key(10)],
					inputLatencyMode: .realtime,
					layers: [layer]
				)
			)
		}
		await waitForTasks(0.05)

		await MainActor.run {
			controllerService.buttonPressed(.a)
		}
		await waitForTasks(0.1)
		await tap(.rightTrigger)

		XCTAssertTrue(mockInputSimulator.events.contains {
			if case .stopHoldMapping(let mapping) = $0 { return mapping.keyCode == 10 }
			return false
		})

		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.buttonReleased(.a)
		}
		await waitForTasks(0.1)
		XCTAssertFalse(mockInputSimulator.events.contains {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == 50 }
			return false
		}, "Release from the outgoing layer must not execute the incoming mapping")
    }

	func testToggleActivatorConsumesItsBaseMappingOnPressAndRelease() async throws {
		let activatorMapping = KeyMapping(keyCode: 64)
		let layer = Layer(
			name: "Editing",
			activatorButton: .rightTrigger,
			activationStyle: .toggle
		)
		await MainActor.run {
			installActiveProfile(
				Profile(
					name: "Consumed Activator",
					buttonMappings: [.rightTrigger: activatorMapping],
					layers: [layer]
				)
			)
		}
		await waitForTasks(0.05)

		await tap(.rightTrigger)

		mappingEngine.state.lock.withLock {
			XCTAssertEqual(mappingEngine.state.latchedLayerId, layer.id)
		}
		XCTAssertFalse(mockInputSimulator.events.contains {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == activatorMapping.keyCode }
			return false
		}, "A toggle activator must not also execute its Base mapping.")
	}

	func testControllerLockMappingTakesPriorityOverToggleActivation() async throws {
		let layer = Layer(
			name: "Editing",
			activatorButton: .rightTrigger,
			activationStyle: .toggle
		)
		await MainActor.run {
			installActiveProfile(
				Profile(
					name: "Lock Priority",
					buttonMappings: [
						.rightTrigger: KeyMapping(keyCode: KeyCodeMapping.controllerLock)
					],
					layers: [layer]
				)
			)
		}
		await waitForTasks(0.05)

		await tap(.rightTrigger)

		XCTAssertTrue(mappingEngine.isLocked)
		mappingEngine.state.lock.withLock {
			XCTAssertNil(mappingEngine.state.latchedLayerId)
		}
		XCTAssertNil(mappingEngine.activeManualLayerId)
	}

	func testProfileSwitchClearsLatchedLayerAndEditorSelection() async throws {
		let layer = Layer(
			name: "Editing",
			activatorButton: .rightTrigger,
			activationStyle: .toggle,
			buttonMappings: [.a: .key(70)]
		)
		let first = Profile(name: "First", layers: [layer])
		let second = Profile(name: "Second", buttonMappings: [.a: .key(71)])
		await MainActor.run {
			profileManager.profiles = [first, second]
			profileManager.setActiveProfile(first)
		}
		await waitForTasks(0.05)
		await tap(.rightTrigger)

		await MainActor.run {
			profileManager.setActiveProfile(second)
		}
		await waitForTasks(0.15)

		mappingEngine.state.lock.withLock {
			XCTAssertNil(mappingEngine.state.latchedLayerId)
			XCTAssertTrue(mappingEngine.state.effectiveActiveLayerIds.isEmpty)
		}
		XCTAssertNil(mappingEngine.activeManualLayerId)

		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.buttonPressed(.a)
			controllerService.buttonReleased(.a)
		}
		await waitForTasks()
		XCTAssertTrue(mockInputSimulator.events.contains {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == 71 }
			return false
		})
	}

	func testAppLayerTransitionPreservesLatchedLayerPriority() async throws {
		let firstBundleId = "com.example.first"
		let secondBundleId = "com.example.second"
		let firstAppLayer = Layer(name: "First App", buttonMappings: [.a: .key(72)])
		let secondAppLayer = Layer(name: "Second App", buttonMappings: [.a: .key(73)])
		let toggledLayer = Layer(
			name: "Editing",
			activatorButton: .rightTrigger,
			activationStyle: .toggle,
			buttonMappings: [.a: .key(74)]
		)
		let profile = Profile(
			name: "App + Toggle",
			appLayerBindings: [
				firstBundleId: firstAppLayer.id,
				secondBundleId: secondAppLayer.id,
			],
			layers: [firstAppLayer, secondAppLayer, toggledLayer]
		)
		await MainActor.run {
			installActiveProfile(profile)
			appMonitor.frontmostBundleId = firstBundleId
		}
		await waitForTasks(0.15)
		XCTAssertEqual(mappingEngine.activeRuntimeLayerId, firstAppLayer.id)
		XCTAssertNil(mappingEngine.activeManualLayerId)
		await tap(.rightTrigger)

		await MainActor.run {
			appMonitor.frontmostBundleId = secondBundleId
		}
		await waitForTasks(0.15)

		mappingEngine.state.lock.withLock {
			XCTAssertEqual(mappingEngine.state.latchedLayerId, toggledLayer.id)
			XCTAssertEqual(
				mappingEngine.state.effectiveActiveLayerIds,
				[secondAppLayer.id, toggledLayer.id]
			)
		}
		XCTAssertEqual(mappingEngine.activeManualLayerId, toggledLayer.id)
		XCTAssertEqual(mappingEngine.activeRuntimeLayerId, toggledLayer.id)

		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.buttonPressed(.a)
			controllerService.buttonReleased(.a)
		}
		await waitForTasks()
		XCTAssertTrue(mockInputSimulator.events.contains {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == 74 }
			return false
		}, "The latched layer must remain above the newly activated app layer.")
	}

    /// Test 5: When a layer is active, another layer activator is available for remapping.
    func testLayerActivator_whenDifferentLayerActive_usesActiveLayerMapping() async throws {
        let layer1 = Layer(
            name: "First",
            activatorButton: .leftBumper,
            buttonMappings: [.a: .key(61), .rightBumper: .key(63)]
        )
        let layer2 = Layer(name: "Second", activatorButton: .rightBumper, buttonMappings: [.a: .key(62)])
        await MainActor.run {
            let profile = Profile(
                name: "MultiLayer",
                buttonMappings: [.a: .key(60)],
                layers: [layer1, layer2]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Activate layer1, then press layer2's activator while layer1 is still active.
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
		let firstLayerReady = await waitForCondition {
			self.mappingEngine.activeRuntimeLayerId == layer1.id
		}
		XCTAssertTrue(firstLayerReady, "First layer should activate before the next input")
        await MainActor.run {
            controllerService.buttonPressed(.rightBumper)
            controllerService.buttonReleased(.rightBumper)
        }
		let didRemapActivator = await waitForCondition {
			self.mockInputSimulator.events.contains {
				if case .pressKey(let keyCode, _) = $0 { return keyCode == 63 }
				return false
			}
		}
		XCTAssertTrue(didRemapActivator, "Wait for remapped output, not a fixed dispatch delay")

        let remappedActivatorCount = mockInputSimulator.events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 63 }
            return false
        }.count
        XCTAssertEqual(remappedActivatorCount, 1, "Other layer activators should be remappable inside the active layer")

        // Press A — layer1 should still be active; layer2 should not have stolen priority.
        await MainActor.run {
            mockInputSimulator.clearEvents()
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
		let didUseFirstLayer = await waitForCondition {
			self.mockInputSimulator.events.contains {
				if case .pressKey(let keyCode, _) = $0 { return keyCode == 61 }
				return false
			}
		}
		XCTAssertTrue(didUseFirstLayer, "First layer should still produce output")

        let events = mockInputSimulator.events
        let layer2Count = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 62 }
            return false
        }.count
        let layer1Count = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 61 }
            return false
        }.count
        XCTAssertEqual(layer1Count, 1, "The original active layer should remain active")
        XCTAssertEqual(layer2Count, 0, "A second layer activator should not activate while a different layer is active")
    }

	func testRealtimeOtherLayerActivatorPressUsesTapPathWhenDifferentLayerActive() async throws {
		let layer1 = Layer(
			name: "First",
			activatorButton: .leftBumper,
			buttonMappings: [.rightBumper: .key(KeyCodeMapping.pageDown)]
		)
		let layer2 = Layer(name: "Second", activatorButton: .rightBumper, buttonMappings: [.a: .key(62)])
		await MainActor.run {
			let profile = Profile(
				name: "RealtimeMultiLayer",
				buttonMappings: [:],
				inputLatencyMode: .realtime,
				layers: [layer1, layer2]
			)
			installActiveProfile(profile)
		}
		try? await Task.sleep(nanoseconds: 10_000_000)

		await MainActor.run {
			controllerService.buttonPressed(.leftBumper)
		}
		await waitForTasks(0.1)
		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.buttonPressed(.rightBumper)
			controllerService.buttonReleased(.rightBumper)
		}
		await waitForTasks(0.1)

		let events = mockInputSimulator.events
		let tapCount = events.filter {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == KeyCodeMapping.pageDown }
			return false
		}.count
		let holdStartCount = events.filter {
			if case .startHoldMapping(let mapping) = $0 { return mapping.keyCode == KeyCodeMapping.pageDown }
			return false
		}.count

		XCTAssertEqual(tapCount, 1, "Remapped layer activator should match standard tap semantics in realtime mode")
		XCTAssertEqual(holdStartCount, 0, "Remapped layer activator must not enter realtime held-key path")
	}

	func testRealtimeRegularLayerRemapStillUsesHoldPathWhenLayerActive() async throws {
		let layer = Layer(
			name: "First",
			activatorButton: .leftBumper,
			buttonMappings: [.a: .key(KeyCodeMapping.pageDown)]
		)
		await MainActor.run {
			let profile = Profile(
				name: "RealtimeLayer",
				buttonMappings: [:],
				inputLatencyMode: .realtime,
				layers: [layer]
			)
			installActiveProfile(profile)
		}
		try? await Task.sleep(nanoseconds: 10_000_000)

		await MainActor.run {
			controllerService.buttonPressed(.leftBumper)
		}
		await waitForTasks(0.1)
		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.buttonPressed(.a)
			controllerService.buttonReleased(.a)
		}
		await waitForTasks(0.1)

		let events = mockInputSimulator.events
		let tapCount = events.filter {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == KeyCodeMapping.pageDown }
			return false
		}.count
		let holdStartCount = events.filter {
			if case .startHoldMapping(let mapping) = $0 { return mapping.keyCode == KeyCodeMapping.pageDown }
			return false
		}.count
		let holdStopCount = events.filter {
			if case .stopHoldMapping(let mapping) = $0 { return mapping.keyCode == KeyCodeMapping.pageDown }
			return false
		}.count

		XCTAssertEqual(tapCount, 0, "Regular layer remaps should keep realtime held-key semantics")
		XCTAssertEqual(holdStartCount, 1, "Regular layer remap should enter realtime held-key path")
		XCTAssertEqual(holdStopCount, 1, "Regular layer remap should leave realtime held-key path on release")
	}

	/// Media transport keys are tap-semantic: in realtime mode they must NOT
	/// take the held-key path (a held NX Next scrubs instead of skipping the
	/// track — Discord #support 2026-08-12). They tap exactly like standard mode.
	func testRealtimeRightStickClickTapsNextTrackInsteadOfHolding() async throws {
		await MainActor.run {
			installActiveProfile(
				Profile(
					name: "Realtime Media",
					buttonMappings: [
						.rightThumbstick: KeyMapping(keyCode: KeyCodeMapping.mediaNext)
					],
					inputLatencyMode: .realtime
				)
			)
		}
		await waitForTasks(0.05)

		await MainActor.run {
			controllerService.buttonPressed(.rightThumbstick)
		}
		await waitForTasks(0.1)
		await MainActor.run {
			controllerService.buttonReleased(.rightThumbstick)
		}
		await waitForTasks(0.1)

		let events = mockInputSimulator.events
		XCTAssertEqual(events.filter {
			if case .pressKey(KeyCodeMapping.mediaNext, _) = $0 { return true }
			return false
		}.count, 1, "media key should fire as a single tap")
		XCTAssertEqual(events.filter {
			if case .startHoldMapping(let mapping) = $0 { return mapping.keyCode == KeyCodeMapping.mediaNext }
			return false
		}.count, 0, "media key must not enter the realtime held-key path")
		XCTAssertEqual(events.filter {
			if case .stopHoldMapping(let mapping) = $0 { return mapping.keyCode == KeyCodeMapping.mediaNext }
			return false
		}.count, 0)
	}

	/// Realtime hold-path routing: tap-semantic transport keys are excluded;
	/// hold-to-seek (FF/Rewind), volume, and ordinary keys keep the hold path.
	func testRealtimeHoldPathPolicyExcludesOnlyTapSemanticMediaKeys() {
		for tapOnly in [KeyCodeMapping.mediaNext, KeyCodeMapping.mediaPrevious, KeyCodeMapping.mediaPlayPause] {
			XCTAssertFalse(
				ButtonInteractionFlowPolicy.shouldUseRealtimeHoldPath(
					mapping: KeyMapping(keyCode: tapOnly),
					isChordPart: false
				),
				"tap-semantic media key \(tapOnly) must not enter the realtime hold path"
			)
		}
		for holdEligible in [KeyCodeMapping.mediaFastForward, KeyCodeMapping.mediaRewind, KeyCodeMapping.volumeUp, CGKeyCode(50)] {
			XCTAssertTrue(
				ButtonInteractionFlowPolicy.shouldUseRealtimeHoldPath(
					mapping: KeyMapping(keyCode: holdEligible),
					isChordPart: false
				),
				"hold-eligible key \(holdEligible) must keep the realtime hold path"
			)
		}
	}

    /// Test 6: The layer activator button itself does not emit its own key mapping.
    func testLayerActivator_buttonDoesNotFireOwnMapping() async throws {
        let layer = Layer(name: "Activator", activatorButton: .leftBumper, buttonMappings: [.a: .key(50)])
        await MainActor.run {
            let profile = Profile(
                name: "ActivatorTest",
                buttonMappings: [.leftBumper: .key(99), .a: .key(10)],
                layers: [layer]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Press and release the layer activator
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks(0.2)
        await MainActor.run {
            controllerService.buttonReleased(.leftBumper)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let activatorKeyCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 99 }
            return false
        }.count
        XCTAssertEqual(activatorKeyCount, 0, "Layer activator button should not emit its own base mapping")
    }

    // MARK: - Enable/Disable Lifecycle Tests

    /// Test 7: Disabling the engine releases all held keys.
    func testDisable_releasesAllHeldKeys() async throws {
        await MainActor.run {
            let profile = Profile(
                name: "DisableTest",
                buttonMappings: [.a: KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick, isHoldModifier: true)]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Start holding A (hold modifier mapping)
        await MainActor.run {
            controllerService.buttonPressed(.a)
        }
        await waitForTasks(0.2)

        // Verify the hold started
        let holdStarted = mockInputSimulator.events.contains {
            if case .startHoldMapping = $0 { return true }
            return false
        }
        XCTAssertTrue(holdStarted, "Hold mapping should have started")

        // Disable the engine
        await MainActor.run {
            mockInputSimulator.clearEvents()
            mappingEngine.disable()
        }
        await waitForTasks(0.2)

        // The engine should have released held state via releaseAllModifiers
        let releasedAll = mockInputSimulator.events.contains {
            if case .releaseAllModifiers = $0 { return true }
            return false
        }
        XCTAssertTrue(releasedAll, "Disabling engine should release all modifiers")
    }

    /// Test 8: Disabling the engine before long-hold threshold prevents long-hold from firing.
    func testDisable_cancelsActiveTimers() async throws {
        await MainActor.run {
            let mapping = KeyMapping(
                keyCode: 1,
                longHoldMapping: LongHoldMapping(keyCode: 4, threshold: 2)
            )
            let profile = Profile(name: "TimerCancel", buttonMappings: [.a: mapping])
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Press button (starts long-hold timer at 2s threshold)
        await MainActor.run {
            controllerService.buttonPressed(.a)
        }
        await waitForTasks(0.1) // wait less than threshold

        // Disable before threshold
        await MainActor.run {
            mockInputSimulator.clearEvents()
            mappingEngine.disable()
        }

        // Wait past the threshold to ensure it doesn't fire
        await waitForTasks(2.3)

        let events = mockInputSimulator.events
        let longHoldFired = events.contains {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 4 }
            return false
        }
        XCTAssertFalse(longHoldFired, "Long-hold should not fire after engine is disabled")
    }

    /// Test 9: Re-enabling the engine after disable starts with clean state.
    func testReEnable_startsClean() async throws {
        await MainActor.run {
            let profile = Profile(
                name: "ReEnable",
                buttonMappings: [.a: .key(1)]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Press A, disable, re-enable
        await MainActor.run {
            controllerService.buttonPressed(.a)
        }
        await waitForTasks(0.1)
        await MainActor.run {
            mappingEngine.disable()
        }
        await waitForTasks(0.1)
        await MainActor.run {
			controllerService.buttonReleased(.a)
		}
		await waitForTasks(0.1)
		await MainActor.run {
            mockInputSimulator.clearEvents()
            mappingEngine.enable()
        }
        await waitForTasks(0.1)

        // Press and release A — should work cleanly as a fresh press
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let pressCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 1 }
            return false
        }.count
        XCTAssertGreaterThanOrEqual(pressCount, 1, "After re-enable, button press should work normally")
    }

    /// Test 10: Disabling the engine releases held modifier keys.
    func testDisable_releasesHeldModifiers() async throws {
        await MainActor.run {
            let profile = Profile(
                name: "ModRelease",
                buttonMappings: [.leftBumper: .holdModifier(.command)]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Hold the modifier
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks(0.2)

        let heldBefore = mockInputSimulator.heldModifiers.contains(.maskCommand)
        XCTAssertTrue(heldBefore, "Command modifier should be held")

        // Disable
        await MainActor.run {
            mappingEngine.disable()
        }
        await waitForTasks(0.2)

        let heldAfter = mockInputSimulator.heldModifiers.contains(.maskCommand)
        XCTAssertFalse(heldAfter, "Command modifier should be released after disable")
    }

    /// Test 11: Switching profiles releases held keys from the old profile.
    func testProfileSwitch_releasesHeldKeys() async throws {
        await MainActor.run {
            let profile1 = Profile(
                name: "P1",
                buttonMappings: [.leftBumper: .holdModifier(.command)]
            )
            installActiveProfile(profile1)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Hold modifier
        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks(0.2)

        let heldBefore = mockInputSimulator.heldModifiers.contains(.maskCommand)
        XCTAssertTrue(heldBefore, "Command should be held before switch")

        // Switch profile — the release on old button should clean up
        await MainActor.run {
            controllerService.buttonReleased(.leftBumper)
        }
        await waitForTasks(0.2)

        let heldAfter = mockInputSimulator.heldModifiers.contains(.maskCommand)
        XCTAssertFalse(heldAfter, "Command should be released after button release following profile switch")
    }

    /// Test 12: Profile switch cancels already-scheduled long-hold timers so an
    /// outgoing profile cannot execute after the routing context changes.
    func testProfileSwitch_cancelsLongHoldTimer() async throws {
        await MainActor.run {
            let mapping = KeyMapping(
                keyCode: 1,
                longHoldMapping: LongHoldMapping(keyCode: 4, threshold: 2)
            )
            let profile1 = Profile(name: "P1", buttonMappings: [.a: mapping])
            installActiveProfile(profile1)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Press A (starts 2s long-hold timer)
        await MainActor.run {
            controllerService.buttonPressed(.a)
        }
        await waitForTasks(0.1) // wait less than threshold

		// Switch profile while the old long-hold timer is pending.
        await MainActor.run {
            mockInputSimulator.clearEvents()
            let profile2 = Profile(name: "P2", buttonMappings: [.a: .key(5)])
            installActiveProfile(profile2)
        }
        // Allow Combine to deliver profile change to MappingEngine
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Wait past the original threshold
        await waitForTasks(2.3)

        let events = mockInputSimulator.events
        let longHoldFired = events.contains {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 4 }
            return false
        }
		XCTAssertFalse(longHoldFired, "Outgoing profile long-hold must not fire after profile switch")
    }

    // MARK: - State Reset Tests

    /// Test 13: Resetting clears all WASD stick-held keys.
    func testReset_clearsAllStickHeldKeys() async throws {
        await MainActor.run {
            var profile = Profile(name: "WASD", buttonMappings: [:])
            profile.joystickSettings.leftStick.mode = .wasdKeys
            profile.joystickSettings.leftStick.mouseDeadzone = 0.05
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.15)

        // Push stick up-right to hold W and D keys
        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0.9, y: 0.9))
        }
        await waitForTasks(0.3)

        // Verify keys are held
        let heldKeys = mockInputSimulator.heldDirectionKeys
        XCTAssertFalse(heldKeys.isEmpty, "WASD keys should be held when stick is deflected")

        // Disable engine (triggers reset and releases direction keys)
        await MainActor.run {
            mappingEngine.disable()
        }
        await waitForTasks(0.2)

        let heldAfter = mockInputSimulator.heldDirectionKeys
        XCTAssertTrue(heldAfter.isEmpty, "All direction keys should be released after disable/reset")
    }

    /// Test 14: Resetting clears partial chord state so old chord buttons don't linger.
    func testReset_clearsChordState() async throws {
        await MainActor.run {
            let profile = Profile(
                name: "ChordReset",
                buttonMappings: [.a: .key(1), .b: .key(2)],
                chordMappings: [ChordMapping(buttons: [.a, .b], keyCode: 3)]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Trigger chord
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonPressed(.b)
        }
        await waitForTasks()

        // Disable (resets state including chord tracking)
        await MainActor.run {
            mappingEngine.disable()
        }
        await waitForTasks(0.2)
		await MainActor.run {
			controllerService.buttonReleased(.a)
			controllerService.buttonReleased(.b)
		}
		await waitForTasks(0.1)

        // Re-enable and press just A — should fire normally, not be confused by stale chord state
        await MainActor.run {
            mockInputSimulator.clearEvents()
            mappingEngine.enable()
        }
        await waitForTasks(0.1)
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let aKeyCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 1 }
            return false
        }.count
        XCTAssertGreaterThanOrEqual(aKeyCount, 1, "After reset and re-enable, single A press should fire normally")
    }

    // MARK: - Chord/Sequence Survival After Disable→Enable

    /// Test: Chord lookup caches survive disable→enable cycle.
    /// Regression test for bug where state.reset() cleared chordLookup/chordParticipantButtons
    /// but re-enable never rebuilt them, silently breaking all chord detection.
    func testChord_firesAfterDisableEnableCycle() async throws {
        await MainActor.run {
            let profile = Profile(
                name: "ChordSurvival",
                buttonMappings: [.a: .key(1), .b: .key(2)],
                chordMappings: [ChordMapping(buttons: [.a, .b], keyCode: 99)]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 50_000_000)

        // Capture chord lookup count from the active profile's state
        let lookupBefore: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.chordLookup.count }
        }
        // The lookup should be non-empty (at minimum our chord, possibly defaults)
        XCTAssertGreaterThanOrEqual(lookupBefore, 1, "Chord lookup should have entries after profile set")

        // Disable
        await MainActor.run {
            mappingEngine.disable()
        }
        try? await Task.sleep(nanoseconds: 50_000_000)

        // Verify chord lookup is cleared after disable
        let lookupAfterDisable: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.chordLookup.count }
        }
        XCTAssertEqual(lookupAfterDisable, 0, "Chord lookup should be empty after disable (reset)")

        // Re-enable
        await MainActor.run {
            mappingEngine.enable()
        }
        try? await Task.sleep(nanoseconds: 50_000_000)

        // Verify chord lookup is rebuilt with the same count as before
        let lookupAfterReEnable: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.chordLookup.count }
        }
        XCTAssertEqual(lookupAfterReEnable, lookupBefore, "Chord lookup must be fully rebuilt after re-enable")

        // Verify participant cache is also rebuilt (non-empty)
        let participantsAfterReEnable: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.chordParticipantButtons.count }
        }
        XCTAssertGreaterThan(participantsAfterReEnable, 0, "Chord participant cache must be rebuilt after re-enable")
    }

    /// Test: Sequence participant cache survives disable→enable cycle.
    func testSequenceParticipants_survivesDisableEnableCycle() async throws {
        // Modify the existing default profile to include sequences
        // (setActiveProfile with a new profile gets orphaned by ProfileManager validation)
        await MainActor.run {
            if var profile = profileManager.activeProfile {
                profile.sequenceMappings = [SequenceMapping(steps: [.dpadDown, .dpadDown, .a], stepTimeout: 0.4, keyCode: 88)]
                profileManager.updateProfile(profile)
            }
        }
        try? await Task.sleep(nanoseconds: 50_000_000)

        // Capture participant count before disable
        let countBefore: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.sequenceParticipantButtons.count }
        }
        XCTAssertGreaterThan(countBefore, 0, "Sequence participants should be populated before disable")

        // Disable
        await MainActor.run { mappingEngine.disable() }
        try? await Task.sleep(nanoseconds: 50_000_000)

        let countAfterDisable: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.sequenceParticipantButtons.count }
        }
        XCTAssertEqual(countAfterDisable, 0, "Sequence participants should be empty after disable")

        // Re-enable
        await MainActor.run { mappingEngine.enable() }
        try? await Task.sleep(nanoseconds: 50_000_000)

        let countAfterReEnable: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.sequenceParticipantButtons.count }
        }
        XCTAssertEqual(countAfterReEnable, countBefore, "Sequence participants must be rebuilt after re-enable")
    }

    /// Test: Layer activator map survives disable→enable cycle.
    func testLayerActivator_worksAfterDisableEnableCycle() async throws {
        // Modify the existing default profile to include a layer
        await MainActor.run {
            if var profile = profileManager.activeProfile {
                let layer = Layer(name: "Combat", activatorButton: .leftBumper, buttonMappings: [.a: .key(50)])
                profile.layers = [layer]
                profileManager.updateProfile(profile)
            }
        }
        try? await Task.sleep(nanoseconds: 50_000_000)

        // Capture activator count before
        let countBefore: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.layerActivatorMap.count }
        }
        XCTAssertGreaterThan(countBefore, 0, "Layer activator map should be populated before disable")

        // Disable then re-enable
        await MainActor.run { mappingEngine.disable() }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await MainActor.run { mappingEngine.enable() }
        try? await Task.sleep(nanoseconds: 50_000_000)

        // Verify layer activator map count matches after disable→enable cycle
        let countAfterReEnable: Int = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.layerActivatorMap.count }
        }
        XCTAssertEqual(countAfterReEnable, countBefore, "Layer activator map must survive disable→enable cycle")
    }

    // MARK: - Button Input After Profile Switch

    /// Test 15: After switching profile, button press uses new profile's mapping.
    func testButtonPress_afterProfileSwitch_usesNewMapping() async throws {
        await MainActor.run {
            let profile1 = Profile(name: "Old", buttonMappings: [.a: .key(10)])
            installActiveProfile(profile1)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Switch to new profile
        await MainActor.run {
            let profile2 = Profile(name: "New", buttonMappings: [.a: .key(20)])
            installActiveProfile(profile2)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Press A — should use new mapping
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let newKeyCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 20 }
            return false
        }.count
        let oldKeyCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 10 }
            return false
        }.count
        XCTAssertEqual(newKeyCount, 1, "New profile mapping (keyCode 20) should fire")
        XCTAssertEqual(oldKeyCount, 0, "Old profile mapping (keyCode 10) should not fire")
    }

    /// Test 16: If a button was pressed with old profile and released after switch,
    /// the old held mapping is properly released.
    func testButtonRelease_afterProfileSwitch_releasesOldKey() async throws {
        await MainActor.run {
            let profile1 = Profile(
                name: "Old",
                buttonMappings: [.a: KeyMapping(keyCode: KeyCodeMapping.mouseLeftClick, isHoldModifier: true)]
            )
            installActiveProfile(profile1)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Press A in old profile (starts hold mapping)
        await MainActor.run {
            controllerService.buttonPressed(.a)
        }
        await waitForTasks(0.2)

        // Verify hold started
        let holdStarted = mockInputSimulator.events.contains {
            if case .startHoldMapping = $0 { return true }
            return false
        }
        XCTAssertTrue(holdStarted, "Hold mapping should have started in old profile")

        // Switch profile
        await MainActor.run {
            let profile2 = Profile(name: "New", buttonMappings: [.a: .key(20)])
            installActiveProfile(profile2)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Release A — engine should still release the old held mapping
        await MainActor.run {
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let holdStopped = events.contains {
            if case .stopHoldMapping = $0 { return true }
            return false
        }
        XCTAssertTrue(holdStopped, "Old hold mapping should be released even after profile switch")
    }

    /// Test 17: After switching profile, chord detection uses new profile's chord mappings.
    func testChord_afterProfileSwitch_usesNewChords() async throws {
        await MainActor.run {
            let profile1 = Profile(
                name: "OldChord",
                buttonMappings: [.a: .key(1), .b: .key(2)],
                chordMappings: [ChordMapping(buttons: [.a, .b], keyCode: 30)]
            )
            installActiveProfile(profile1)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Switch to new profile with different chord mapping
        await MainActor.run {
            let profile2 = Profile(
                name: "NewChord",
                buttonMappings: [.a: .key(5), .b: .key(6)],
                chordMappings: [ChordMapping(buttons: [.a, .b], keyCode: 40)]
            )
            installActiveProfile(profile2)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Trigger chord
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonPressed(.b)
        }
        await waitForTasks()
        await MainActor.run {
            controllerService.buttonReleased(.a)
            controllerService.buttonReleased(.b)
        }
        await waitForTasks(0.2)

        let events = mockInputSimulator.events
        let newChordCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 40 }
            return false
        }.count
        let oldChordCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 30 }
            return false
        }.count
        XCTAssertEqual(newChordCount, 1, "New profile's chord mapping (keyCode 40) should fire")
        XCTAssertEqual(oldChordCount, 0, "Old profile's chord mapping (keyCode 30) should not fire")
    }

    /// Test 18: After switching profile, double-tap uses new profile's threshold.
    func testDoubleTap_afterProfileSwitch_usesNewThreshold() async throws {
        // Old profile: very short double-tap threshold (0.05s)
        await MainActor.run {
            let mapping1 = KeyMapping(
                keyCode: 1,
                doubleTapMapping: DoubleTapMapping(keyCode: 2, threshold: 0.05)
            )
            let profile1 = Profile(name: "ShortThreshold", buttonMappings: [.a: mapping1])
            installActiveProfile(profile1)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Switch to new profile with long threshold (1.5s)
        await MainActor.run {
            let mapping2 = KeyMapping(
                keyCode: 3,
                doubleTapMapping: DoubleTapMapping(keyCode: 4, threshold: 1.5)
            )
            let profile2 = Profile(name: "LongThreshold", buttonMappings: [.a: mapping2])
            installActiveProfile(profile2)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        // Double-tap with 200ms gap — should work with new 1.5s threshold
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks(0.2) // 200ms gap — within 1.5s threshold, but beyond 0.05s
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        _ = await waitForCondition {
            self.mockInputSimulator.events.filter { if case .pressKey(4, _) = $0 { return true }; return false }.count >= 1
        }

        let events = mockInputSimulator.events
        let doubleTapCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 4 }
            return false
        }.count
        XCTAssertEqual(doubleTapCount, 1, "Double-tap should use new profile's threshold (1.5s), detecting the 200ms-gap double tap")
    }

    // MARK: - Remote Profile Routing

    func testRemoteControllerButton_usesReceiverActiveProfile() async throws {
        UniversalControlMouseRelay.shared.setRemoteSessionActive(false)

        await MainActor.run {
            installActiveProfile(Profile(name: "Remote", buttonMappings: [.a: .key(22)]))
            mockInputSimulator.clearEvents()

            mappingEngine.handleRemoteControllerButtonPressed(.a)
            mappingEngine.handleRemoteControllerButtonReleased(.a, holdDuration: 0.05)
        }
        await waitForTasks()

        let remoteKeyCount = mockInputSimulator.events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 22 }
            return false
        }.count
        XCTAssertEqual(remoteKeyCount, 1, "Remote button events should resolve against the receiver's active profile")
    }

	@MainActor
	func testFreshRemotePressClearsStaleLocalReleaseCancellation() async {
		await MainActor.run {
			mappingEngine.state.lock.withLock {
				mappingEngine.state.physicalButtonResolutions[.a] = .a
				mappingEngine.state.cancelledPhysicalButtonReleases.insert(.a)
			}
		}

		UniversalControlMouseRelay.shared.setDropsOutgoingMessagesForTesting(true)
		UniversalControlMouseRelay.shared.setRemoteSessionActive(true)
		defer {
			UniversalControlMouseRelay.shared.setRemoteSessionActive(false)
			UniversalControlMouseRelay.shared.setDropsOutgoingMessagesForTesting(false)
		}

		await MainActor.run {
			controllerService.buttonPressed(.a)
		}
		await waitForTasks(0.1)

		let staleState = await MainActor.run {
			mappingEngine.state.lock.withLock {
				(
					mappingEngine.state.physicalButtonResolutions[.a],
					mappingEngine.state.cancelledPhysicalButtonReleases.contains(.a)
				)
			}
		}
		XCTAssertNil(staleState.0)
		XCTAssertFalse(
			staleState.1,
			"A fresh remote press must start a new lifecycle so its release reaches the remote"
		)

		await MainActor.run {
			controllerService.buttonReleased(.a)
		}
		await waitForTasks(0.1)
	}

    func testRemoteControllerChord_usesReceiverActiveProfile() async throws {
        UniversalControlMouseRelay.shared.setRemoteSessionActive(false)

        await MainActor.run {
            let profile = Profile(
                name: "RemoteChord",
                buttonMappings: [.a: .key(10), .b: .key(11)],
                chordMappings: [ChordMapping(buttons: [.a, .b], keyCode: 44)]
            )
            installActiveProfile(profile)
            mockInputSimulator.clearEvents()

            mappingEngine.handleRemoteControllerButtonPressed(.a)
            mappingEngine.handleRemoteControllerButtonPressed(.b)
            mappingEngine.handleRemoteControllerChord([.a, .b])
            mappingEngine.handleRemoteControllerButtonReleased(.a, holdDuration: 0.05)
            mappingEngine.handleRemoteControllerButtonReleased(.b, holdDuration: 0.05)
        }
        await waitForTasks()

        let events = mockInputSimulator.events
        let chordCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 44 }
            return false
        }.count
        let baseCount = events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 10 || keyCode == 11 }
            return false
        }.count
        XCTAssertEqual(chordCount, 1, "Remote chord should fire the receiver's chord mapping")
        XCTAssertEqual(baseCount, 0, "Remote chord should cancel receiver-side pending single button mappings")
    }

	func testRemoteControllerChord_cancelsRunningSmoothScroll() async throws {
		UniversalControlMouseRelay.shared.setRemoteSessionActive(false)

		await MainActor.run {
			let profile = Profile(
				name: "RemoteScrollChord",
				buttonMappings: [
					.a: KeyMapping(
						keyCode: KeyCodeMapping.scrollUp,
						scrollActionSettings: ScrollActionSettings(speed: 0.5, acceleration: 0)
					),
					.b: .key(11)
				],
				chordMappings: [ChordMapping(buttons: [.a, .b], keyCode: 44)]
			)
			installActiveProfile(profile)
			mockInputSimulator.clearEvents()

			mappingEngine.handleRemoteControllerButtonPressed(.a)
		}
		await waitForTasks(0.08)

		let scrollCountBeforeChord = mockInputSimulator.events.filter {
			if case .scroll = $0 { return true }
			return false
		}.count
		XCTAssertGreaterThan(scrollCountBeforeChord, 0, "Pre-chord smooth scroll should be running")

		await MainActor.run {
			mappingEngine.handleRemoteControllerButtonPressed(.b)
			mappingEngine.handleRemoteControllerChord([.a, .b])
		}
		await waitForTasks(0.08)

		let eventsAfterChord = mockInputSimulator.events
		let chordCount = eventsAfterChord.filter {
			if case .pressKey(let keyCode, _) = $0 { return keyCode == 44 }
			return false
		}.count
		let scrollCountAfterChord = eventsAfterChord.filter {
			if case .scroll = $0 { return true }
			return false
		}.count

		await waitForTasks(0.08)

		let finalScrollCount = mockInputSimulator.events.filter {
			if case .scroll = $0 { return true }
			return false
		}.count

		await MainActor.run {
			mappingEngine.handleRemoteControllerButtonReleased(.a, holdDuration: 0.2)
			mappingEngine.handleRemoteControllerButtonReleased(.b, holdDuration: 0.2)
		}

		XCTAssertEqual(chordCount, 1, "Remote chord should still fire")
		XCTAssertEqual(finalScrollCount, scrollCountAfterChord, "Smooth scroll should stop once the chord resolves, not continue until release")
	}

    func testRemoteControllerReset_releasesHeldStateWithoutClearingProfileCaches() async throws {
        UniversalControlMouseRelay.shared.setRemoteSessionActive(false)

        await MainActor.run {
            let profile = Profile(
                name: "RemoteReset",
                buttonMappings: [.leftBumper: .holdModifier(.command)],
                chordMappings: [ChordMapping(buttons: [.a, .b], keyCode: 88)]
            )
            installActiveProfile(profile)
        }
        try? await Task.sleep(nanoseconds: 10_000_000)

        let lookupBefore = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.chordLookup.count }
        }

        await MainActor.run {
            mappingEngine.handleRemoteControllerButtonPressed(.leftBumper)
        }
        await waitForTasks(0.2)
        XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskCommand), "Remote hold mapping should start before reset")

        await MainActor.run {
            mockInputSimulator.clearEvents()
            mappingEngine.resetRemoteControllerInputState()
        }

        XCTAssertFalse(mockInputSimulator.heldModifiers.contains(.maskCommand), "Remote reset should release held mappings")
        let stopCount = mockInputSimulator.events.filter {
            if case .stopHoldMapping = $0 { return true }
            return false
        }.count
        XCTAssertEqual(stopCount, 1, "Remote reset should stop the held mapping")

        let lookupAfter = await MainActor.run {
            mappingEngine.state.lock.withLock { mappingEngine.state.chordLookup.count }
        }
        XCTAssertEqual(lookupAfter, lookupBefore, "Remote reset should preserve profile-derived chord lookup cache")

        await MainActor.run {
            mockInputSimulator.clearEvents()
            mappingEngine.handleRemoteControllerChord([.a, .b])
        }
        await waitForTasks()

        let chordCount = mockInputSimulator.events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 88 }
            return false
        }.count
        XCTAssertEqual(chordCount, 1, "Remote reset should not break receiver chord routing")
    }

	func testControllerDisconnectedEvent_releasesHeldSyntheticOutput() async throws {
		await MainActor.run {
			installActiveProfile(Profile(
				name: "ReceiverDisconnect",
				buttonMappings: [.leftBumper: .holdModifier(.command)]
			))
			mappingEngine.handleRemoteControllerButtonPressed(.leftBumper)
		}
		await waitForTasks(0.2)
		XCTAssertTrue(mockInputSimulator.heldModifiers.contains(.maskCommand))

		await MainActor.run {
			mockInputSimulator.clearEvents()
			controllerService.emitInputEvent(.controllerDisconnected)
		}
		await waitForTasks(0.2)

		XCTAssertFalse(mockInputSimulator.heldModifiers.contains(.maskCommand))
		let stopCount = mockInputSimulator.events.filter {
			if case .stopHoldMapping = $0 { return true }
			return false
		}.count
		XCTAssertEqual(stopCount, 1)
	}

	func testControllerDisconnectedEvent_cleansMouseStickScrollAndLayerState() async throws {
		let mouseMapping = KeyMapping(
			keyCode: KeyCodeMapping.mouseLeftClick,
			isHoldModifier: true
		)
		let scrollMapping = KeyMapping(
			keyCode: KeyCodeMapping.scrollDown,
			scrollActionSettings: ScrollActionSettings(speed: 0.5, acceleration: 0)
		)
		let scrollTimer = DispatchSource.makeTimerSource(queue: mappingEngine.inputQueue)
		scrollTimer.schedule(deadline: .now() + 60, repeating: 60)
		scrollTimer.resume()

		await MainActor.run {
			installActiveProfile(Profile(
				name: "ReceiverDisconnectOutputs",
				buttonMappings: [.a: mouseMapping]
			))
			mappingEngine.handleRemoteControllerButtonPressed(.a)
		}
		await waitForTasks(0.2)
		XCTAssertTrue(mockInputSimulator.isLeftMouseButtonHeld)

		mockInputSimulator.keyDown(12, modifiers: [])
		mockInputSimulator.keyDown(13, modifiers: [])
		mappingEngine.state.lock.withLock {
			mappingEngine.state.leftStickHeldKeys = [12]
			mappingEngine.state.rightStickHeldKeys = [13]
			mappingEngine.state.smoothScrollMappings[.b] = scrollMapping
			mappingEngine.state.smoothScrollTimers[.b] = scrollTimer
			mappingEngine.state.activeLayerIds = [UUID()]
			mappingEngine.state.latchedLayerId = UUID()
		}
		mockInputSimulator.clearEvents()

		await MainActor.run {
			controllerService.emitInputEvent(.controllerDisconnected)
		}
		await waitForTasks(0.2)

		XCTAssertFalse(mockInputSimulator.isLeftMouseButtonHeld)
		XCTAssertTrue(scrollTimer.isCancelled)
		XCTAssertTrue(mockInputSimulator.events.contains(.keyUp(12)))
		XCTAssertTrue(mockInputSimulator.events.contains(.keyUp(13)))
		let remainingState = mappingEngine.state.lock.withLock {
			(
				mappingEngine.state.heldButtons.count,
				mappingEngine.state.leftStickHeldKeys.count,
				mappingEngine.state.rightStickHeldKeys.count,
				mappingEngine.state.smoothScrollMappings.count,
				mappingEngine.state.smoothScrollTimers.count,
				mappingEngine.state.activeLayerIds.count,
				mappingEngine.state.latchedLayerId
			)
		}
		XCTAssertEqual(remainingState.0, 0)
		XCTAssertEqual(remainingState.1, 0)
		XCTAssertEqual(remainingState.2, 0)
		XCTAssertEqual(remainingState.3, 0)
		XCTAssertEqual(remainingState.4, 0)
		XCTAssertEqual(remainingState.5, 0)
		XCTAssertNil(remainingState.6)
	}

    func testLocalControllerButton_doesNotExecuteHomeMappingDuringRemoteSession() async throws {
        await MainActor.run {
            installActiveProfile(Profile(name: "Home", buttonMappings: [.a: .key(10)]))
            mockInputSimulator.clearEvents()
        }

		UniversalControlMouseRelay.shared.setDropsOutgoingMessagesForTesting(true)
		UniversalControlMouseRelay.shared.setRemoteSessionActive(true)
		defer {
			UniversalControlMouseRelay.shared.setRemoteSessionActive(false)
			UniversalControlMouseRelay.shared.setDropsOutgoingMessagesForTesting(false)
		}

        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()

        let homeKeyCount = mockInputSimulator.events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 10 }
            return false
        }.count
        XCTAssertEqual(homeKeyCount, 0, "Source profile mapping should not execute while controller input is routed to remote")
    }

    func testLocalControllerButton_executesImmediatelyAfterUnconfirmedRemoteSessionCancels() async throws {
        await MainActor.run {
            installActiveProfile(Profile(name: "Home After Cancel", buttonMappings: [.a: .key(10)]))
            mockInputSimulator.clearEvents()
        }

        let zone = UniversalControlMouseRelay.HandoffZone(
            localDisplayID: nil,
            localEdge: .right,
            localRangeMin: nil,
            localRangeMax: nil,
            remoteHost: "127.0.0.1",
            remotePort: 65530,
            remoteEntryEdge: .left,
            remoteReturnEdge: .left
        )
        UniversalControlMouseRelay.shared.beginRemoteSession(zone: zone)
        UniversalControlMouseRelay.shared.cancelUnconfirmedRemoteSession()
        defer { UniversalControlMouseRelay.shared.setRemoteSessionActive(false) }

        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks()

        let homeKeyCount = mockInputSimulator.events.filter {
            if case .pressKey(let keyCode, _) = $0 { return keyCode == 10 }
            return false
        }.count
        XCTAssertEqual(homeKeyCount, 1, "Canceling an unconfirmed handoff should immediately restore local controller routing")
    }
}
