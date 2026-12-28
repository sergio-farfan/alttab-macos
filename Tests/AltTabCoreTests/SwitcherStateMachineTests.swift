//
//  SwitcherStateMachineTests.swift
//  AltTab — Windows-style Window Switcher for macOS
//
//  Unit tests for the switcher session state machine used by HotkeyManager.
//
//  Author:  Sergio Farfan <sergio.farfan@gmail.com>
//  License: MIT
//

import XCTest
import Carbon.HIToolbox
@testable import AltTabCore

final class SwitcherStateMachineTests: XCTestCase {

    // MARK: - Activation

    func testOptionTabActivatesAndSwallows() {
        var machine = SwitcherStateMachine()
        let result = machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskAlternate)
        XCTAssertEqual(result.action, SwitcherAction.activate)
        XCTAssertTrue(result.swallow)
        XCTAssertTrue(machine.isActive)
    }

    func testOptionShiftTabActivatesBackwardAndSwallows() {
        var machine = SwitcherStateMachine()
        let result = machine.handleKeyDown(keyCode: kVK_Tab, flags: [.maskAlternate, .maskShift])
        XCTAssertEqual(result.action, SwitcherAction.activateBackward)
        XCTAssertTrue(result.swallow)
        XCTAssertTrue(machine.isActive)
        // The backward session behaves like any other: Option release confirms.
        XCTAssertEqual(machine.handleFlagsChanged(flags: []), SwitcherAction.confirm)
        XCTAssertFalse(machine.isActive)
    }

    func testShiftAloneDoesNotChangeActivationKey() {
        var machine = SwitcherStateMachine()
        let result = machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskShift)
        XCTAssertEqual(result.action, SwitcherAction.none)
        XCTAssertFalse(result.swallow)
        XCTAssertFalse(machine.isActive)
    }

    func testTabWithoutOptionPassesThroughWhenIdle() {
        var machine = SwitcherStateMachine()
        let result = machine.handleKeyDown(keyCode: kVK_Tab, flags: [])
        XCTAssertEqual(result.action, SwitcherAction.none)
        XCTAssertFalse(result.swallow)
        XCTAssertFalse(machine.isActive)
    }

    func testOtherKeysPassThroughWhenIdle() {
        var machine = SwitcherStateMachine()
        let result = machine.handleKeyDown(keyCode: kVK_ANSI_A, flags: .maskAlternate)
        XCTAssertEqual(result.action, SwitcherAction.none)
        XCTAssertFalse(result.swallow)
    }

    // MARK: - Cycling

    func testCyclingWhileActive() {
        var machine = activated()
        XCTAssertEqual(machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskAlternate).action, SwitcherAction.cycleNext)
        XCTAssertEqual(machine.handleKeyDown(keyCode: kVK_Tab, flags: [.maskAlternate, .maskShift]).action, SwitcherAction.cyclePrevious)
        XCTAssertEqual(machine.handleKeyDown(keyCode: kVK_RightArrow, flags: .maskAlternate).action, SwitcherAction.cycleNext)
        XCTAssertEqual(machine.handleKeyDown(keyCode: kVK_LeftArrow, flags: .maskAlternate).action, SwitcherAction.cyclePrevious)
        XCTAssertTrue(machine.isActive)
    }

    func testCyclingSwallowsEvents() {
        var machine = activated()
        XCTAssertTrue(machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskAlternate).swallow)
        XCTAssertTrue(machine.handleKeyDown(keyCode: kVK_LeftArrow, flags: .maskAlternate).swallow)
    }

    func testUnhandledKeyWhileActivePassesThrough() {
        var machine = activated()
        let result = machine.handleKeyDown(keyCode: kVK_ANSI_A, flags: .maskAlternate)
        XCTAssertEqual(result.action, SwitcherAction.none)
        XCTAssertFalse(result.swallow)
        XCTAssertTrue(machine.isActive)
    }

    // MARK: - Confirm / Cancel

    func testEscapeCancelsAndEndsSession() {
        var machine = activated()
        let result = machine.handleKeyDown(keyCode: kVK_Escape, flags: .maskAlternate)
        XCTAssertEqual(result.action, SwitcherAction.cancel)
        XCTAssertTrue(result.swallow)
        XCTAssertFalse(machine.isActive)
    }

    func testReturnConfirmsAndEndsSession() {
        var machine = activated()
        let result = machine.handleKeyDown(keyCode: kVK_Return, flags: .maskAlternate)
        XCTAssertEqual(result.action, SwitcherAction.confirm)
        XCTAssertTrue(result.swallow)
        XCTAssertFalse(machine.isActive)
    }

    func testOptionReleaseConfirmsWhileActive() {
        var machine = activated()
        XCTAssertEqual(machine.handleFlagsChanged(flags: []), SwitcherAction.confirm)
        XCTAssertFalse(machine.isActive)
    }

    func testOptionReleaseIsNoOpWhenIdle() {
        var machine = SwitcherStateMachine()
        XCTAssertEqual(machine.handleFlagsChanged(flags: []), SwitcherAction.none)
    }

    func testOptionStillDownIsNoOpWhileActive() {
        var machine = activated()
        XCTAssertEqual(machine.handleFlagsChanged(flags: .maskAlternate), SwitcherAction.none)
        XCTAssertTrue(machine.isActive)
    }

    // MARK: - Tap disabled / cancelSession

    func testTapDisabledCancelsActiveSession() {
        var machine = activated()
        XCTAssertEqual(machine.handleTapDisabled(), SwitcherAction.cancel)
        XCTAssertFalse(machine.isActive)
        XCTAssertEqual(machine.handleTapDisabled(), SwitcherAction.none)
    }

    func testCancelSessionEndsSessionSilently() {
        var machine = activated()
        machine.cancelSession()
        XCTAssertFalse(machine.isActive)
        // Option release after a click-confirm must not re-confirm...
        XCTAssertEqual(machine.handleFlagsChanged(flags: []), SwitcherAction.none)
        // ...and Option-Tab can start a fresh session immediately.
        XCTAssertEqual(machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskAlternate).action, SwitcherAction.activate)
    }

    func testEscapeThenTabWhileOptionHeldReactivates() {
        var machine = activated()
        _ = machine.handleKeyDown(keyCode: kVK_Escape, flags: .maskAlternate)
        let result = machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskAlternate)
        XCTAssertEqual(result.action, SwitcherAction.activate)
        XCTAssertTrue(machine.isActive)
    }

    // MARK: - Command-Tab shortcut

    func testCommandTabIsLeftToMacOSByDefault() {
        var machine = SwitcherStateMachine()
        let result = machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskCommand)
        XCTAssertEqual(result.action, SwitcherAction.none)
        XCTAssertFalse(result.swallow)
    }

    func testCommandTabRunsTheSessionWhenSelected() {
        var machine = SwitcherStateMachine(shortcut: .commandTab)
        let open = machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskCommand)
        XCTAssertEqual(open.action, SwitcherAction.activate)
        XCTAssertTrue(open.swallow)
        XCTAssertEqual(machine.handleFlagsChanged(flags: [.maskCommand, .maskShift]), SwitcherAction.none)
        XCTAssertEqual(machine.handleFlagsChanged(flags: []), SwitcherAction.confirm)
    }

    func testOptionTabPassesThroughWhenCommandTabIsSelected() {
        var machine = SwitcherStateMachine(shortcut: .commandTab)
        let result = machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskAlternate)
        XCTAssertEqual(result.action, SwitcherAction.none)
        XCTAssertFalse(result.swallow)
    }

    /// ⌘Q with the switcher open must not quit the app behind the panel.
    func testCommandSessionHoldsBackOtherKeys() {
        var machine = SwitcherStateMachine(shortcut: .commandTab)
        XCTAssertFalse(machine.handleKeyDown(keyCode: kVK_ANSI_Q, flags: .maskCommand).swallow)
        _ = machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskCommand)
        let result = machine.handleKeyDown(keyCode: kVK_ANSI_Q, flags: .maskCommand)
        XCTAssertEqual(result.action, SwitcherAction.none)
        XCTAssertTrue(result.swallow)
        // Command no longer down means its release was missed: typing must work.
        XCTAssertFalse(machine.handleKeyDown(keyCode: kVK_ANSI_Q, flags: []).swallow)
    }

    func testChangingTheShortcutCancelsAnOpenSessionAndTakesEffectAtOnce() {
        var machine = activated()
        XCTAssertEqual(machine.setShortcut(.commandTab), SwitcherAction.cancel)
        XCTAssertEqual(machine.handleFlagsChanged(flags: []), SwitcherAction.none)
        XCTAssertEqual(machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskAlternate).action, SwitcherAction.none)
        XCTAssertEqual(machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskCommand).action, SwitcherAction.activate)
    }

    func testPickingTheCurrentShortcutAgainKeepsTheSession() {
        var machine = activated()
        XCTAssertEqual(machine.setShortcut(.optionTab), SwitcherAction.none)
        XCTAssertEqual(machine.handleFlagsChanged(flags: []), SwitcherAction.confirm)
    }

    // MARK: - Helpers

    private func activated() -> SwitcherStateMachine {
        var machine = SwitcherStateMachine()
        _ = machine.handleKeyDown(keyCode: kVK_Tab, flags: .maskAlternate)
        return machine
    }
}
