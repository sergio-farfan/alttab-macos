//
//  SwitcherStateMachine.swift
//  AltTab — Windows-style Window Switcher for macOS
//
//  Pure switcher session state machine (Option-Tab, or Command-Tab when that
//  shortcut is selected), extracted from HotkeyManager so the
//  trickiest behavior — event-tap state transitions — is unit-testable without
//  CGEvent taps. HotkeyManager decodes CGEvents and feeds them in; the machine
//  answers with the action to dispatch and whether the event must be swallowed.
//
//  Author:  Sergio Farfan <sergio.farfan@gmail.com>
//  License: MIT
//

import Carbon.HIToolbox
import CoreGraphics

/// Action the host should dispatch in response to an input event.
enum SwitcherAction: Equatable {
    case none
    case activate
    /// Session opened with Shift held — anchor at the list tail
    /// (Windows convention: reverse-cycle starts from the least recent).
    case activateBackward
    case cycleNext
    case cyclePrevious
    case confirm
    case cancel
}

struct SwitcherStateMachine {

    private(set) var isActive = false
    private var shortcut: SwitcherShortcut

    init(shortcut: SwitcherShortcut = .defaultShortcut) {
        self.shortcut = shortcut
    }

    /// Switches the trigger. An open session is cancelled: it hangs on the
    /// previous modifier, whose release would no longer end it.
    mutating func setShortcut(_ newShortcut: SwitcherShortcut) -> SwitcherAction {
        guard newShortcut != shortcut else { return .none }
        shortcut = newShortcut
        guard isActive else { return .none }
        isActive = false
        return .cancel
    }

    /// Modifier flags changed. The caller must never swallow flagsChanged
    /// events regardless of the returned action.
    mutating func handleFlagsChanged(flags: CGEventFlags) -> SwitcherAction {
        guard isActive, !flags.contains(shortcut.modifierFlag) else { return .none }
        // Modifier released → confirm selection
        isActive = false
        return .confirm
    }

    /// keyDown event. Returns the action plus whether the event must be
    /// swallowed (kept from the target app).
    mutating func handleKeyDown(keyCode: Int, flags: CGEventFlags) -> (action: SwitcherAction, swallow: Bool) {
        let modifierDown = flags.contains(shortcut.modifierFlag)
        let shiftDown = flags.contains(.maskShift)

        if !isActive {
            // Modifier + Tab → activate switcher; Shift reverses the direction.
            if modifierDown && keyCode == kVK_Tab {
                isActive = true
                return (shiftDown ? .activateBackward : .activate, true)
            }
            return (.none, false)
        }

        switch keyCode {
        case kVK_Tab:
            return (shiftDown ? .cyclePrevious : .cycleNext, true)
        case kVK_LeftArrow:
            return (.cyclePrevious, true)
        case kVK_RightArrow:
            return (.cycleNext, true)
        case kVK_Escape:
            isActive = false
            return (.cancel, true)
        case kVK_Return:
            isActive = false
            return (.confirm, true)
        default:
            // Requiring the modifier keeps plain typing alive if its release was missed.
            return (.none, shortcut.holdsBackOtherKeys && modifierDown)
        }
    }

    /// The event tap was disabled (timeout or user input) — the modifier
    /// release may have been missed, so an active session must be cancelled.
    mutating func handleTapDisabled() -> SwitcherAction {
        guard isActive else { return .none }
        isActive = false
        return .cancel
    }

    /// Ends the session without an action, e.g. after a thumbnail click already
    /// confirmed the selection. The still-held modifier no longer confirms on
    /// release, and the shortcut can start a fresh session immediately.
    mutating func cancelSession() {
        isActive = false
    }
}
