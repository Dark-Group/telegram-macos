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
            let cover = PrivacyCover(over: window, cornerRadius: 16, state: PrivacyShieldState())
            XCTAssertEqual(cover.level, expected)
            XCTAssertTrue(cover.covered === window)
            XCTAssertTrue(window.childWindows?.contains(cover) == true)
            cover.close()
            XCTAssertTrue(window.childWindows?.contains(cover) == true)
            cover.takeOff()
            XCTAssertFalse(window.childWindows?.contains(cover) == true)
        }
    }

    func testTheCoverHasTheCornersOfItsWindow() throws {
        let titled = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 150), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        titled.isReleasedWhenClosed = false
        XCTAssertEqual(PrivacyCover.radius(titled, titled: 16), 16)
        let cover = PrivacyCover(over: titled, cornerRadius: 16, state: PrivacyShieldState())
        XCTAssertEqual(try XCTUnwrap(cover.contentView as? NSVisualEffectView).maskImage?.capInsets.left, 16)
        cover.takeOff()

        let viewer = window(.normal)
        XCTAssertEqual(PrivacyCover.radius(viewer, titled: 16), 0)
        let square = PrivacyCover(over: viewer, cornerRadius: 16, state: PrivacyShieldState())
        XCTAssertNil(try XCTUnwrap(square.contentView as? NSVisualEffectView).maskImage)
        viewer.contentView?.wantsLayer = true
        viewer.contentView?.layer?.cornerRadius = 8
        square.fit()
        XCTAssertEqual(try XCTUnwrap(square.contentView as? NSVisualEffectView).maskImage?.capInsets.left, 8)
        square.takeOff()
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
