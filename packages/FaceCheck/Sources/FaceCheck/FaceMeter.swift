import Foundation

@available(macOS 14.0, *)
public final class FaceMeter {
    public struct Measurement {
        public var sample: FaceSample
        public var vector: [Float]?
        public var features = [Float]()
    }

    public static let framesPerScreenLook = 3

    public var template: FaceTemplate?
    private let models: FaceModels
    private let reader = FaceReader()
    private let crops = FaceCrops()

    public init(folder: URL) throws {
        models = try FaceModels(folder: folder)
        try models.warmUp()
        try reader.warmUp()
    }

    var digest: Data {
        return models.digest
    }

    public func measure(_ image: FaceFrame, time: Double, looksForScreen: Bool) throws -> Measurement {
        let reading = try reader.read(image)
        var sample = FaceSample(time: time, faces: reading.faces)
        guard let anchors = reading.anchors, let face = crops.aligned(image, anchors),
              let near = crops.surroundings(image, reading.face, scale: FaceModels.nearScale),
              let wide = crops.surroundings(image, reading.face, scale: FaceModels.wideScale) else {
            sample.faces = 0
            sample.brightness = crops.brightness(image)
            return Measurement(sample: sample)
        }
        let height = Double(reading.frame.height)
        sample.x = Double(reading.face.midX) / height
        sample.y = Double(reading.face.midY) / height
        sample.width = Double(reading.face.width) / height
        sample.height = Double(reading.face.height) / height
        sample.turn = reading.turn
        sample.lift = reading.lift
        let look = FaceLook(face)
        sample.brightness = look.brightness
        sample.sharpness = look.sharpness
        let vector = try models.vector(face)
        sample.likeness = template?.likeness(vector) ?? 0
        let liveness = try models.liveness(near: near, wide: wide)
        (sample.near, sample.wide, sample.live) = (liveness.near, liveness.wide, liveness.live)
        if looksForScreen, let whole = crops.whole(image) {
            let size = reading.frame
            let face = CGRect(x: reading.face.minX / size.width, y: reading.face.minY / size.height, width: reading.face.width / size.width, height: reading.face.height / size.height)
            sample.screen = try models.screen(whole, around: face)
        }
        return Measurement(sample: sample, vector: vector, features: liveness.features)
    }
}
