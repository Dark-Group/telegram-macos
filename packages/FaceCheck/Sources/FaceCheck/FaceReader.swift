import CoreGraphics
import Vision

@available(macOS 14.0, *)
public final class FaceReader {
    private static let secondFaceShare: CGFloat = 0.5
    private static let noseTip = 3

    public init() {
    }

    func warmUp() throws {
        guard let frame = FaceFrame.blank else { return }
        _ = try read(frame)
        let landmarks = VNDetectFaceLandmarksRequest()
        landmarks.inputFaceObservations = [VNFaceObservation(boundingBox: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4))]
        try VNImageRequestHandler(cvPixelBuffer: frame.buffer).perform([landmarks])
    }

    public func read(_ image: FaceFrame) throws -> FaceReading {
        return try read(image, most: 1).first ?? FaceReading(faces: 0, frame: image.size)
    }

    func read(_ image: FaceFrame, most: Int) throws -> [FaceReading] {
        let frame = image.size
        let handler = VNImageRequestHandler(cvPixelBuffer: image.buffer)
        let rectangles = VNDetectFaceRectanglesRequest()
        rectangles.revision = VNDetectFaceRectanglesRequestRevision3
        try handler.perform([rectangles])
        let found = (rectangles.results ?? []).sorted { $0.boundingBox.height > $1.boundingBox.height }
        guard let largest = found.first else {
            return []
        }
        let faces = found.filter { $0.boundingBox.height > largest.boundingBox.height * Self.secondFaceShare }.count
        return try found.prefix(most).compactMap { face in
            let landmarks = VNDetectFaceLandmarksRequest()
            landmarks.revision = VNDetectFaceLandmarksRequestRevision3
            landmarks.inputFaceObservations = [face]
            try handler.perform([landmarks])
            guard let points = landmarks.results?.first?.landmarks, let anchors = Self.anchors(points, frame: frame) else { return nil }
            return FaceReading(
                faces: faces,
                face: VNImageRectForNormalizedRect(face.boundingBox, Int(frame.width), Int(frame.height)),
                frame: frame,
                anchors: anchors,
                turn: anchors.turn,
                lift: anchors.lift
            )
        }
    }

    private static func anchors(_ face: VNFaceLandmarks2D, frame: CGSize) -> FaceAnchors? {
        guard let first = face.leftPupil?.pointsInImage(imageSize: frame).first,
              let second = face.rightPupil?.pointsInImage(imageSize: frame).first,
              let crest = face.noseCrest?.pointsInImage(imageSize: frame),
              let lips = face.outerLips?.pointsInImage(imageSize: frame), crest.count > noseTip, !lips.isEmpty else {
            return nil
        }
        let (left, right) = first.x < second.x ? (first, second) : (second, first)
        let across = CGPoint(x: right.x - left.x, y: right.y - left.y)
        func along(_ point: CGPoint) -> CGFloat {
            return point.x * across.x + point.y * across.y
        }
        guard let leftMouth = lips.min(by: { along($0) < along($1) }),
              let rightMouth = lips.max(by: { along($0) < along($1) }) else {
            return nil
        }
        return FaceAnchors(leftEye: left, rightEye: right, nose: crest[noseTip], leftMouth: leftMouth, rightMouth: rightMouth)
    }
}
