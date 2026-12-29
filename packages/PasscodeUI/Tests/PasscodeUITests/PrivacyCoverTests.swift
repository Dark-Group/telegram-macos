import AppKit
import XCTest
@testable import PasscodeUI

@available(macOS 14.0, *)
final class PrivacyCoverTests: XCTestCase {
    private func window(_ level: NSWindow.Level) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 150), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.level = level
        return window
    }

    func testTheCoverIsAboveItsWindowAlsoOverTheMediaViewer() {
        for (level, expected) in [(NSWindow.Level.normal, NSWindow.Level.normal), (.modalPanel, .modalPanel), (.popUpMenu, .screenSaver), (.screenSaver, .screenSaver)] {
            let window = window(level)
            let cover = PrivacyCover(over: window, state: PrivacyShieldState())
            XCTAssertEqual(cover.level, expected)
            XCTAssertTrue(cover.covered === window)
            XCTAssertTrue(window.childWindows?.contains(cover) == true)
            cover.close()
            XCTAssertTrue(window.childWindows?.contains(cover) == true)
            cover.takeOff()
            XCTAssertFalse(window.childWindows?.contains(cover) == true)
        }
    }

    func testTheMenuBarKeepsOnlyHidingLockingAndQuitting() {
        let menu = NSMenu()
        let entries: [(String, String, NSEvent.ModifierFlags)] = [("Hide", "h", .command), ("Hide Others", "h", [.command, .option]), ("Quit", "q", .command), ("Copy", "c", .command), ("Search", "", .command)]
        let holder = NSMenuItem()
        let submenu = NSMenu()
        for (title, key, modifiers) in entries {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            submenu.addItem(item)
        }
        holder.submenu = submenu
        menu.addItem(holder)
        XCTAssertEqual(PrivacyShield.shortMenu(menu).items.first?.submenu?.items.map(\.title), ["Hide", "Quit"])
        XCTAssertEqual(submenu.items.count, entries.count)
    }
}
