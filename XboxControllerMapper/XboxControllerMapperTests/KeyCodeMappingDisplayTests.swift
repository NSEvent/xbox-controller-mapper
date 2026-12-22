import XCTest
import CoreGraphics
import Carbon.HIToolbox
@testable import ControllerKeys

final class KeyCodeMappingDisplayTests: XCTestCase {

    func testDisplayName_ForKnownRepresentativeKeys() {
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_Return)), "Return")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_LeftArrow)), "←")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_F13)), "F13")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_ANSI_A)), "A")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_ANSI_7)), "7")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.mouseLeftClick), "Left Click")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.scrollUp), "Scroll Up")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.scrollDown), "Scroll Down")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.scrollLeft), "Scroll Left")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.scrollRight), "Scroll Right")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.mouseBackClick), "Back Button")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.mouseForwardClick), "Forward Button")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.mediaPlayPause), "Play/Pause")
        XCTAssertEqual(KeyCodeMapping.displayName(for: KeyCodeMapping.brightnessDown), "Brightness Down")
		XCTAssertEqual(
			KeyCodeMapping.displayName(for: CodexMicroControl.pushToTalk.keyCode),
			"Codex Micro: Push to Talk"
		)
    }

    func testDisplayName_ForUnknownKeyFallsBackToGenericLabel() {
        let unknown: CGKeyCode = 0xEEEF
        XCTAssertEqual(KeyCodeMapping.displayName(for: unknown), "Key \(unknown)")
    }

    func testAllKeyOptions_HaveUniqueCodesAndNonEmptyNames() {
        let options = KeyCodeMapping.allKeyOptions

        XCTAssertFalse(options.isEmpty)
        XCTAssertTrue(options.contains(where: { $0.name == "On-Screen Keyboard" }))
        XCTAssertTrue(options.contains(where: { $0.name == "Scroll Up" }))
        XCTAssertTrue(options.contains(where: { $0.name == "Scroll Down" }))
        XCTAssertTrue(options.contains(where: { $0.name == "Scroll Left" }))
        XCTAssertTrue(options.contains(where: { $0.name == "Scroll Right" }))
        XCTAssertTrue(options.contains(where: { $0.name == "Back Button" }))
        XCTAssertTrue(options.contains(where: { $0.name == "Forward Button" }))
		XCTAssertTrue(options.contains(where: { $0.code == CodexMicroControl.agent1.keyCode }))
		XCTAssertTrue(options.contains(where: { $0.code == CodexMicroControl.dialClick.keyCode }))

        for option in options {
            XCTAssertFalse(option.name.isEmpty)
            XCTAssertFalse(KeyCodeMapping.displayName(for: option.code).isEmpty)
        }

        let uniqueCodes = Set(options.map(\.code))
        XCTAssertEqual(uniqueCodes.count, options.count, "Picker options should not duplicate key codes")
    }

    func testKeyInfo_LettersRespectShiftState() {
        let lower = KeyCodeMapping.keyInfo(for: "a")
        XCTAssertEqual(lower?.keyCode, KeyCodeMapping.keyA)
        XCTAssertEqual(lower?.needsShift, false)

        let upper = KeyCodeMapping.keyInfo(for: "A")
        XCTAssertEqual(upper?.keyCode, KeyCodeMapping.keyA)
        XCTAssertEqual(upper?.needsShift, true)
    }

    func testKeyInfo_NumericAndSymbolVariants() {
        let one = KeyCodeMapping.keyInfo(for: "1")
        XCTAssertEqual(one?.keyCode, KeyCodeMapping.key1)
        XCTAssertEqual(one?.needsShift, false)

        let exclamation = KeyCodeMapping.keyInfo(for: "!")
        XCTAssertEqual(exclamation?.keyCode, KeyCodeMapping.key1)
        XCTAssertEqual(exclamation?.needsShift, true)

        let slash = KeyCodeMapping.keyInfo(for: "/")
        XCTAssertEqual(slash?.keyCode, KeyCodeMapping.slash)
        XCTAssertEqual(slash?.needsShift, false)

        let question = KeyCodeMapping.keyInfo(for: "?")
        XCTAssertEqual(question?.keyCode, KeyCodeMapping.slash)
        XCTAssertEqual(question?.needsShift, true)

        let newline = KeyCodeMapping.keyInfo(for: "\n")
        XCTAssertEqual(newline?.keyCode, KeyCodeMapping.return)
        XCTAssertEqual(newline?.needsShift, false)

        let tab = KeyCodeMapping.keyInfo(for: "\t")
        XCTAssertEqual(tab?.keyCode, KeyCodeMapping.tab)
        XCTAssertEqual(tab?.needsShift, false)
    }

    func testKeyInfo_UnsupportedCharacterReturnsNil() {
        XCTAssertNil(KeyCodeMapping.keyInfo(for: "😀"))
    }

    func testScrollActionKeyCodes_AreDistinctFromMouseButtons() {
        XCTAssertNotEqual(KeyCodeMapping.scrollUp, KeyCodeMapping.mouseLeftClick)
        XCTAssertNotEqual(KeyCodeMapping.scrollUp, KeyCodeMapping.mouseRightClick)
        XCTAssertNotEqual(KeyCodeMapping.scrollUp, KeyCodeMapping.mouseMiddleClick)
        XCTAssertNotEqual(KeyCodeMapping.scrollLeft, KeyCodeMapping.mouseBackClick)
        XCTAssertNotEqual(KeyCodeMapping.scrollRight, KeyCodeMapping.mouseForwardClick)
        XCTAssertNotEqual(KeyCodeMapping.scrollDown, KeyCodeMapping.mouseLeftClick)
        XCTAssertNotEqual(KeyCodeMapping.scrollDown, KeyCodeMapping.mouseRightClick)
        XCTAssertNotEqual(KeyCodeMapping.scrollDown, KeyCodeMapping.mouseMiddleClick)
        XCTAssertNotEqual(KeyCodeMapping.scrollUp, KeyCodeMapping.scrollDown)
        XCTAssertNotEqual(KeyCodeMapping.scrollLeft, KeyCodeMapping.scrollRight)

        // Scroll actions should not be classified as mouse buttons
        XCTAssertFalse(KeyCodeMapping.isMouseButton(KeyCodeMapping.scrollUp))
        XCTAssertFalse(KeyCodeMapping.isMouseButton(KeyCodeMapping.scrollDown))
        XCTAssertFalse(KeyCodeMapping.isMouseButton(KeyCodeMapping.scrollLeft))
        XCTAssertFalse(KeyCodeMapping.isMouseButton(KeyCodeMapping.scrollRight))
    }

    func testDisplayName_DistinguishesLeftAndRightModifiers() {
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_Command)), "Left ⌘")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_RightCommand)), "Right ⌘")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_Option)), "Left ⌥")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_RightOption)), "Right ⌥")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_Shift)), "Left ⇧")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_RightShift)), "Right ⇧")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_Control)), "Left ⌃")
        XCTAssertEqual(KeyCodeMapping.displayName(for: CGKeyCode(kVK_RightControl)), "Right ⌃")
    }

    func testIsModifierKey_AcceptsLeftAndRightVariants() {
        XCTAssertTrue(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_Command)))
        XCTAssertTrue(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_RightCommand)))
        XCTAssertTrue(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_Shift)))
        XCTAssertTrue(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_RightShift)))
        XCTAssertTrue(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_Option)))
        XCTAssertTrue(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_RightOption)))
        XCTAssertTrue(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_Control)))
        XCTAssertTrue(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_RightControl)))

        XCTAssertFalse(KeyCodeMapping.isModifierKey(KeyCodeMapping.keyA))
        XCTAssertFalse(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_CapsLock)))
        XCTAssertFalse(KeyCodeMapping.isModifierKey(CGKeyCode(kVK_Function)))
        XCTAssertFalse(KeyCodeMapping.isModifierKey(KeyCodeMapping.mouseLeftClick))
    }

    func testModifierFlag_CollapsesLeftAndRightToSameMask() {
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_Command)), .maskCommand)
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_RightCommand)), .maskCommand)
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_Shift)), .maskShift)
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_RightShift)), .maskShift)
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_Option)), .maskAlternate)
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_RightOption)), .maskAlternate)
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_Control)), .maskControl)
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_RightControl)), .maskControl)

        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: KeyCodeMapping.keyA), [])
        XCTAssertEqual(KeyCodeMapping.modifierFlag(for: CGKeyCode(kVK_Function)), [])
    }

    func testAllKeyOptions_IncludesLeftAndRightModifiers() {
        let options = KeyCodeMapping.allKeyOptions
        XCTAssertTrue(options.contains(where: { $0.code == CGKeyCode(kVK_Command) }),
                      "Picker should expose Left ⌘ as a selectable option")
        XCTAssertTrue(options.contains(where: { $0.code == CGKeyCode(kVK_RightCommand) }),
                      "Picker should expose Right ⌘ as a selectable option")
        XCTAssertTrue(options.contains(where: { $0.code == CGKeyCode(kVK_RightShift) }))
        XCTAssertTrue(options.contains(where: { $0.code == CGKeyCode(kVK_RightOption) }))
        XCTAssertTrue(options.contains(where: { $0.code == CGKeyCode(kVK_RightControl) }))
    }

    func testSpecialMarkerClassifiers() {
        XCTAssertTrue(KeyCodeMapping.isMouseButton(KeyCodeMapping.mouseLeftClick))
        XCTAssertTrue(KeyCodeMapping.isMouseButton(KeyCodeMapping.mouseRightClick))
        XCTAssertTrue(KeyCodeMapping.isMouseButton(KeyCodeMapping.mouseMiddleClick))
        XCTAssertTrue(KeyCodeMapping.isMouseButton(KeyCodeMapping.mouseBackClick))
        XCTAssertTrue(KeyCodeMapping.isMouseButton(KeyCodeMapping.mouseForwardClick))
        XCTAssertFalse(KeyCodeMapping.isMouseButton(KeyCodeMapping.keyA))

        XCTAssertTrue(KeyCodeMapping.isScrollAction(KeyCodeMapping.scrollUp))
        XCTAssertTrue(KeyCodeMapping.isScrollAction(KeyCodeMapping.scrollDown))
        XCTAssertTrue(KeyCodeMapping.isScrollAction(KeyCodeMapping.scrollLeft))
        XCTAssertTrue(KeyCodeMapping.isScrollAction(KeyCodeMapping.scrollRight))
        XCTAssertFalse(KeyCodeMapping.isScrollAction(KeyCodeMapping.mouseLeftClick))
        XCTAssertFalse(KeyCodeMapping.isScrollAction(KeyCodeMapping.keyA))

        XCTAssertTrue(KeyCodeMapping.isSpecialAction(KeyCodeMapping.showOnScreenKeyboard))
        XCTAssertFalse(KeyCodeMapping.isSpecialAction(KeyCodeMapping.keyA))

        XCTAssertTrue(KeyCodeMapping.isMediaKey(KeyCodeMapping.mediaPlayPause))
        XCTAssertTrue(KeyCodeMapping.isMediaKey(KeyCodeMapping.volumeUp))
        XCTAssertTrue(KeyCodeMapping.isMediaKey(KeyCodeMapping.brightnessUp))
        XCTAssertFalse(KeyCodeMapping.isMediaKey(KeyCodeMapping.keyA))

        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.mouseLeftClick))
        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.scrollUp))
        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.scrollDown))
        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.scrollLeft))
        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.scrollRight))
        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.mouseBackClick))
        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.mouseForwardClick))
        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.showOnScreenKeyboard))
        XCTAssertTrue(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.mediaNext))
		XCTAssertTrue(KeyCodeMapping.isSpecialMarker(CodexMicroControl.submit.keyCode))
		XCTAssertTrue(KeyCodeMapping.isSpecialMarker(CodexMicroControl.stickUp.keyCode))
        XCTAssertFalse(KeyCodeMapping.isSpecialMarker(KeyCodeMapping.keyA))
    }

    func testScrollDelta_ForDiscreteScrollActions() {
        XCTAssertEqual(KeyCodeMapping.scrollDelta(for: KeyCodeMapping.scrollUp, amount: 10).dy, 10)
        XCTAssertEqual(KeyCodeMapping.scrollDelta(for: KeyCodeMapping.scrollDown, amount: 10).dy, -10)
        XCTAssertEqual(KeyCodeMapping.scrollDelta(for: KeyCodeMapping.scrollLeft, amount: 10).dx, 10)
        XCTAssertEqual(KeyCodeMapping.scrollDelta(for: KeyCodeMapping.scrollRight, amount: 10).dx, -10)
        XCTAssertEqual(KeyCodeMapping.scrollDelta(for: KeyCodeMapping.keyA, amount: 10).dx, 0)
        XCTAssertEqual(KeyCodeMapping.scrollDelta(for: KeyCodeMapping.keyA, amount: 10).dy, 0)
    }
}

extension KeyCodeMappingDisplayTests {
	func testPointerJumpUsesQuartzDirectionsAndSkipsCurrentAndDiagonalControls() throws {
		let origin = CGPoint(x: -200, y: 300)
		func rect(_ x: CGFloat, _ y: CGFloat) -> CGRect {
			CGRect(x: origin.x + x - 10, y: origin.y + y - 10, width: 20, height: 20)
		}
		for (direction, x, y) in [(PointerJump.left, -50, 0), (.right, 50, 0), (.up, 0, -50), (.down, 0, 50)] {
			let nearest = try XCTUnwrap(direction.score(rect(CGFloat(x), CGFloat(y)), from: origin))
			XCTAssertEqual(nearest, 50)
			XCTAssertNil(direction.score(rect(CGFloat(-x), CGFloat(-y)), from: origin))
			XCTAssertNil(direction.score(rect(5, 5), from: origin))
			XCTAssertTrue(KeyCodeMapping.isSpecialMarker(direction.rawValue))
			XCTAssertEqual(KeyCodeMapping.displayName(for: direction.rawValue), "Jump " + direction.label)
		}
		XCTAssertNil(PointerJump.right.score(rect(5, 70), from: origin))
		XCTAssertGreaterThan(try XCTUnwrap(PointerJump.right.score(rect(50, 20), from: origin)), 50)
	}
}
