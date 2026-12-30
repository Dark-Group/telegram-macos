import Foundation

public enum ProtectedChatsFile {
    public static func data(_ chats: [Int64]) -> Data {
        return Data(chats.flatMap { chat in
            (0 ..< 8).map { UInt8(truncatingIfNeeded: chat >> ($0 * 8)) }
        })
    }

    public static func chats(_ data: Data) -> [Int64]? {
        let bytes = [UInt8](data)
        guard bytes.count % 8 == 0 else { return nil }
        return stride(from: 0, to: bytes.count, by: 8).map { start in
            (0 ..< 8).reduce(Int64(0)) { $0 | Int64(bytes[start + $1]) << ($1 * 8) }
        }
    }
}
