import CoreGraphics
import CoreML
import CoreVideo
import VideoToolbox

@available(macOS 14.0, *)
public struct FaceFrame {
    public let picture: CGImage
    let buffer: CVPixelBuffer

    public init?(_ picture: CGImage) {
        guard let copy = try? MLFeatureValue(cgImage: picture, pixelsWide: picture.width, pixelsHigh: picture.height, pixelFormatType: kCVPixelFormatType_32BGRA, options: nil),
              let buffer = copy.imageBufferValue else { return nil }
        self.picture = picture
        self.buffer = buffer
    }

    init?(_ buffer: CVPixelBuffer) {
        var picture: CGImage?
        VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &picture)
        guard let picture else { return nil }
        self.picture = picture
        self.buffer = buffer
    }

    static var blank: FaceFrame? {
        return emptyBuffer(width: 640, height: 360, format: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange).flatMap(FaceFrame.init)
    }

    static func emptyBuffer(width: Int, height: Int, format: OSType) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &buffer)
        return buffer
    }

    var size: CGSize {
        return CGSize(width: picture.width, height: picture.height)
    }
}
