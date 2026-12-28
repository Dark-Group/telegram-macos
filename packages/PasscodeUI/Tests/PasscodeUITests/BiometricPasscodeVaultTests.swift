import CryptoKit
import LocalAuthentication
import XCTest
@testable import PasscodeUI

@available(macOS 10.15, *)
final class BiometricPasscodeVaultTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("vault-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func vault(usable: @escaping () -> Bool = { true }) -> BiometricPasscodeVault {
        return BiometricPasscodeVault(url: folder.appendingPathComponent("vault"), key: .init(create: {
            let key = P256.KeyAgreement.PrivateKey()
            return (key.rawRepresentation, key.publicKey)
        }, sharedSecret: { blob, publicKey, _ in
            guard usable() else { throw LAError(.biometryNotEnrolled) }
            return try P256.KeyAgreement.PrivateKey(rawRepresentation: blob).sharedSecretFromKeyAgreement(with: publicKey)
        }))
    }

    func testThePasscodeComesBackExactly() throws {
        let vault = vault()
        for passcode in ["correct horse 42", "пароль-№7-långt", " spaces kept 1 "] {
            try vault.save(passcode)
            XCTAssertEqual(try vault.open(LAContext()), passcode)
        }
    }

    func testTheFileIsPrivateAndHoldsNoPasscode() throws {
        let vault = vault()
        try vault.save("correct horse 42")
        let data = try Data(contentsOf: vault.url)
        XCTAssertNil(data.range(of: Data("correct".utf8)))
        XCTAssertNil(data.range(of: Data(Data("correct horse 42".utf8).base64EncodedString().utf8)))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: vault.url.path)[.posixPermissions] as? Int, 0o600)
    }

    func testEverySaveMakesANewKey() throws {
        let vault = vault()
        try vault.save("correct horse 42")
        let first = try Data(contentsOf: vault.url)
        try vault.save("correct horse 42")
        XCTAssertNotEqual(try Data(contentsOf: vault.url), first)
    }

    func testAKeyThatNoLongerWorksGivesNoPasscode() throws {
        var usable = true
        let vault = vault(usable: { usable })
        try vault.save("correct horse 42")
        usable = false
        XCTAssertThrowsError(try vault.open(LAContext()))
    }

    func testDamagedAndMissingFilesFail() throws {
        let vault = vault()
        XCTAssertFalse(vault.exists)
        XCTAssertThrowsError(try vault.open(LAContext()))
        try vault.save("correct horse 42")
        XCTAssertTrue(vault.exists)
        var record = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: vault.url)) as? [String: Any])
        var box = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(record["box"] as? String)))
        box[box.count - 1] ^= 1
        record["box"] = box.base64EncodedString()
        try JSONSerialization.data(withJSONObject: record).write(to: vault.url)
        XCTAssertThrowsError(try vault.open(LAContext()))
        try Data(repeating: 0x7b, count: 100_000).write(to: vault.url)
        XCTAssertThrowsError(try vault.open(LAContext()))
        vault.remove()
        XCTAssertFalse(vault.exists)
    }

    func testOnlyALongPasscodeWithLettersAndDigitsIsASpareKey() {
        XCTAssertTrue(StrictTouchId.isSpareKey("abcdefghi1"))
        XCTAssertTrue(StrictTouchId.isSpareKey("пароль пароль 1"))
        for passcode in ["", "1234", "abcdefgh1", "1234567890", "abcdefghij"] {
            XCTAssertFalse(StrictTouchId.isSpareKey(passcode), passcode)
        }
    }

    func testEveryFailureEndsAtThePasscode() {
        XCTAssertEqual(StrictTouchId.failure(LAError(.userCancel)), .cancelled)
        XCTAssertEqual(StrictTouchId.failure(LAError(.authenticationFailed)), .cancelled)
        XCTAssertEqual(StrictTouchId.failure(LAError(.systemCancel)), .unavailable)
        XCTAssertEqual(StrictTouchId.failure(LAError(.biometryLockout)), .unavailable)
        XCTAssertEqual(StrictTouchId.failure(LAError(.biometryNotAvailable)), .unavailable)
        XCTAssertEqual(StrictTouchId.failure(LAError(.biometryNotEnrolled)), .unavailable)
        XCTAssertEqual(StrictTouchId.readFailure(LAError(.userCancel)), .cancelled)
        XCTAssertEqual(StrictTouchId.readFailure(LAError(.authenticationFailed)), .unreadable)
        XCTAssertEqual(StrictTouchId.readFailure(CryptoKitError.authenticationFailure), .unreadable)
    }
}
