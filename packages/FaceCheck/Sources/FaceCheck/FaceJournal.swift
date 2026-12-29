import CryptoKit
import Foundation

@available(macOS 14.0, *)
public final class FaceJournal {
    public static let mostEvents = 2000
    public static let changed = Notification.Name("FaceJournalChanged")

    private let folder: URL
    private let keyFile: SecretFile
    private static let queue = DispatchQueue(label: "FaceJournal", qos: .utility)
    private var key: SymmetricKey?

    public init(folder: URL, key: SecretFile.Key = .secureEnclave) {
        self.folder = folder
        keyFile = SecretFile(url: folder.appendingPathComponent("key"), purpose: "messenger.face-journal.v1", key: key)
    }

    public func add(_ event: FaceEvent, picture: Data?, keepDays: Int, completion: @escaping (Bool) -> Void = { _ in }) {
        Self.queue.async { [self] in
            var event = event
            event.hasPicture = false
            do {
                let key = try openKey(creating: true)
                if let picture {
                    try write(picture, name(event.id, "picture"), key)
                    event.hasPicture = true
                }
                try write(PropertyListEncoder.binary.encode(event), name(event.id, "event"), key)
                removeOld(keepDays: keepDays, now: Date())
                Self.tell()
                completion(true)
            } catch {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name(event.id, "picture")))
                completion(false)
            }
        }
    }

    public func events(_ completion: @escaping ([FaceEvent]) -> Void) {
        Self.queue.async { [self] in
            guard let key = try? openKey(creating: false) else {
                completion([])
                return
            }
            completion(ids().reversed().compactMap { id in
                let event = (try? read(name(id, "event"), key)).flatMap { try? PropertyListDecoder().decode(FaceEvent.self, from: $0) }
                return event?.id == id ? event : nil
            })
        }
    }

    public func picture(_ id: String, _ completion: @escaping (Data?) -> Void) {
        Self.queue.async { [self] in
            guard ids().contains(id), let key = try? openKey(creating: false) else {
                completion(nil)
                return
            }
            completion(try? read(name(id, "picture"), key))
        }
    }

    public func clean(keepDays: Int, now: Date = Date()) {
        Self.queue.async { [self] in
            removeOld(keepDays: keepDays, now: now)
            Self.tell()
        }
    }

    public func clear(_ completion: @escaping () -> Void = {}) {
        Self.queue.async { [self] in
            key = nil
            try? FileManager.default.removeItem(at: folder)
            Self.tell()
            completion()
        }
    }

    private static func tell() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
    }

    private func openKey(creating: Bool) throws -> SymmetricKey {
        if let key { return key }
        if keyFile.exists {
            let key = SymmetricKey(data: try keyFile.open())
            self.key = key
            return key
        }
        guard creating else { throw SecretFile.Failure.unavailable }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let secret = Data((0 ..< 32).map { _ in UInt8.random(in: .min ... .max) })
        _ = try keyFile.save(secret)
        let key = SymmetricKey(data: secret)
        self.key = key
        return key
    }

    private func removeOld(keepDays: Int, now: Date) {
        let oldest = FaceEvent.stamp(now.addingTimeInterval(-Double(keepDays) * 86_400))
        let ids = ids()
        let old = ids.filter { $0 < oldest } + ids.dropLast(Self.mostEvents)
        for id in Set(old) {
            for kind in ["event", "picture"] { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name(id, kind))) }
        }
    }

    private func ids() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.filter { $0.hasSuffix(".event") }.map { String($0.dropLast(6)) }.sorted()
    }

    private func name(_ id: String, _ kind: String) -> String {
        return "\(id).\(kind)"
    }

    private func write(_ data: Data, _ name: String, _ key: SymmetricKey) throws {
        let url = folder.appendingPathComponent(name)
        guard let box = try AES.GCM.seal(data, using: key, authenticating: Data(name.utf8)).combined else { throw SecretFile.Failure.damaged }
        try box.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func read(_ name: String, _ key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: folder.appendingPathComponent(name)))
        return try AES.GCM.open(box, using: key, authenticating: Data(name.utf8))
    }
}
