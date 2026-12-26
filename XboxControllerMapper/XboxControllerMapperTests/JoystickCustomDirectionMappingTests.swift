import XCTest
import CoreGraphics
@testable import ControllerKeys

final class JoystickCustomDirectionMappingTests: XCTestCase {
    private var controllerService: ControllerService!
    private var profileManager: ProfileManager!
    private var appMonitor: AppMonitor!
    private var mockInputSimulator: MockInputSimulator!
    private var mappingEngine: MappingEngine!
    private var testConfigDirectory: URL!

    override func setUp() async throws {
        testConfigDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("controllerkeys-custom-joystick-\(UUID().uuidString)", isDirectory: true)

        await MainActor.run {
            controllerService = ControllerService(enableHardwareMonitoring: false)
            controllerService.chordWindow = 0.03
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
        await waitForTasks(0.1)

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

    func testResolver_fourWayDiagonalChoosesDominantAxis() {
        let directions = JoystickDirectionResolver.activeDirections(
            stick: CGPoint(x: 0.45, y: 0.9),
            deadzone: 0.1,
            horizontalSliceSize: 13.0 / 15.0,
            verticalSliceSize: 13.0 / 15.0,
            invertY: false
        )

        XCTAssertEqual(directions, [.up], "4-way custom mode should pick one dominant cardinal direction")
    }

    func testResolver_betweenSliceGapSuppressesDiagonalInput() {
        let directions = JoystickDirectionResolver.activeDirections(
            stick: CGPoint(x: 0.8, y: 0.8),
            deadzone: 0.1,
            horizontalSliceSize: 0.6,
            verticalSliceSize: 0.6,
            invertY: false
        )

        XCTAssertEqual(directions, [], "Between-slice deadzones should leave diagonal input neutral in 4-way custom mode")
    }

    func testResolver_smallHorizontalAndLargeVerticalSlicesCanSelectUpAtDiagonalEdge() {
        let directions = JoystickDirectionResolver.activeDirections(
            stick: CGPoint(x: 0.8, y: 0.8),
            deadzone: 0.1,
            horizontalSliceSize: 0.2,
            verticalSliceSize: 1.0,
            invertY: false
        )

        XCTAssertEqual(directions, [.up], "Vertical slices should be able to be larger than horizontal slices")
    }

    func testResolver_largeHorizontalAndSmallVerticalSlicesCanSelectRightAtDiagonalEdge() {
        let directions = JoystickDirectionResolver.activeDirections(
            stick: CGPoint(x: 0.8, y: 0.8),
            deadzone: 0.1,
            horizontalSliceSize: 1.0,
            verticalSliceSize: 0.2,
            invertY: false
        )

        XCTAssertEqual(directions, [.right], "Horizontal slices should be able to be larger than vertical slices")
    }

    func testResolver_wideSliceSizesStillAllowClearCardinalInput() {
        let directions = JoystickDirectionResolver.activeDirections(
            stick: CGPoint(x: 0.1, y: 0.9),
            deadzone: 0.1,
            horizontalSliceSize: 0.2,
            verticalSliceSize: 0.2,
            invertY: false
        )

        XCTAssertEqual(directions, [.up], "Small slices should still allow clear cardinal input near the stick axis")
    }

    func testAxisResolverAllowsIndependentWasdStyleDirections() {
        let directions = JoystickDirectionResolver.activeAxisDirections(
            stick: CGPoint(x: 0.9, y: 0.9),
            deadzone: 0.1,
            invertY: false
        )

        XCTAssertEqual(directions, [.up, .right], "WASD/arrows should expose one direction per active axis")
    }

	func testAxisResolverHonorsInvertY() {
        let directions = JoystickDirectionResolver.activeAxisDirections(
            stick: CGPoint(x: 0, y: 0.9),
            deadzone: 0.1,
            invertY: true
        )

		XCTAssertEqual(directions, [.down], "Invert Y should flip the virtual direction just like the emitted key")
	}

	func testResolver_eightWayCentersEmitOneDistinctDirection() {
		let samples: [(CGPoint, JoystickDirection)] = [
			(CGPoint(x: 0, y: 1), .up),
			(CGPoint(x: 1, y: 1), .upRight),
			(CGPoint(x: 1, y: 0), .right),
			(CGPoint(x: 1, y: -1), .downRight),
			(CGPoint(x: 0, y: -1), .down),
			(CGPoint(x: -1, y: -1), .downLeft),
			(CGPoint(x: -1, y: 0), .left),
			(CGPoint(x: -1, y: 1), .upLeft)
		]

		for (stick, expected) in samples {
			XCTAssertEqual(
				JoystickDirectionResolver.activeEightWayDirections(
					stick: stick,
					deadzone: 0.1,
					invertY: false
				),
				[expected]
			)
		}
	}

	func testResolver_eightWayHysteresisStabilizesSectorBoundary() {
		XCTAssertEqual(
			JoystickDirectionResolver.activeEightWayDirections(
				stick: CGPoint(x: 0.9, y: 0.4),
				deadzone: 0.1,
				invertY: false,
				previousDirection: .right
			),
			[.right],
			"A held sector should survive five degrees beyond its ordinary boundary"
		)
		XCTAssertEqual(
			JoystickDirectionResolver.activeEightWayDirections(
				stick: CGPoint(x: 0.9, y: 0.48),
				deadzone: 0.1,
				invertY: false,
				previousDirection: .right
			),
			[.upRight],
			"Moving beyond the hysteresis buffer should select the adjacent sector"
		)
	}

	func testChordSequenceDirectionButtonsAreAvailableOnlyForCustomMode() {
        var customSettings = JoystickSettings.default
        customSettings.leftStick.mode = .custom
        customSettings.rightStick.mode = .custom

        XCTAssertEqual(
            customSettings.chordSequenceJoystickDirectionButtons(side: .left),
            [.leftStickUp, .leftStickLeft, .leftStickRight, .leftStickDown],
            "Custom left stick should expose selectable virtual directions in chord/sequence editors"
        )
		XCTAssertEqual(
			customSettings.chordSequenceJoystickDirectionButtons(side: .right),
            [.rightStickUp, .rightStickLeft, .rightStickRight, .rightStickDown],
			"Custom right stick should expose selectable virtual directions in chord/sequence editors"
		)

		customSettings.leftStick.customDirectionLayout = .eightWay
		XCTAssertEqual(
			customSettings.chordSequenceJoystickDirectionButtons(side: .left),
			[
				.leftStickUpLeft, .leftStickUp, .leftStickUpRight,
				.leftStickLeft, .leftStickRight,
				.leftStickDownLeft, .leftStickDown, .leftStickDownRight
			],
			"Eight-way custom sticks should expose diagonal virtual directions in chord/sequence editors"
		)

        for mode in [StickMode.none, .mouse, .scroll, .wasdKeys, .arrowKeys] {
            var settings = JoystickSettings.default
            settings.leftStick.mode = mode
            settings.rightStick.mode = mode

            XCTAssertTrue(settings.chordSequenceJoystickDirectionButtons(side: .left).isEmpty)
            XCTAssertTrue(settings.chordSequenceJoystickDirectionButtons(side: .right).isEmpty)
        }
    }

	func testDefaultCustomTuningLeavesUsableCardinalSlicesAndDiagonalGaps() {
		let settings = JoystickSettings.default

		XCTAssertEqual(settings.leftStick.customDirectionLayout, .fourWay)
		XCTAssertEqual(settings.rightStick.customDirectionLayout, .fourWay)
        XCTAssertEqual(settings.leftStick.customHorizontalSliceSize, 0.75, accuracy: 0.0001)
        XCTAssertEqual(settings.leftStick.customVerticalSliceSize, 0.75, accuracy: 0.0001)
        XCTAssertEqual(settings.leftStick.customDeadzone, 0.22, accuracy: 0.0001)
        XCTAssertEqual(settings.rightStick.customHorizontalSliceSize, 0.75, accuracy: 0.0001)
        XCTAssertEqual(settings.rightStick.customVerticalSliceSize, 0.75, accuracy: 0.0001)
        XCTAssertEqual(settings.rightStick.customDeadzone, 0.22, accuracy: 0.0001)
        XCTAssertEqual(settings.leftStick.mouseDeadzone, 0.15, accuracy: 0.0001)
        XCTAssertEqual(settings.rightStick.scrollDeadzone, 0.15, accuracy: 0.0001)

        XCTAssertEqual(
            JoystickDirectionResolver.activeButtons(stick: CGPoint(x: 0, y: 0.9), side: .left, tuning: settings.leftStick),
            [.leftStickUp],
            "Default custom tuning should still make clear cardinal input easy"
        )
        XCTAssertEqual(
            JoystickDirectionResolver.activeButtons(stick: CGPoint(x: 0.8, y: 0.8), side: .left, tuning: settings.leftStick),
            [],
            "Default custom tuning should leave a diagonal deadzone between slices"
        )
        XCTAssertEqual(
            JoystickDirectionResolver.activeButtons(stick: CGPoint(x: 0.18, y: 0), side: .left, tuning: settings.leftStick),
            [],
            "Default custom tuning should ignore small center drift"
        )
        XCTAssertEqual(
            JoystickDirectionResolver.activeDirections(
                stick: CGPoint(x: 0, y: 0.9),
                deadzone: settings.leftStick.customDeadzone,
                horizontalSliceSize: settings.leftStick.customHorizontalSliceSize,
                verticalSliceSize: settings.leftStick.customVerticalSliceSize,
                invertY: settings.leftStick.invertMouseY
            ),
            [.up],
            "Default custom tuning should still make clear cardinal input easy"
        )
    }

	func testDecodedCustomTuningUsesNewDefaultsWhenFieldsAreMissing() throws {
		let settings = try JSONDecoder().decode(JoystickSettings.self, from: Data("{}".utf8))

		XCTAssertEqual(settings.leftStick.customDirectionLayout, .fourWay)
		XCTAssertEqual(settings.rightStick.customDirectionLayout, .fourWay)
        XCTAssertEqual(settings.leftStick.customHorizontalSliceSize, 0.75, accuracy: 0.0001)
        XCTAssertEqual(settings.leftStick.customVerticalSliceSize, 0.75, accuracy: 0.0001)
        XCTAssertEqual(settings.leftStick.customDeadzone, 0.22, accuracy: 0.0001)
        XCTAssertEqual(settings.rightStick.customHorizontalSliceSize, 0.75, accuracy: 0.0001)
        XCTAssertEqual(settings.rightStick.customVerticalSliceSize, 0.75, accuracy: 0.0001)
		XCTAssertEqual(settings.rightStick.customDeadzone, 0.22, accuracy: 0.0001)
	}

	func testEightWayLayoutSurvivesCodableRoundTrip() throws {
		var settings = JoystickSettings.default
		settings.leftStick.customDirectionLayout = .eightWay

		let data = try JSONEncoder().encode(settings)
		let decoded = try JSONDecoder().decode(JoystickSettings.self, from: data)

		XCTAssertEqual(decoded.leftStick.customDirectionLayout, .eightWay)
		XCTAssertEqual(decoded.rightStick.customDirectionLayout, .fourWay)
	}

    func testCustomLeftStickDirectionStartsAndStopsHoldMapping() async throws {
        await MainActor.run {
            var profile = Profile(name: "Custom Left Stick", buttonMappings: [
                .leftStickUp: holdMapping(10)
            ])
            profile.joystickSettings.leftStick.mode = .custom
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
        }
        await waitForTasks(0.2) { self.startHoldCount(for: 10) >= 1 && self.controllerService.activeButtons.contains(.leftStickUp) }

        XCTAssertEqual(startHoldCount(for: 10), 1, "Entering Left Stick Up should press the mapped virtual button once")
        let upIsActive = await isActiveButton(.leftStickUp)
        XCTAssertTrue(upIsActive, "Virtual direction should appear active for UI highlighting")

        await MainActor.run {
            controllerService.setLeftStickForTesting(.zero)
        }
        await waitForTasks(0.2) { self.stopHoldCount(for: 10) >= 1 && !self.controllerService.activeButtons.contains(.leftStickUp) }

        XCTAssertEqual(stopHoldCount(for: 10), 1, "Returning to center should release the mapped virtual button")
        let upCleared = await isActiveButton(.leftStickUp)
        XCTAssertFalse(upCleared, "Virtual direction should clear when centered")
    }

	func testCustomWasdPresetSupportsDiagonalMovement() async throws {
		await MainActor.run {
			var mappings: [ControllerButton: KeyMapping] = [:]
			StickDirectionPreset.wasd.apply(to: &mappings, side: .left)

			var profile = Profile(name: "Custom WASD Movement", buttonMappings: mappings)
			profile.joystickSettings.leftStick.mode = .custom
			profile.joystickSettings.leftStick.customDeadzone = 0.1
			installActiveProfile(profile)
			controllerService.isConnected = true
		}
		await waitForTasks(0.12)

		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: 0.9, y: 0.9))
		}
		await waitForTasks(0.2) { self.startHoldCount(for: KeyCodeMapping.keyW) >= 1 && self.startHoldCount(for: KeyCodeMapping.keyD) >= 1 && self.controllerService.activeButtons.contains(.leftStickUp) && self.controllerService.activeButtons.contains(.leftStickRight) }

		XCTAssertEqual(startHoldCount(for: KeyCodeMapping.keyW), 1, "Diagonal up-right should press W")
		XCTAssertEqual(startHoldCount(for: KeyCodeMapping.keyD), 1, "Diagonal up-right should press D")
		let upIsActive = await isActiveButton(.leftStickUp)
		let rightIsActive = await isActiveButton(.leftStickRight)
		XCTAssertTrue(upIsActive)
		XCTAssertTrue(rightIsActive)
	}

	func testCustomHeldKeyDirectionsSupportDiagonalMovementOutsidePresets() async throws {
		await MainActor.run {
			let mappings: [ControllerButton: KeyMapping] = [
				.leftStickUp: holdMapping(KeyCodeMapping.keyI),
				.leftStickLeft: holdMapping(KeyCodeMapping.keyJ),
				.leftStickDown: holdMapping(KeyCodeMapping.keyK),
				.leftStickRight: holdMapping(KeyCodeMapping.keyL)
			]

			var profile = Profile(name: "Custom IJKL Movement", buttonMappings: mappings)
			profile.joystickSettings.leftStick.mode = .custom
			profile.joystickSettings.leftStick.customDeadzone = 0.1
			installActiveProfile(profile)
			controllerService.isConnected = true
		}
		await waitForTasks(0.12)

		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: 0.9, y: 0.9))
		}
		await waitForTasks(0.2) { self.startHoldCount(for: KeyCodeMapping.keyI) >= 1 && self.startHoldCount(for: KeyCodeMapping.keyL) >= 1 && self.controllerService.activeButtons.contains(.leftStickUp) && self.controllerService.activeButtons.contains(.leftStickRight) }

		XCTAssertEqual(startHoldCount(for: KeyCodeMapping.keyI), 1, "Diagonal up-right should press the custom Up key")
		XCTAssertEqual(startHoldCount(for: KeyCodeMapping.keyL), 1, "Diagonal up-right should press the custom Right key")
		XCTAssertEqual(startHoldCount(for: KeyCodeMapping.keyJ), 0, "Diagonal up-right should not press Left")
		XCTAssertEqual(startHoldCount(for: KeyCodeMapping.keyK), 0, "Diagonal up-right should not press Down")
		let upIsActive = await isActiveButton(.leftStickUp)
		let rightIsActive = await isActiveButton(.leftStickRight)
		XCTAssertTrue(upIsActive)
		XCTAssertTrue(rightIsActive)
	}

	func testCustomEightWayDiagonalTriggersOnlyDedicatedAction() async throws {
		await MainActor.run {
			var profile = Profile(name: "Eight-Way Actions", buttonMappings: [
				.leftStickUp: holdMapping(10),
				.leftStickRight: holdMapping(11),
				.leftStickUpRight: holdMapping(12)
			])
			profile.joystickSettings.leftStick.mode = .custom
			profile.joystickSettings.leftStick.customDirectionLayout = .eightWay
			profile.joystickSettings.leftStick.customDeadzone = 0.1
			installActiveProfile(profile)
			controllerService.isConnected = true
		}
		await waitForTasks(0.12)

		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: 0.9, y: 0.9))
		}
		await waitForTasks(0.2) { self.startHoldCount(for: 12) >= 1 && self.controllerService.activeButtons.contains(.leftStickUpRight) }

		XCTAssertEqual(startHoldCount(for: 12), 1)
		XCTAssertEqual(startHoldCount(for: 10), 0, "Eight-way diagonal input must not also trigger Up")
		XCTAssertEqual(startHoldCount(for: 11), 0, "Eight-way diagonal input must not also trigger Right")
		let diagonalIsActive = await isActiveButton(.leftStickUpRight)
		let upIsActive = await isActiveButton(.leftStickUp)
		let rightIsActive = await isActiveButton(.leftStickRight)
		XCTAssertTrue(diagonalIsActive)
		XCTAssertFalse(upIsActive)
		XCTAssertFalse(rightIsActive)
	}

	func testCustomEightWayDirectionHoldsShiftUntilStickReturnsToCenter() async throws {
		await MainActor.run {
			var profile = Profile(
				name: "Photoshop Shift",
				buttonMappings: [
					.leftStickUpRight: KeyMapping(
						keyCode: KeyCodeMapping.shift,
						isHoldModifier: true
					)
				]
			)
			profile.joystickSettings.leftStick.mode = .custom
			profile.joystickSettings.leftStick.customDirectionLayout = .eightWay
			profile.joystickSettings.leftStick.customDeadzone = 0.1
			installActiveProfile(profile)
			controllerService.isConnected = true
		}
		await waitForTasks(0.12)

		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: 0.9, y: 0.9))
		}
		await waitForTasks(0.2) { self.startHoldCount(for: KeyCodeMapping.shift) >= 1 }

		XCTAssertTrue(
			mockInputSimulator.getHeldModifiers().contains(.maskShift),
			"Entering the mapped direction must keep Shift active for a concurrent pen stroke"
		)
		XCTAssertEqual(startHoldCount(for: KeyCodeMapping.shift), 1)

		await MainActor.run {
			controllerService.setLeftStickForTesting(.zero)
		}
		await waitForTasks(0.2) { self.stopHoldCount(for: KeyCodeMapping.shift) >= 1 }

		XCTAssertFalse(
			mockInputSimulator.getHeldModifiers().contains(.maskShift),
			"Centering the stick must release Shift"
		)
		XCTAssertEqual(stopHoldCount(for: KeyCodeMapping.shift), 1)
	}

	func testCustomScrollAndPageKeysUseDifferentDirectionalThresholds() async {
		await MainActor.run {
			var profile = Profile(name: "Scroll and page", buttonMappings: [
				.leftStickUp: KeyMapping(keyCode: KeyCodeMapping.scrollUp),
				.leftStickRight: KeyMapping(keyCode: 121, isHoldModifier: true)
			])
			profile.joystickSettings.leftStick.mode = .custom
			profile.joystickSettings.leftStick.customDeadzone = 0.25
			profile.joystickSettings.leftStick.cardinalDeadzones = ["up": 0.15, "right": 0.35]
			profile.joystickSettings.leftStick.scrollSensitivity = 1
			profile.joystickSettings.leftStick.scrollAcceleration = 0
			installActiveProfile(profile)
			controllerService.isConnected = true
		}
		await waitForTasks(0.12)

		await MainActor.run { controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.2)) }
		await waitForTasks(0.2) { self.scrollEvents().contains { $0.dy > 0 } }
		XCTAssertTrue(scrollEvents().contains { $0.dy > 0 })

		await MainActor.run { controllerService.setLeftStickForTesting(CGPoint(x: 0.2, y: 0)) }
		await waitForTasks(0.12)
		XCTAssertEqual(startHoldCount(for: 121), 0)

		await MainActor.run { controllerService.setLeftStickForTesting(CGPoint(x: 0.4, y: 0)) }
		await waitForTasks(0.12) { self.startHoldCount(for: 121) >= 1 }
		XCTAssertEqual(startHoldCount(for: 121), 1)
	}

	func testCustomDirectionScrollRepeatsWhileStickHeldAndStopsAtCenter() async throws {
		await MainActor.run {
			var profile = Profile(name: "Custom Scroll Direction", buttonMappings: [
				.leftStickUp: KeyMapping(keyCode: KeyCodeMapping.scrollUp),
				.leftStickLeft: KeyMapping(keyCode: KeyCodeMapping.scrollLeft)
			])
			profile.joystickSettings.leftStick.mode = .custom
			profile.joystickSettings.leftStick.customDeadzone = 0.1
			profile.joystickSettings.leftStick.scrollAcceleration = 0
			installActiveProfile(profile)
			controllerService.isConnected = true
		}
		await waitForTasks(0.12)

		mockInputSimulator.clearEvents()
		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
		}
		await waitForTasks(0.2) { self.scrollEvents().filter { $0.dy > 0 && $0.dx == 0 }.count >= 2 }

		let verticalScrolls = scrollEvents().filter { $0.dy > 0 && $0.dx == 0 }
		XCTAssertGreaterThanOrEqual(verticalScrolls.count, 2, "Holding a custom Scroll Up direction should emit continuously")

		mockInputSimulator.clearEvents()
		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: -0.9, y: 0))
		}
		await waitForTasks(0.2) { self.scrollEvents().filter { $0.dx > 0 && $0.dy == 0 }.count >= 2 }

		let horizontalScrolls = scrollEvents().filter { $0.dx > 0 && $0.dy == 0 }
		XCTAssertGreaterThanOrEqual(horizontalScrolls.count, 2, "Holding a custom Scroll Left direction should emit continuously")

		mockInputSimulator.clearEvents()
		await MainActor.run {
			controllerService.setLeftStickForTesting(.zero)
		}
		await waitForTasks(0.08) { !self.controllerService.activeButtons.contains(.leftStickLeft) }
		mockInputSimulator.clearEvents()
		await waitForTasks(0.18)

		XCTAssertEqual(scrollEvents().count, 0, "Centering the stick should stop custom direction scrolling")
	}

	func testCustomDirectionScrollUsesScrollSensitivity() async throws {
		await MainActor.run {
			var lowSensitivityProfile = Profile(name: "Low Scroll Sensitivity", buttonMappings: [
				.leftStickUp: KeyMapping(keyCode: KeyCodeMapping.scrollUp)
			])
			lowSensitivityProfile.joystickSettings.leftStick.mode = .custom
			lowSensitivityProfile.joystickSettings.leftStick.customDeadzone = 0.1
			lowSensitivityProfile.joystickSettings.leftStick.scrollSensitivity = 0
			lowSensitivityProfile.joystickSettings.leftStick.scrollAcceleration = 0
			installActiveProfile(lowSensitivityProfile)
			controllerService.isConnected = true
		}
		await waitForTasks(0.12)

		mockInputSimulator.clearEvents()
		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
		}
		await waitForTasks(0.16) { self.scrollEvents().contains { $0.dy > 0 } }
		let lowMax = scrollEvents().map(\.dy).max() ?? 0

		await MainActor.run {
			controllerService.setLeftStickForTesting(.zero)
		}
		await waitForTasks(0.12) { !self.controllerService.activeButtons.contains(.leftStickUp) }

		await MainActor.run {
			var highSensitivityProfile = Profile(name: "High Scroll Sensitivity", buttonMappings: [
				.leftStickUp: KeyMapping(keyCode: KeyCodeMapping.scrollUp)
			])
			highSensitivityProfile.joystickSettings.leftStick.mode = .custom
			highSensitivityProfile.joystickSettings.leftStick.customDeadzone = 0.1
			highSensitivityProfile.joystickSettings.leftStick.scrollSensitivity = 1
			highSensitivityProfile.joystickSettings.leftStick.scrollAcceleration = 0
			installActiveProfile(highSensitivityProfile)
		}
		await waitForTasks(0.12)

		mockInputSimulator.clearEvents()
		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
		}
		await waitForTasks(0.16) { self.scrollEvents().contains { $0.dy > 0 } }
		let highMax = scrollEvents().map(\.dy).max() ?? 0

		XCTAssertGreaterThan(lowMax, 0, "Low sensitivity should still produce scroll output")
		XCTAssertGreaterThan(highMax, lowMax * 10, "Custom direction scrolling should respect scroll sensitivity")
	}

	func testCustomDirectionScrollUsesPerActionSettingsWhenPresent() async throws {
		await MainActor.run {
			var profile = Profile(name: "Per-Action Scroll Sensitivity", buttonMappings: [
				.leftStickUp: KeyMapping(
					keyCode: KeyCodeMapping.scrollUp,
					scrollActionSettings: ScrollActionSettings(speed: 1, acceleration: 0)
				)
			])
			profile.joystickSettings.leftStick.mode = .custom
			profile.joystickSettings.leftStick.customDeadzone = 0.1
			profile.joystickSettings.leftStick.scrollSensitivity = 0
			profile.joystickSettings.leftStick.scrollAcceleration = 0
			installActiveProfile(profile)
			controllerService.isConnected = true
		}
		await waitForTasks(0.12)

		mockInputSimulator.clearEvents()
		await MainActor.run {
			controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
		}
		await waitForTasks(0.16) { self.scrollEvents().contains { $0.dy > 0 } }

		let maxScroll = scrollEvents().map(\.dy).max() ?? 0
		XCTAssertGreaterThan(maxScroll, 10, "Per-action scroll speed should override the profile's low global scroll sensitivity")
	}

    func testCustomLeftStickDirectionCanCompleteChord() async throws {
        await MainActor.run {
            controllerService.chordWindow = 1  // Room for a slow machine between the stick and the button.
            var profile = Profile(
                name: "Custom Direction Chord",
                chordMappings: [
                    ChordMapping(buttons: [.leftStickUp, .a], keyCode: 42)
                ]
            )
            profile.joystickSettings.leftStick.mode = .custom
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
        }
        await waitForTasks(0.05) { self.controllerService.activeButtons.contains(.leftStickUp) }
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks(0.3) { self.pressKeyCount(for: 42) >= 1 }

        XCTAssertEqual(pressKeyCount(for: 42), 1, "Custom stick direction should participate in chords")
    }

    func testWasdLeftStickDoesNotEmitVirtualDirectionButtons() async throws {
        await MainActor.run {
            controllerService.chordWindow = 0.2
            var profile = Profile(
                name: "WASD Direction Chord",
                chordMappings: [
                    ChordMapping(buttons: [.leftStickUp, .a], keyCode: 43)
                ]
            )
            profile.joystickSettings.leftStick.mode = .wasdKeys
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
        }
        await waitForTasks(0.05) { self.keyDownCount(for: 13) >= 1 }

        let upIsActive = await isActiveButton(.leftStickUp)
        XCTAssertFalse(upIsActive, "WASD mode should emit real keys, not custom virtual direction buttons")
        XCTAssertGreaterThanOrEqual(keyDownCount(for: 13), 1, "WASD mode should keep its existing W key behavior")

        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks(0.3)

        XCTAssertEqual(pressKeyCount(for: 43), 0, "WASD stick movement should not complete virtual direction chords")
    }

    func testArrowRightStickDoesNotEmitVirtualDirectionButtons() async throws {
        await MainActor.run {
            var profile = Profile(
                name: "Arrow Direction Sequence",
                sequenceMappings: [
                    SequenceMapping(steps: [.rightStickLeft, .b], keyCode: 44)
                ]
            )
            profile.joystickSettings.rightStick.mode = .arrowKeys
            profile.joystickSettings.rightStick.scrollDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setRightStickForTesting(CGPoint(x: -0.9, y: 0))
        }
        await waitForTasks(0.14) { self.keyDownCount(for: 123) >= 1 }

        let leftIsActive = await isActiveButton(.rightStickLeft)
        XCTAssertFalse(leftIsActive, "Arrow mode should emit real keys, not custom virtual direction buttons")
        XCTAssertGreaterThanOrEqual(keyDownCount(for: 123), 1, "Arrow mode should keep its existing Left Arrow behavior")

        await MainActor.run {
            controllerService.setRightStickForTesting(.zero)
        }
        await waitForTasks(0.12)
        await MainActor.run {
            controllerService.buttonPressed(.b)
            controllerService.buttonReleased(.b)
        }
        await waitForTasks(0.25)

        XCTAssertEqual(pressKeyCount(for: 44), 0, "Arrow stick movement should not complete virtual direction sequences")
    }

    func testMouseModeDoesNotEmitJoystickDirectionButtonsForChords() async throws {
        await MainActor.run {
            var profile = Profile(
                name: "Mouse Direction Ignored",
                chordMappings: [
                    ChordMapping(buttons: [.leftStickUp, .a], keyCode: 45)
                ]
            )
            profile.joystickSettings.leftStick.mode = .mouse
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
        }
        await waitForTasks(0.14)
        let upIsActive = await isActiveButton(.leftStickUp)
        XCTAssertFalse(upIsActive, "Mouse mode should not expose joystick direction virtual buttons")

        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks(0.25)

        XCTAssertEqual(pressKeyCount(for: 45), 0, "Mouse stick movement should not complete joystick direction chords")
    }

    func testCustomSliceSizesSuppressBetweenSliceInput() async throws {
        await MainActor.run {
            var profile = Profile(name: "Custom Gap", buttonMappings: [
                .leftStickUp: holdMapping(10),
                .leftStickRight: holdMapping(11)
            ])
            profile.joystickSettings.leftStick.mode = .custom
            profile.joystickSettings.leftStick.customHorizontalSliceSize = 0.6
            profile.joystickSettings.leftStick.customVerticalSliceSize = 0.6
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0.9, y: 0.9))
        }
        await waitForTasks(0.2)

        XCTAssertEqual(startHoldCount(for: 10), 0, "Diagonal input should not leak into Up when the gap is wide")
        XCTAssertEqual(startHoldCount(for: 11), 0, "Diagonal input should not leak into Right when the gap is wide")
        let upIsActive = await isActiveButton(.leftStickUp)
        let rightIsActive = await isActiveButton(.leftStickRight)
        XCTAssertFalse(upIsActive)
        XCTAssertFalse(rightIsActive)
    }

    func testCustomVerticalSliceCanBeLargerThanHorizontalSlice() async throws {
        await MainActor.run {
            var profile = Profile(name: "Custom Vertical Slice", buttonMappings: [
                .leftStickUp: holdMapping(10),
                .leftStickRight: holdMapping(11)
            ])
            profile.joystickSettings.leftStick.mode = .custom
            profile.joystickSettings.leftStick.customHorizontalSliceSize = 0.2
            profile.joystickSettings.leftStick.customVerticalSliceSize = 1.0
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0.9, y: 0.9))
        }
        await waitForTasks(0.2) { self.startHoldCount(for: 10) >= 1 && self.controllerService.activeButtons.contains(.leftStickUp) }

        XCTAssertEqual(startHoldCount(for: 10), 1, "A larger vertical slice should capture the diagonal edge as Up")
        XCTAssertEqual(startHoldCount(for: 11), 0, "A small horizontal slice should not leak into Right")
        let upIsActive = await isActiveButton(.leftStickUp)
        let rightIsActive = await isActiveButton(.leftStickRight)
        XCTAssertTrue(upIsActive)
        XCTAssertFalse(rightIsActive)
    }

    func testCustomDirectionTransitionsReleaseOldDirectionBeforePressingNewOne() async throws {
        await MainActor.run {
            var profile = Profile(name: "Custom Transition", buttonMappings: [
                .leftStickUp: holdMapping(10),
                .leftStickRight: holdMapping(11)
            ])
            profile.joystickSettings.leftStick.mode = .custom
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
        }
        await waitForTasks(0.18) { self.startHoldCount(for: 10) >= 1 }
        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0.9, y: 0))
        }
        await waitForTasks(0.22) { self.startHoldCount(for: 11) >= 1 && self.controllerService.activeButtons.contains(.leftStickRight) && !self.controllerService.activeButtons.contains(.leftStickUp) }

        let events = mockInputSimulator.events
        let upStopIndex = firstStopHoldIndex(for: 10, in: events)
        let rightStartIndex = firstStartHoldIndex(for: 11, in: events)

        XCTAssertNotNil(upStopIndex, "Leaving Up should stop the old hold mapping")
        XCTAssertNotNil(rightStartIndex, "Entering Right should start the new hold mapping")
        XCTAssertLessThan(upStopIndex!, rightStartIndex!, "Old direction must release before the new direction presses")
        let upIsStillActive = await isActiveButton(.leftStickUp)
        let rightIsActive = await isActiveButton(.leftStickRight)
        XCTAssertFalse(upIsStillActive)
        XCTAssertTrue(rightIsActive)
    }

    func testCustomDirectionMappingUsesActiveLayerOverride() async throws {
        await MainActor.run {
            let layer = Layer(
                name: "Layer",
                activatorButton: .leftBumper,
                buttonMappings: [.leftStickUp: holdMapping(21)]
            )
            var profile = Profile(
                name: "Layer Override",
                buttonMappings: [.leftStickUp: holdMapping(20)],
                layers: [layer]
            )
            profile.joystickSettings.leftStick.mode = .custom
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.buttonPressed(.leftBumper)
        }
        await waitForTasks(0.12) { self.controllerService.activeButtons.contains(.leftBumper) }
        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
        }
        await waitForTasks(0.2) { self.startHoldCount(for: 21) >= 1 }

        XCTAssertEqual(startHoldCount(for: 21), 1, "Active layer should override the base custom direction mapping")
        XCTAssertEqual(startHoldCount(for: 20), 0, "Base custom direction mapping should not fire while layer override exists")
    }

    func testJoystickDirectionCanActAsLayerActivator() async throws {
        await MainActor.run {
            let layer = Layer(
                name: "Stick Layer",
                activatorButton: .leftStickUp,
                buttonMappings: [.a: .key(30)]
            )
            var profile = Profile(
                name: "Direction Activator",
                buttonMappings: [.a: .key(31)],
                layers: [layer]
            )
            profile.joystickSettings.leftStick.mode = .custom
            profile.joystickSettings.leftStick.mouseDeadzone = 0.1
            installActiveProfile(profile)
            controllerService.isConnected = true
        }
        await waitForTasks(0.12)

        await MainActor.run {
            controllerService.setLeftStickForTesting(CGPoint(x: 0, y: 0.9))
        }
        await waitForTasks(0.18) { self.controllerService.activeButtons.contains(.leftStickUp) }
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks(0.2) { self.pressKeyCount(for: 30) >= 1 }

        XCTAssertEqual(pressKeyCount(for: 30), 1, "Holding a custom stick direction should activate its layer")
        XCTAssertEqual(pressKeyCount(for: 31), 0, "Base mapping should not fire while the direction-activated layer is active")

        await MainActor.run {
            mockInputSimulator.clearEvents()
            controllerService.setLeftStickForTesting(.zero)
        }
        await waitForTasks(0.2) { !self.controllerService.activeButtons.contains(.leftStickUp) }
        await MainActor.run {
            controllerService.buttonPressed(.a)
            controllerService.buttonReleased(.a)
        }
        await waitForTasks(0.2) { self.pressKeyCount(for: 31) >= 1 }

        XCTAssertEqual(pressKeyCount(for: 31), 1, "Centering the stick should deactivate the direction-activated layer")
    }

    private func waitForTasks(_ delay: TimeInterval = 0.25) async {
        await Task.yield()
        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        await drainInputQueues(controllerService, mappingEngine)
        await Task.yield()
    }

    /// Waits `delay`, so anything extra shows up too, then as long as a slow machine
    /// needs to reach `condition`. The assertions that follow report a timeout.
    @MainActor
    private func waitForTasks(_ delay: TimeInterval, until condition: @MainActor () -> Bool) async {
        await waitForTasks(delay)
        let deadline = Date().addingTimeInterval(3)
        while !condition(), Date() < deadline {
            await waitForTasks(0.02)
        }
    }

    @MainActor
    private func installActiveProfile(_ profile: Profile) {
        profileManager.profiles = [profile]
        profileManager.setActiveProfile(profile)
    }

    private func isActiveButton(_ button: ControllerButton) async -> Bool {
        await MainActor.run {
            controllerService.activeButtons.contains(button)
        }
    }

    private func holdMapping(_ keyCode: CGKeyCode) -> KeyMapping {
        KeyMapping(keyCode: keyCode, isHoldModifier: true)
    }

    private func startHoldCount(for keyCode: CGKeyCode) -> Int {
        mockInputSimulator.events.filter {
            if case .startHoldMapping(let mapping) = $0 {
                return mapping.keyCode == keyCode
            }
            return false
        }.count
    }

    private func stopHoldCount(for keyCode: CGKeyCode) -> Int {
        mockInputSimulator.events.filter {
            if case .stopHoldMapping(let mapping) = $0 {
                return mapping.keyCode == keyCode
            }
            return false
        }.count
    }

    private func pressKeyCount(for keyCode: CGKeyCode) -> Int {
        mockInputSimulator.events.filter {
            if case .pressKey(let code, _) = $0 {
                return code == keyCode
            }
            return false
        }.count
    }

    private func keyDownCount(for keyCode: CGKeyCode) -> Int {
        mockInputSimulator.events.filter {
            if case .keyDown(let code) = $0 {
                return code == keyCode
            }
            return false
        }.count
    }

    private func scrollEvents() -> [(dx: CGFloat, dy: CGFloat)] {
        mockInputSimulator.events.compactMap {
            if case .scroll(let dx, let dy) = $0 {
                return (dx, dy)
            }
            return nil
        }
    }

    private func firstStartHoldIndex(for keyCode: CGKeyCode, in events: [MockInputSimulator.Event]) -> Int? {
        events.firstIndex {
            if case .startHoldMapping(let mapping) = $0 {
                return mapping.keyCode == keyCode
            }
            return false
        }
    }

    private func firstStopHoldIndex(for keyCode: CGKeyCode, in events: [MockInputSimulator.Event]) -> Int? {
        events.firstIndex {
            if case .stopHoldMapping(let mapping) = $0 {
                return mapping.keyCode == keyCode
            }
            return false
        }
    }
}
