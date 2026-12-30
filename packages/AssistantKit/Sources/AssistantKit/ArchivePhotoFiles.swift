import CryptoKit
import Foundation

struct ArchivePhotoFiles {
    struct NotSupported: Error {}

    static let folder = "photos"

    let directory: URL
    let key: Data

    init(archive: URL, key: Data) {
        directory = archive.appendingPathComponent(Self.folder, isDirectory: true)
        self.key = key
    }

    func write(_ data: Data) throws -> String {
        guard #available(macOS 10.15, *) else { throw NotSupported() }
        let name = UUID().uuidString
        guard let sealed = try AES.GCM.seal(data, using: photoKey, authenticating: Data(name.utf8)).combined else { throw NotSupported() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try sealed.write(to: directory.appendingPathComponent(name), options: .atomic)
        return name
    }

    func read(_ name: String) -> Data? {
        guard #available(macOS 10.15, *), UUID(uuidString: name) != nil,
              let data = try? Data(contentsOf: directory.appendingPathComponent(name)),
              let sealed = try? AES.GCM.SealedBox(combined: data) else { return nil }
        return try? AES.GCM.open(sealed, using: photoKey, authenticating: Data(name.utf8))
    }

    func exists(_ name: String) -> Bool {
        return FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
    }

    func names() -> [String] {
        return (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    }

    func remove(_ names: [String]) {
        for name in names {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    @available(macOS 10.15, *)
    private var photoKey: SymmetricKey {
        return SymmetricKey(data: HMAC<SHA256>.authenticationCode(for: Data("messenger.archive.photos".utf8), using: SymmetricKey(data: key)))
    }
}
