import CryptoKit
import Foundation
import LocalAuthentication
import Security

@available(macOS 10.15, *)
struct BiometricPasscodeVault {
    struct Key {
        var create: () throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey)
        var sharedSecret: (Data, P256.KeyAgreement.PublicKey, LAContext) throws -> SharedSecret

        static let secureEnclave = Key(create: {
            guard SecureEnclave.isAvailable, let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .biometryCurrentSet], nil) else {
                throw Failure.unavailable
            }
            let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
            return (key.dataRepresentation, key.publicKey)
        }, sharedSecret: { blob, publicKey, context in
            return try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: blob, authenticationContext: context).sharedSecretFromKeyAgreement(with: publicKey)
        })
    }

    enum Failure: Error {
        case unavailable
        case damaged
    }

    private struct Record: Codable {
        let version: Int
        let key: Data
        let ephemeral: Data
        let box: Data
    }

    private static let version = 1
    private static let maximumSize = 16 * 1024

    let url: URL
    var key = Key.secureEnclave

    var exists: Bool {
        return FileManager.default.fileExists(atPath: url.path)
    }

    func save(_ passcode: String) throws {
        let (blob, publicKey) = try key.create()
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let sealingKey = Self.sealingKey(try ephemeral.sharedSecretFromKeyAgreement(with: publicKey), ephemeral: ephemeral.publicKey)
        guard let box = try AES.GCM.seal(Data(passcode.utf8), using: sealingKey).combined else {
            throw Failure.damaged
        }
        let record = Record(version: Self.version, key: blob, ephemeral: ephemeral.publicKey.rawRepresentation, box: box)
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    func open(_ context: LAContext) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { handle.closeFile() }
        let data = handle.readData(ofLength: Self.maximumSize)
        let record = try JSONDecoder().decode(Record.self, from: data)
        guard record.version == Self.version else {
            throw Failure.damaged
        }
        let ephemeral = try P256.KeyAgreement.PublicKey(rawRepresentation: record.ephemeral)
        let secret = try key.sharedSecret(record.key, ephemeral, context)
        let opened = try AES.GCM.open(try AES.GCM.SealedBox(combined: record.box), using: Self.sealingKey(secret, ephemeral: ephemeral))
        guard let passcode = String(data: opened, encoding: .utf8), !passcode.isEmpty else {
            throw Failure.damaged
        }
        return passcode
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    private static func sealingKey(_ secret: SharedSecret, ephemeral: P256.KeyAgreement.PublicKey) -> SymmetricKey {
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: ephemeral.rawRepresentation, sharedInfo: Data("messenger.passcode-vault.v1".utf8), outputByteCount: 32)
    }
}
