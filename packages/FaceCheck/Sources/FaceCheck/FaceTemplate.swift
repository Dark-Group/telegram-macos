import Foundation

public struct FaceTemplate: Codable, Equatable {
    public static let mostVectors = 40

    public let models: Data
    public private(set) var vectors: [[Float]]

    public init(models: Data, vectors: [[Float]] = []) {
        self.models = models
        self.vectors = vectors
    }

    public func likeness(_ vector: [Float]) -> Double {
        return vectors.map { FaceMath.likeness($0, vector) }.max() ?? 0
    }

    public mutating func add(_ more: [[Float]]) {
        vectors = Array((vectors + more).suffix(Self.mostVectors))
    }
}
