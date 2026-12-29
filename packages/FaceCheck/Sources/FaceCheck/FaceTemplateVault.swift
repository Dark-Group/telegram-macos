import Foundation

@available(macOS 14.0, *)
public struct FaceTemplateVault {
    private let file: SecretFile

    public init(url: URL, key: SecretFile.Key = .secureEnclave) {
        file = SecretFile(url: url, purpose: "messenger.face-template.v1", key: key)
    }

    var url: URL {
        return file.url
    }

    public var exists: Bool {
        return file.exists
    }

    @discardableResult
    public func save(_ template: FaceTemplate) throws -> Data {
        return try file.save(PropertyListEncoder.binary.encode(template))
    }

    public func open(seal: Data) throws -> FaceTemplate {
        return try decode(file.open(seal: seal))
    }

    public func openUnverified() throws -> FaceTemplate {
        return try decode(file.open())
    }

    private func decode(_ data: Data) throws -> FaceTemplate {
        let template = try PropertyListDecoder().decode(FaceTemplate.self, from: data)
        guard !template.vectors.isEmpty, template.vectors.count <= FaceTemplate.mostVectors, template.vectors.allSatisfy({ $0.count == 512 }) else {
            throw SecretFile.Failure.damaged
        }
        return template
    }

    public func remove() throws {
        try file.remove()
    }
}
