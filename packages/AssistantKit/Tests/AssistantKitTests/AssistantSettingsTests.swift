import AssistantKit
import XCTest

final class AssistantSettingsTests: XCTestCase {
    func testSwitchIsOffUntilTurnedOnAndIsRemembered() throws {
        let suite = "AssistantSettingsTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertFalse(AssistantSettings(defaults: defaults).isEnabled)
        AssistantSettings(defaults: defaults).isEnabled = true
        XCTAssertTrue(AssistantSettings(defaults: defaults).isEnabled)
    }
}
