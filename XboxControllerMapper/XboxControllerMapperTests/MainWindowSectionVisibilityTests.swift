import XCTest
@testable import ControllerKeys

final class MainWindowSectionVisibilityTests: XCTestCase {
    func testDefaultVisibleSectionsPreserveDisplayOrder() {
        let sections = MainWindowSection.visibleSections(
            hiddenSections: [],
            isPlayStation: true,
            isDualSense: true,
            isSteamController: false,
			isAppleTVRemote: false,
            hasMotion: true
        )

        XCTAssertEqual(sections, MainWindowSection.displayOrder)
    }

    func testDisplayOrderMatchesNavigationGroups() {
        let groupedSections = Dictionary(grouping: MainWindowSection.displayOrder, by: \.navGroup)

		XCTAssertEqual(groupedSections[.map], [.overview, .buttons, .chords, .sequences, .gestures])
        XCTAssertEqual(groupedSections[.automate], [.macros, .scripts, .wheel, .keyboard])
		XCTAssertEqual(groupedSections[.hardware], [.input, .ring, .wiimote, .mouse, .joysticks, .triggers, .touchpad, .leds, .microphone])
        XCTAssertEqual(groupedSections[.activity], [.stats, .history])
    }

	func testRingSectionUsesStableNewTabId() {
		XCTAssertEqual(MainWindowSection.ring.rawValue, 15)
	}

	func testOverviewSectionUsesAdditiveTabId() {
		XCTAssertEqual(MainWindowSection.overview.rawValue, 16)
	}

    func testTabItemsExposeNavigationMetadata() {
        let buttonTab = MainWindowSection.buttons.tabItem
        XCTAssertEqual(buttonTab.group, .map)
        XCTAssertEqual(buttonTab.systemImage, "gamecontroller.fill")
        XCTAssertFalse(buttonTab.isGlobal)

        let keyboardTab = MainWindowSection.keyboard.tabItem
        XCTAssertEqual(keyboardTab.group, .automate)
        XCTAssertEqual(keyboardTab.systemImage, "keyboard")
        XCTAssertTrue(keyboardTab.isGlobal)
    }

    func testVisibleSectionsRespectControllerCapabilities() {
        let sections = MainWindowSection.visibleSections(
            hiddenSections: [],
            isPlayStation: false,
            isDualSense: false,
            isSteamController: false,
			isAppleTVRemote: false,
            hasMotion: false
        )

        XCTAssertFalse(sections.contains(.gestures))
        XCTAssertFalse(sections.contains(.touchpad))
        XCTAssertFalse(sections.contains(.leds))
        XCTAssertFalse(sections.contains(.microphone))
        XCTAssertTrue(sections.contains(.buttons))
		XCTAssertTrue(sections.contains(.ring))
        XCTAssertTrue(sections.contains(.joysticks))
    }

    func testVisibleSectionsFilterHiddenSections() {
        let sections = MainWindowSection.visibleSections(
            hiddenSections: [.chords, .sequences, .macros],
            isPlayStation: true,
            isDualSense: true,
            isSteamController: false,
			isAppleTVRemote: false,
            hasMotion: true
        )

        XCTAssertFalse(sections.contains(.chords))
        XCTAssertFalse(sections.contains(.sequences))
        XCTAssertFalse(sections.contains(.macros))
        XCTAssertTrue(sections.contains(.buttons))
        XCTAssertTrue(sections.contains(.touchpad))
    }

    func testSteamControllerShowsTouchpadAndGesturesSections() {
        let sections = MainWindowSection.visibleSections(
            hiddenSections: [],
            isPlayStation: false,
            isDualSense: false,
            isSteamController: true,
			isAppleTVRemote: false,
            hasMotion: true
        )

        XCTAssertTrue(sections.contains(.gestures))
        XCTAssertTrue(sections.contains(.touchpad))
        XCTAssertFalse(sections.contains(.leds))
        XCTAssertFalse(sections.contains(.microphone))
    }

	func testAppleTVRemoteShowsTouchpadSectionWithoutPlayStationFeatures() {
		let sections = MainWindowSection.visibleSections(
			hiddenSections: [],
			isPlayStation: false,
			isDualSense: false,
			isSteamController: false,
			isAppleTVRemote: true,
			hasMotion: false
		)

		XCTAssertTrue(sections.contains(.touchpad))
		XCTAssertFalse(sections.contains(.leds))
		XCTAssertFalse(sections.contains(.microphone))
	}

    func testHiddenSectionEncodingRoundTripsAndIgnoresInvalidTags() {
        let encoded = MainWindowSection.encodedHiddenSections([.macros, .buttons, .touchpad])
        XCTAssertEqual(encoded, "0,4,7")

        let decoded = MainWindowSection.hiddenSections(from: "0,4,7,999,bad")
        XCTAssertEqual(decoded, [.buttons, .touchpad, .macros])
    }
}
