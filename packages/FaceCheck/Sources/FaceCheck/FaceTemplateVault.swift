import CryptoKit
import Foundation
import Security

@available(macOS 14.0, *)
public struct FaceTemplateVault {
    struct Key {
        var create: () throws -> (blob: Data, publicKey: P256.KeyAgreement.PublicKey)
        var sharedSecret: (Data, P256.KeyAgreement.PublicKey) throws -> SharedSecret

        static let secureEnclave = Key(create: {
            guard SecureEnclave.isAvailable, let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .privateKeyUsage, nil) else {
                throw Failure.unavailable
            }
            let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
            return (key.dataRepresentation, key.publicKey)
        }, sharedSecret: { blob, publicKey in
            return try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: blob).sharedSecretFromKeyAgreement(with: publicKey)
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
    private static let maximumSize = 1024 * 1024

    let url: URL
    var key = Key.secureEnclave

    public init(url: URL) {
        self.url = url
    }

    init(url: URL, key: Key) {
        self.url = url
        self.key = key
    }

    public var exists: Bool {
        return FileManager.default.fileExists(atPath: url.path)
    }

    public func save(_ template: FaceTemplate) throws {
        let (blob, publicKey) = try key.create()
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let sealingKey = Self.sealingKey(try ephemeral.sharedSecretFromKeyAgreement(with: publicKey), ephemeral: ephemeral.publicKey)
        guard let box = try AES.GCM.seal(PropertyListEncoder.binary.encode(template), using: sealingKey).combined else {
            throw Failure.damaged
        }
        let record = Record(version: Self.version, key: blob, ephemeral: ephemeral.publicKey.rawRepresentation, box: box)
        try PropertyListEncoder.binary.encode(record).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public func open() throws -> FaceTemplate {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: Self.maximumSize) else { throw Failure.damaged }
        let record = try PropertyListDecoder().decode(Record.self, from: data)
        guard record.version == Self.version else { throw Failure.damaged }
        let ephemeral = try P256.KeyAgreement.PublicKey(rawRepresentation: record.ephemeral)
        let secret = try key.sharedSecret(record.key, ephemeral)
        let opened = try AES.GCM.open(try AES.GCM.SealedBox(combined: record.box), using: Self.sealingKey(secret, ephemeral: ephemeral))
        let template = try PropertyListDecoder().decode(FaceTemplate.self, from: opened)
        guard !template.vectors.isEmpty, template.vectors.count <= FaceTemplate.mostVectors, template.vectors.allSatisfy({ $0.count == 512 }) else {
            throw Failure.damaged
        }
        return template
    }

    public func remove() throws {
        guard exists else { return }
        try FileManager.default.removeItem(at: url)
    }

    private static func sealingKey(_ secret: SharedSecret, ephemeral: P256.KeyAgreement.PublicKey) -> SymmetricKey {
        return secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: ephemeral.rawRepresentation, sharedInfo: Data("messenger.face-template.v1".utf8), outputByteCount: 32)
    }
}

private extension PropertyListEncoder {
    static var binary: PropertyListEncoder {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return encoder
    }
}
