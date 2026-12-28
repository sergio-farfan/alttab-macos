//
//  SwitcherShortcutTests.swift
//  AltTab — Windows-style Window Switcher for macOS
//
//  Unit tests for the stored "Shortcut" preference.
//
//  Author:  Sergio Farfan <sergio.farfan@gmail.com>
//  License: MIT
//

import XCTest
@testable import AltTabCore

final class SwitcherShortcutTests: XCTestCase {

    /// The strings are the on-disk format: renaming one would silently reset
    /// the choice of everyone who made it.
    func testStoredPreferenceResolves() {
        let cases: [(stored: String?, expected: SwitcherShortcut)] = [
            (nil, .optionTab),
            ("option", .optionTab),
            ("command", .commandTab),
            ("", .optionTab),
            ("control", .optionTab),
        ]
        for (stored, expected) in cases {
            XCTAssertEqual(SwitcherShortcut.resolve(stored), expected, "stored: \(stored ?? "nil")")
        }
    }
}
