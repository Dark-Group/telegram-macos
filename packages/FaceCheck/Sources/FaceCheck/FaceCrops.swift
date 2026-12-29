import CoreGraphics
import CoreVideo
import Foundation
import VideoToolbox

@available(macOS 14.0, *)
public final class FaceCrops {
    public static let faceSide = 112
    public static let liveSide = 80
    public static let screenSide = 640
    private static let detectorWidth: CGFloat = 0.87
    private static let detectorHeight: CGFloat = 1.18
    private static let detectorRise: CGFloat = 0.07
    private static let template = [
        CGPoint(x: 38.2946, y: 51.6963),
        CGPoint(x: 73.5318, y: 51.5014),
        CGPoint(x: 56.0252, y: 71.7366),
        CGPoint(x: 41.5493, y: 92.3655),
        CGPoint(x: 70.7299, y: 92.2041),
    ].map { CGPoint(x: $0.x + 0.5, y: CGFloat(faceSide) - $0.y - 0.5) }

    private var scaler: VTPixelTransferSession?

    public init() {
    }

    public func aligned(_ frame: FaceFrame, _ anchors: FaceAnchors) -> [UInt8]? {
        return pixels(frame, side: Self.faceSide, Self.placement(of: anchors))
    }

    public func surroundings(_ frame: FaceFrame, _ face: CGRect, scale: CGFloat) -> [UInt8]? {
        guard let area = Self.area(around: face, in: frame.size, scale: scale) else { return nil }
        let place = CGAffineTransform(translationX: -area.minX, y: -area.minY)
            .concatenating(CGAffineTransform(scaleX: CGFloat(Self.liveSide) / area.width, y: CGFloat(Self.liveSide) / area.height))
        return pixels(frame, side: Self.liveSide, place)
    }

    static func area(around face: CGRect, in frame: CGSize, scale: CGFloat) -> CGRect? {
        guard face.width > 0, face.height > 0 else { return nil }
        let height = face.height * detectorHeight
        let width = face.width * detectorWidth
        let limit = min(scale, frame.height / height, frame.width / width)
        let size = CGSize(width: width * limit, height: height * limit)
        let x = face.midX - size.width / 2
        let y = face.midY + height * detectorRise - size.height / 2
        return CGRect(x: min(max(0, x), frame.width - size.width), y: min(max(0, y), frame.height - size.height), width: size.width, height: size.height)
    }

    public func whole(_ frame: FaceFrame) -> CVPixelBuffer? {
        if scaler == nil { VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &scaler) }
        guard let scaler, let small = FaceFrame.emptyBuffer(width: Self.screenSide, height: Self.screenSide, format: kCVPixelFormatType_32BGRA) else { return nil }
        return VTPixelTransferSessionTransferImage(scaler, from: frame.buffer, to: small) == noErr ? small : nil
    }

    public func brightness(_ frame: FaceFrame) -> Double {
        let side = 16
        let place = CGAffineTransform(scaleX: CGFloat(side) / frame.size.width, y: CGFloat(side) / frame.size.height)
        guard let small = pixels(frame, side: side, place) else { return 0 }
        return zip(small, (0 ..< small.count).map { [0.299, 0.587, 0.114][$0 % 3] }).reduce(0) { $0 + Double($1.0) * $1.1 } / Double(side * side)
    }

    static func placement(of anchors: FaceAnchors) -> CGAffineTransform {
        let from = mean(anchors.points)
        let to = mean(template)
        var a: CGFloat = 0
        var b: CGFloat = 0
        var spread: CGFloat = 0
        for (point, target) in zip(anchors.points, template) {
            let p = CGPoint(x: point.x - from.x, y: point.y - from.y)
            let q = CGPoint(x: target.x - to.x, y: target.y - to.y)
            a += p.x * q.x + p.y * q.y
            b += p.x * q.y - p.y * q.x
            spread += p.x * p.x + p.y * p.y
        }
        guard spread > 0 else { return .identity }
        a /= spread
        b /= spread
        return CGAffineTransform(a: a, b: b, c: -b, d: a, tx: to.x - a * from.x + b * from.y, ty: to.y - b * from.x - a * from.y)
    }

    private static func mean(_ points: [CGPoint]) -> CGPoint {
        let count = CGFloat(points.count)
        return CGPoint(x: points.map(\.x).reduce(0, +) / count, y: points.map(\.y).reduce(0, +) / count)
    }

    private func pixels(_ frame: FaceFrame, side: Int, _ place: CGAffineTransform) -> [UInt8]? {
        guard let space = frame.picture.colorSpace?.model == .rgb ? frame.picture.colorSpace : CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return nil
        }
        context.interpolationQuality = hypot(place.a, place.b) < 0.5 ? .medium : .low
        context.concatenate(place)
        context.draw(frame.picture, in: CGRect(origin: .zero, size: frame.size))
        guard let picture = context.makeImage(), let data = picture.dataProvider?.data as Data? else { return nil }
        let row = picture.bytesPerRow
        return (0 ..< side).flatMap { y -> [UInt8] in
            let line = [UInt8](data[data.startIndex + y * row ..< data.startIndex + y * row + side * 4])
            return stride(from: 0, to: side * 4, by: 4).flatMap { line[$0 ..< $0 + 3] }
        }
    }
}
