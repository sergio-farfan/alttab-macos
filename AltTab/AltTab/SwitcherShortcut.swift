//
//  SwitcherShortcut.swift
//  AltTab — Windows-style Window Switcher for macOS
//
//  Pure mapping from the "Shortcut" preference to the modifier a switcher
//  session hangs on, extracted so it is unit-testable without an event tap.
//  Option-Tab is the default; Command-Tab replaces the macOS app switcher.
//  The replacement changes no system setting: the session event tap swallows
//  the key before the Dock sees it, so quitting AltTab (or going back to
//  Option-Tab) returns Command-Tab to macOS.
//
//  Author:  Sergio Farfan <sergio.farfan@gmail.com>
//  License: MIT
//

import CoreGraphics

enum SwitcherShortcut: String, CaseIterable {
    case optionTab = "option"
    case commandTab = "command"

    static let defaultShortcut: SwitcherShortcut = .optionTab

    /// Resolves the stored preference; nil and unknown values fall back to the default.
    static func resolve(_ raw: String?) -> SwitcherShortcut {
        raw.flatMap(SwitcherShortcut.init(rawValue:)) ?? defaultShortcut
    }

    /// The modifier that opens a session with Tab and confirms it on release.
    var modifierFlag: CGEventFlags {
        switch self {
        case .optionTab: return .maskAlternate
        case .commandTab: return .maskCommand
        }
    }

    /// Whether an open session keeps unrelated keys from the frontmost app.
    /// With Command held they are menu shortcuts: ⌘Q or ⌘W, habits from the
    /// macOS switcher, would quit or close whatever is behind the panel.
    var holdsBackOtherKeys: Bool {
        self == .commandTab
    }

    /// Menu label.
    var title: String {
        switch self {
        case .optionTab: return "Option-Tab (⌥⇥)"
        case .commandTab: return "Command-Tab (⌘⇥), replaces the macOS switcher"
        }
    }
}
