import XCTest
@testable import ControllerKeys

final class ControllerVisualDescriptorTests: XCTestCase {
	@MainActor
	func testDisconnectedMicroKeepsTheSwitchModeStarEditable() {
		let service = ControllerService(enableHardwareMonitoring: false)
		defer { service.cleanup() }
		XCTAssertFalse(service.isConnected)
		let pinned = ControllerVisualDescriptor.resolved(previewLayout: .eightBitDoMicro, using: service)
		XCTAssertTrue(pinned.eightBitDoStarIsCapture)
		XCTAssertTrue(pinned.supportedButtons.contains(.share))
		XCTAssertEqual(pinned.leftSystemButtons, [.view, .share])
		XCTAssertEqual(pinned.rightSystemButtons, [.menu, .xbox])
		XCTAssertEqual(pinned.buttonLabel(.share), "Star")
		XCTAssertEqual(ControllerButton.share.eightBitDoSystemGlyph, "star.fill")
		XCTAssertEqual(ControllerButton.share.systemImageName, "square.and.arrow.up")

		service.storage.lock.withLock {
			service.storage.clearControllerTypeFlagsLocked()
			service.storage.eightBitDoModel = .micro
		}
		let remembered = ControllerVisualDescriptor.resolved(previewLayout: .active, using: service)
		XCTAssertEqual(remembered, pinned)
	}

	func testMicroStarFollowsPhysicalLayoutAndLiveConnectionMode() {
		let switchMode = ControllerPresentationState(controllerType: .nintendo(.unknown), eightBitDoModel: nil)
		let dinputMode = ControllerPresentationState(controllerType: .xbox, eightBitDoModel: .micro)
		let switchPreview = ControllerVisualDescriptor.resolved(previewLayout: .eightBitDoMicro, presentationState: switchMode)
		XCTAssertTrue(switchPreview.eightBitDoStarIsCapture)
		XCTAssertTrue(switchPreview.supportedButtons.contains(.share))
		XCTAssertEqual(switchPreview.leftSystemButtons, [.view, .share])
		XCTAssertEqual(switchPreview.rightSystemButtons, [.menu, .xbox])
		let dinputPreview = ControllerVisualDescriptor.resolved(previewLayout: .eightBitDoMicro, presentationState: dinputMode)
		XCTAssertFalse(dinputPreview.eightBitDoStarIsCapture)
		XCTAssertFalse(dinputPreview.supportedButtons.contains(.share))
		XCTAssertEqual(dinputPreview.leftSystemButtons, [.view])
		XCTAssertEqual(dinputPreview.rightSystemButtons, [.menu, .xbox])
		XCTAssertFalse(ControllerVisualDescriptor.resolved(previewLayout: .eightBitDoZero2, presentationState: switchMode).supportedButtons.contains(.share))
	}

	func testConcretePreviewLayoutsResolveExpectedFamilies() {
		let expected: [ControllerPreviewLayout: ControllerVisualFamily] = [
			.xbox: .xbox,
			.xboxElite: .xboxElite,
			.dualSense: .dualSense,
			.dualSenseEdge: .dualSenseEdge,
			.dualShock: .dualShock,
			.nintendo: .nintendo,
			.joyConLeft: .joyCon(.left),
			.joyConRight: .joyCon(.right),
			.joyConPair: .joyCon(.pair),
			.wiimote: .wiimote,
			.steam: .steam,
			.eightBitDoZero2: .eightBitDo(.zero2),
			.eightBitDoMicro: .eightBitDo(.micro),
			.eightBitDoLite2: .eightBitDo(.lite2),
			.eightBitDoLiteSE: .eightBitDo(.liteSE),
			.eightBitDoUltimate2: .eightBitDoUltimate2,
			.appleTVRemote: .appleTVRemote,
			.xiaomiRemote: .xiaomiRemote,
			.ouraRing: .ouraRing,
			.s29Ring: .s29Ring,
			.footPedal: .footPedal,
			.miniKeypad: .miniKeypad,
			.mxMaster: .mxMaster,
			.surfaceDial: .surfaceDial,
			.beamdeskHands: .beamdeskHands,
			.hidJoystick: .hidJoystick,
			.azeronCyborg: .azeronCyborg,
		]

		for layout in ControllerPreviewLayout.concreteLayouts {
			XCTAssertEqual(
				ControllerVisualDescriptor.concrete(for: layout)?.family,
				expected[layout],
				"\(layout.rawValue) should resolve to the expected visual family"
			)
		}
	}

	func testActivePreviewHasNoConcreteDescriptor() {
		XCTAssertNil(ControllerVisualDescriptor.concrete(for: .active))
	}

	@MainActor
	func testActiveDescriptorUsesCanonicalControllerTypePrecedence() {
		let storage = ControllerStorage()

		let presentationState = storage.lock.withLock {
			storage.isDualSense = true
			storage.isDualSenseEdge = true
			storage.isDualShock = true
			storage.isNintendo = true
			storage.isXboxElite = true
			return storage.controllerPresentationStateLocked
		}

		XCTAssertEqual(presentationState.controllerType, .dualSenseEdge)
		XCTAssertEqual(ControllerVisualDescriptor.active(from: presentationState).family, .dualSenseEdge)
	}

	func testConcreteGamepadLayoutsResolveExpectedMinimapStyles() {
		let expected: [ControllerPreviewLayout: ControllerMinimapStyle?] = [
			.xbox: .xbox,
			.xboxElite: .xboxElite,
			.dualSense: .dualSense,
			.dualSenseEdge: .dualSenseEdge,
			.dualShock: .dualShock,
			.nintendo: .nintendo,
			.steam: .steam,
			.eightBitDoZero2: .eightBitDoZero2,
			.eightBitDoMicro: .eightBitDoMicro,
			.eightBitDoLite2: .eightBitDoLite2,
			.eightBitDoLiteSE: .eightBitDoLiteSE,
			.eightBitDoUltimate2: .eightBitDoUltimate2,
			.appleTVRemote: nil,
			.ouraRing: nil,
			.s29Ring: nil,
			.footPedal: nil,
			.miniKeypad: nil,
			.mxMaster: nil,
			.surfaceDial: nil,
			.beamdeskHands: nil,
		]

		for layout in ControllerPreviewLayout.concreteLayouts {
			XCTAssertEqual(
				ControllerVisualDescriptor.concrete(for: layout)?.minimapStyle,
				expected[layout] ?? nil,
				"\(layout.rawValue) should resolve to the expected minimap style"
			)
		}
	}

	func testEveryMinimapStyleIsReachableFromAPreviewLayout() {
		let renderedStyles = Set(
			ControllerPreviewLayout.concreteLayouts.compactMap {
				ControllerVisualDescriptor.concrete(for: $0)?.minimapStyle
			}
		)

		XCTAssertEqual(
			renderedStyles,
			Set(ControllerMinimapStyle.allCases),
			"Every minimap style should be reachable from a concrete preview layout"
		)
	}

	func testEveryGamepadMinimapStyleHasValidPreviewSize() {
		for style in ControllerMinimapStyle.allCases {
			XCTAssertGreaterThan(style.bodyAspectRatio, 0, "\(style) should have a positive aspect ratio")
			XCTAssertGreaterThan(style.previewSize.width, 0, "\(style) should have a positive width")
			XCTAssertGreaterThan(style.previewSize.height, 0, "\(style) should have a positive height")
			XCTAssertTrue(style.previewSize.width.isFinite, "\(style) width should be finite")
			XCTAssertTrue(style.previewSize.height.isFinite, "\(style) height should be finite")
		}
	}

	func testCapabilitiesMatchExistingControllerRules() {
		let zero2 = ControllerVisualDescriptor(family: .eightBitDo(.zero2))
		XCTAssertTrue(zero2.isStickless)
		XCTAssertFalse(zero2.hasSticks)
		XCTAssertFalse(zero2.hasTriggers)
		XCTAssertEqual(zero2.leftSystemButtons, [.view])
		XCTAssertEqual(zero2.shoulderButtons(side: .left), [.leftBumper])

		let micro = ControllerVisualDescriptor(family: .eightBitDo(.micro))
		XCTAssertTrue(micro.isStickless)
		XCTAssertTrue(micro.hasTriggers)
		XCTAssertEqual(micro.leftSystemButtons, [.view])

		let lite2 = ControllerVisualDescriptor(family: .eightBitDo(.lite2))
		XCTAssertFalse(lite2.isStickless)
		XCTAssertTrue(lite2.hasSticks)
		XCTAssertTrue(lite2.hasTriggers)

		let oura = ControllerVisualDescriptor(family: .ouraRing)
		XCTAssertTrue(oura.isOuraRing)
		XCTAssertFalse(oura.hasSticks)
		XCTAssertFalse(oura.hasTriggers)
		XCTAssertEqual(oura.leftSystemButtons, [])
		XCTAssertEqual(oura.rightSystemButtons, [])

		let appleTV = ControllerVisualDescriptor(family: .appleTVRemote)
		XCTAssertFalse(appleTV.hasSticks)
		XCTAssertFalse(appleTV.hasTriggers)
		XCTAssertFalse(appleTV.supportsCommandWheel)

		XCTAssertFalse(micro.supportedButtons.contains(.share))
		XCTAssertFalse(zero2.supportedButtons.contains(.share))
		XCTAssertEqual(appleTV.shoulderButtons(side: .left), [])

		XCTAssertTrue(ControllerVisualDescriptor(family: .steam).supportsMotionGestures)
		XCTAssertTrue(ControllerVisualDescriptor(family: .dualSense).supportsMotionGestures)
		XCTAssertFalse(ControllerVisualDescriptor(family: .xbox).supportsMotionGestures)
	}

	func testSystemRowsMatchCurrentPreviewBehavior() {
		XCTAssertEqual(
			ControllerVisualDescriptor(family: .xbox).rightSystemButtons,
			[.menu, .share]
		)
		XCTAssertEqual(
			ControllerVisualDescriptor(family: .xboxElite).rightSystemButtons,
			[.menu],
			"Elite profile-cycle hardware button is not a mappable Share row"
		)
		XCTAssertFalse(
			ControllerVisualDescriptor(family: .xboxElite).supportedButtons.contains(.share)
		)
		XCTAssertEqual(
			ControllerVisualDescriptor(family: .steam).rightSystemButtons,
			[.menu, .share]
		)
		XCTAssertEqual(
			ControllerVisualDescriptor(family: .dualSense).rightSystemButtons,
			[.menu, .micMute]
		)
		XCTAssertEqual(
			ControllerVisualDescriptor(family: .dualSenseEdge).rightSystemButtons,
			[.menu, .micMute]
		)
		XCTAssertEqual(
			ControllerVisualDescriptor(family: .dualShock).rightSystemButtons,
			[.menu]
		)
	}

	func testLEDCapabilityUsesTransportOnlyForActiveHardwarePreview() {
		let dualSense = ControllerVisualDescriptor(family: .dualSense)
		let dualShock = ControllerVisualDescriptor(family: .dualShock)

		XCTAssertFalse(ControllerLEDPresentationPolicy.supportsPlayerAndMuteLEDs(
			descriptor: dualSense,
			previewLayout: .active,
			activeConnectionIsBluetooth: true
		))
		XCTAssertTrue(ControllerLEDPresentationPolicy.supportsPlayerAndMuteLEDs(
			descriptor: dualSense,
			previewLayout: .dualSense,
			activeConnectionIsBluetooth: true
		))
		XCTAssertTrue(ControllerLEDPresentationPolicy.supportsPlayerAndMuteLEDs(
			descriptor: dualSense,
			previewLayout: .active,
			activeConnectionIsBluetooth: false
		))
		XCTAssertFalse(ControllerLEDPresentationPolicy.supportsPlayerAndMuteLEDs(
			descriptor: dualShock,
			previewLayout: .dualShock,
			activeConnectionIsBluetooth: false
		))
	}

	func testSpecialSectionsAreDescriptorDriven() {
		let edge = ControllerVisualDescriptor(family: .dualSenseEdge)
		XCTAssertTrue(edge.showsDualSenseEdgeControls)
		XCTAssertFalse(edge.showsGripOrPaddleSection)

		let elite = ControllerVisualDescriptor(family: .xboxElite)
		XCTAssertFalse(elite.showsDualSenseEdgeControls)
		XCTAssertTrue(elite.showsGripOrPaddleSection)
		XCTAssertEqual(elite.gripOrPaddleSectionTitle, "ELITE PADDLES")

		let steam = ControllerVisualDescriptor(family: .steam)
		XCTAssertTrue(steam.showsGripOrPaddleSection)
		XCTAssertEqual(steam.gripOrPaddleSectionTitle, "STEAM GRIP BUTTONS")
	}
}
