import AppKit
import XCTest
@testable import TGUIKit

final class NavigationHoldTests: XCTestCase {
    private final class Page: ViewController {
        override func viewDidLoad() {
            super.viewDidLoad()
            readyOnce()
        }
    }

    override func tearDown() {
        MajorNavigationController.holds = nil
        super.tearDown()
    }

    private func makeNavigation() -> (HeadlessNavigationWindow, MajorNavigationController) {
        let window = HeadlessNavigationWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 480), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let navigation = MajorNavigationController(Page.self, ViewController(), window)
        navigation._frameRect = NSRect(x: 0, y: 0, width: 640, height: 480)
        window.contentView?.addSubview(navigation.view)
        return (window, navigation)
    }

    func testAHeldPageLoadsNoViewAndIsNotInTheStack() {
        let (window, navigation) = makeNavigation(), held = Page(), cover = ViewController()
        cover.ready.set(.single(true))
        var retry: (() -> Void)?
        MajorNavigationController.holds = { navigation, controller, animated, style, clearStack, shouldPresent in
            guard controller === held, retry == nil else { return false }
            retry = { navigation.push(controller, animated, style: style, clearStack: clearStack, while: shouldPresent) }
            navigation.push(cover, false, style: ViewControllerStyle.none, clearStack: true)
            return true
        }
        navigation.push(held, false)
        XCTAssertFalse(held.isLoaded())
        XCTAssertNil(navigation.index(of: held))
        XCTAssertTrue(navigation.controller === cover)
        retry?()
        XCTAssertTrue(held.isLoaded())
        XCTAssertTrue(navigation.controller === held)
        XCTAssertNil(navigation.index(of: cover))
        withExtendedLifetime(window) {}
    }

    func testWithoutAHookEveryPageIsPushedAsBefore() {
        let (window, navigation) = makeNavigation(), page = Page()
        navigation.push(page, false)
        XCTAssertTrue(navigation.controller === page)
        withExtendedLifetime(window) {}
    }
}
