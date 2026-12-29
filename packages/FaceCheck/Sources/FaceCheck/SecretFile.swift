import CryptoKit
import Foundation
import Security

@available(macOS 14.0, *)
public struct SecretFile {
    public struct Key {
        var create: () throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey)
        var sharedSecret: (Data, P256.KeyAgreement.PublicKey) throws -> SharedSecret

        public static let secureEnclave = Key(create: {
            guard SecureEnclave.isAvailable, let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .privateKeyUsage, nil) else {
                throw Failure.unavailable
            }
            let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
            return (key.dataRepresentation, key.publicKey)
        }, sharedSecret: { blob, publicKey in
            return try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: blob).sharedSecretFromKeyAgreement(with: publicKey)
        })
    }

    public enum Failure: Error {
        case unavailable
        case damaged
        case replaced
    }

    private struct Record: Codable {
        let version: Int
        let key: Data
        let ephemeral: Data
        let box: Data
    }

    private static let version = 1
    private static let maximumSize = 1024 * 1024

    let url: URL
    let purpose: String
    var key = Key.secureEnclave

    var exists: Bool {
        return FileManager.default.fileExists(atPath: url.path)
    }

    func save(_ secret: Data) throws -> Data {
        let (blob, publicKey) = try key.create()
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let sealingKey = sealingKey(try ephemeral.sharedSecretFromKeyAgreement(with: publicKey), ephemeral: ephemeral.publicKey)
        guard let box = try AES.GCM.seal(secret, using: sealingKey).combined else {
            throw Failure.damaged
        }
        let record = Record(version: Self.version, key: blob, ephemeral: ephemeral.publicKey.rawRepresentation, box: box)
        let data = try PropertyListEncoder.binary.encode(record)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return Self.seal(data)
    }

    func open(seal: Data? = nil) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: Self.maximumSize) else { throw Failure.damaged }
        guard seal == nil || seal == Self.seal(data) else { throw Failure.replaced }
        let record = try PropertyListDecoder().decode(Record.self, from: data)
        guard record.version == Self.version else { throw Failure.damaged }
        let ephemeral = try P256.KeyAgreement.PublicKey(rawRepresentation: record.ephemeral)
        let shared = try key.sharedSecret(record.key, ephemeral)
        return try AES.GCM.open(try AES.GCM.SealedBox(combined: record.box), using: sealingKey(shared, ephemeral: ephemeral))
    }

    func remove() throws {
        guard exists else { return }
        try FileManager.default.removeItem(at: url)
    }

    private static func seal(_ data: Data) -> Data {
        return Data(SHA256.hash(data: data))
    }

    private func sealingKey(_ secret: SharedSecret, ephemeral: P256.KeyAgreement.PublicKey) -> SymmetricKey {
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: ephemeral.rawRepresentation, sharedInfo: Data(purpose.utf8), outputByteCount: 32)
    }
}

extension PropertyListEncoder {
    static var binary: PropertyListEncoder {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return encoder
    }
}
