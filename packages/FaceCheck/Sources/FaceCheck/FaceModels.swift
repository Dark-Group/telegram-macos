import CoreML
import CoreVideo
import CryptoKit
import Foundation

@available(macOS 14.0, *)
public final class FaceModels {
    public enum Failure: Error {
        case missing
        case damaged
    }

    public enum Recognition: String {
        case accurate = "r50"
        case light = "mbf"
    }

    public static let nearScale: CGFloat = 2.7
    public static let wideScale: CGFloat = 4

    public struct Liveness {
        public let near: Double
        public let wide: Double
        public let live: Double
        public let features: [Float]
    }

    private struct Head: Decodable {
        let weights: [Float]
        let bias: Float
    }

    private static let featuresPerModel = 128

    public let digest: Data
    private let recognition: MLModel
    private let liveness: MLModel
    private let screens: MLModel
    private let head: Head?

    private static func files(in folder: URL, _ recognition: Recognition) -> [URL] {
        return [recognition.rawValue, "live", "screen"].map { folder.appendingPathComponent("\($0).mlmodelc") }
    }

    public static func areInstalled(in folder: URL, recognition: Recognition = .accurate) -> Bool {
        return files(in: folder, recognition).allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    public init(folder: URL, recognition: Recognition = .accurate, units: MLComputeUnits = .cpuOnly) throws {
        let files = Self.files(in: folder, recognition)
        guard Self.areInstalled(in: folder, recognition: recognition) else {
            throw Failure.missing
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = units
        self.recognition = try MLModel(contentsOf: files[0], configuration: configuration)
        liveness = try MLModel(contentsOf: files[1], configuration: configuration)
        screens = try MLModel(contentsOf: files[2], configuration: configuration)
        head = try Self.head(folder.appendingPathComponent("live-head.json"))
        digest = try Self.digest(of: files, head: folder.appendingPathComponent("live-head.json"))
    }

    func warmUp() throws {
        let live = [UInt8](repeating: 128, count: FaceCrops.liveSide * FaceCrops.liveSide * 3)
        _ = try vector([UInt8](repeating: 128, count: FaceCrops.faceSide * FaceCrops.faceSide * 3))
        _ = try liveness(near: live, wide: live)
        _ = try FaceFrame.blank.flatMap(FaceCrops().whole).map { try screen($0, around: .zero) }
    }

    public func vector(_ face: [UInt8]) throws -> [Float] {
        let result = try answer(recognition, ["pixels": face], side: FaceCrops.faceSide)
        guard result.count == 512 else { throw Failure.damaged }
        return FaceMath.unit(result)
    }

    public func liveness(near: [UInt8], wide: [UInt8]) throws -> Liveness {
        let count = Self.featuresPerModel
        let result = try answer(liveness, ["near": near, "wide": wide], side: FaceCrops.liveSide)
        guard result.count == 2 * (count + 1) else { throw Failure.damaged }
        let answers = (near: Double(result[count]), wide: Double(result[2 * count + 1]))
        let features = Array(result[0 ..< count] + result[count + 1 ..< 2 * count + 1])
        let live = head.map { 1 / (1 + exp(-FaceMath.likeness($0.weights, features) - Double($0.bias))) }
        return Liveness(near: answers.near, wide: answers.wide, live: live ?? min(answers.near, answers.wide), features: features)
    }

    public func screen(_ picture: CVPixelBuffer, around face: CGRect) throws -> Double {
        let result = try answer(screens, ["picture": MLFeatureValue(pixelBuffer: picture)])
        guard result.count % 5 == 0 else { throw Failure.damaged }
        return stride(from: 0, to: result.count, by: 5).reduce(0) { best, at in
            let (width, height) = (CGFloat(result[at + 2]), CGFloat(result[at + 3]))
            let box = CGRect(x: CGFloat(result[at]) - width / 2, y: 1 - CGFloat(result[at + 1]) - height / 2, width: width, height: height)
            let fits = width > face.width * 0.75 && height > face.height * 0.75 && width < face.width * 5
            return fits && box.contains(CGPoint(x: face.midX, y: face.midY)) ? max(best, Double(result[at + 4])) : best
        }
    }

    private func answer(_ model: MLModel, _ pictures: [String: [UInt8]], side: Int) throws -> [Float] {
        return try answer(model, pictures.mapValues { pixels in
            guard pixels.count == side * side * 3 else { throw Failure.damaged }
            return MLFeatureValue(multiArray: MLMultiArray(MLShapedArray<Float>(scalars: pixels.map(Float.init), shape: [1, side, side, 3])))
        })
    }

    private func answer(_ model: MLModel, _ inputs: [String: MLFeatureValue]) throws -> [Float] {
        guard let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: inputs)).featureValue(for: "result")?.multiArrayValue else {
            throw Failure.damaged
        }
        return MLShapedArray<Float>(converting: output).scalars
    }

    private static func head(_ url: URL) throws -> Head? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let head = try JSONDecoder().decode(Head.self, from: Data(contentsOf: url))
        guard head.weights.count == 2 * featuresPerModel else { throw Failure.damaged }
        return head
    }

    private static func digest(of models: [URL], head: URL) throws -> Data {
        var hash = SHA256()
        for file in models.flatMap({ model in ["model.mil", "weights/weight.bin"].map { model.appendingPathComponent($0) } }) {
            hash.update(data: Data(SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe))))
        }
        if FileManager.default.fileExists(atPath: head.path) { hash.update(data: try Data(contentsOf: head)) }
        return Data(hash.finalize())
    }
}
