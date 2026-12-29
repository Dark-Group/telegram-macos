import CoreGraphics
import CryptoKit
import XCTest
@testable import FaceCheck

@available(macOS 14.0, *)
final class FacePartsTests: XCTestCase {
    private let anchors = FaceAnchors(
        leftEye: CGPoint(x: 38.7946, y: 59.8037), rightEye: CGPoint(x: 74.0318, y: 59.9986), nose: CGPoint(x: 56.5252, y: 39.7634),
        leftMouth: CGPoint(x: 42.0493, y: 19.1345), rightMouth: CGPoint(x: 71.2299, y: 19.2959)
    )

    private func moved(_ move: (CGPoint) -> CGPoint) -> FaceAnchors {
        return FaceAnchors(leftEye: move(anchors.leftEye), rightEye: move(anchors.rightEye), nose: move(anchors.nose), leftMouth: move(anchors.leftMouth), rightMouth: move(anchors.rightMouth))
    }

    private func slope(_ side: Int) throws -> FaceFrame {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let bytes = Data((0 ..< side * side).flatMap { index -> [UInt8] in [UInt8(index % side * 255 / side), 0, 0, 255] })
        let provider = try XCTUnwrap(CGDataProvider(data: bytes as CFData))
        return try XCTUnwrap(FaceFrame(XCTUnwrap(CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        ))))
    }

    func testAFaceTwiceAsLargeShiftedAndTiltedComesBackToItsPlace() {
        let angle = 0.3
        let turned = moved { CGPoint(x: 2 * ($0.x * cos(angle) - $0.y * sin(angle)) + 200, y: 2 * ($0.x * sin(angle) + $0.y * cos(angle)) + 60) }
        let placement = FaceCrops.placement(of: turned)
        for (point, target) in zip(turned.points, anchors.points) {
            let placed = point.applying(placement)
            XCTAssertEqual(placed.x, target.x, accuracy: 0.01)
            XCTAssertEqual(placed.y, target.y, accuracy: 0.01)
        }
    }

    func testTheAlignedFaceIsReadFromTheRightPlace() throws {
        let face = try XCTUnwrap(FaceCrops().aligned(try slope(500), moved { CGPoint(x: $0.x * 2 + 100, y: $0.y * 2 + 60) }))
        XCTAssertEqual(face.count, 112 * 112 * 3)
        XCTAssertEqual(Double(face[(56 * 112 + 56) * 3]), (56.5 * 2 + 100) / 500 * 255, accuracy: 2)
    }

    func testTheSurroundingsStayInsideThePicture() throws {
        let frame = CGSize(width: 1280, height: 720)
        for face in [CGRect(x: 500, y: 200, width: 200, height: 200), CGRect(x: 0, y: 0, width: 200, height: 200), CGRect(x: 900, y: 300, width: 400, height: 400)] {
            for scale in [FaceModels.nearScale, FaceModels.wideScale] {
                let area = try XCTUnwrap(FaceCrops.area(around: face, in: frame, scale: scale))
                XCTAssertTrue(CGRect(origin: .zero, size: frame).insetBy(dx: -0.01, dy: -0.01).contains(area))
                XCTAssertGreaterThan(area.width, face.width * 0.8)
            }
        }
        XCTAssertNil(FaceCrops.area(around: .zero, in: frame, scale: 4))
        let crop = try XCTUnwrap(FaceCrops().surroundings(slope(1000), CGRect(x: 450, y: 450, width: 100, height: 100), scale: 2.7))
        XCTAssertEqual(crop.count, 80 * 80 * 3)
        XCTAssertEqual(Double(crop[(40 * 80 + 40) * 3]), 0.5 * 255, accuracy: 3)
        XCTAssertEqual(Double(crop[(40 * 80 + 1) * 3]), (500 - 117 + 4) / 1000 * 255, accuracy: 3)
    }

    func testTiltingAFlatPhotoIsNoTurnAndNoLift() {
        for (width, height) in [(1.0, 1.0), (0.5, 1.0), (1.0, 0.5), (0.7, 0.9)] {
            let tilted = moved { CGPoint(x: $0.x * width, y: $0.y * height) }
            XCTAssertEqual(tilted.turn, anchors.turn, accuracy: 0.01)
            XCTAssertEqual(tilted.lift, anchors.lift, accuracy: 0.01)
        }
    }

    func testANoseToTheLeftOfThePictureIsATurnToTheRight() {
        var turned = anchors
        turned.nose.x -= 12
        XCTAssertGreaterThan(turned.turn, 0.3)
        turned = anchors
        turned.nose.y += 10
        XCTAssertGreaterThan(turned.lift, anchors.lift + 0.2)
    }

    func testOnlyTheBuiltInCameraIsTrusted() {
        let builtIn = FaceCamera.Identity(type: .builtInWideAngleCamera, transport: 0x626C_746E, maker: "Apple Inc.", isContinuity: false)
        XCTAssertTrue(builtIn.isTrusted)
        for change: (inout FaceCamera.Identity) -> Void in [
            { $0.type = .external }, { $0.type = .continuityCamera }, { $0.type = .deskViewCamera },
            { $0.transport = 0x6F74_6872 }, { $0.transport = 0x7669_7274 }, { $0.maker = "OBS" }, { $0.isContinuity = true },
        ] {
            var other = builtIn
            change(&other)
            XCTAssertFalse(other.isTrusted)
        }
    }

    private func vault(usable: @escaping () -> Bool = { true }) throws -> FaceTemplateVault {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("face-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return FaceTemplateVault(url: folder.appendingPathComponent("face-template"), key: .init(create: {
            let key = P256.KeyAgreement.PrivateKey()
            return (key.rawRepresentation, key.publicKey)
        }, sharedSecret: { blob, publicKey in
            guard usable() else { throw FaceTemplateVault.Failure.unavailable }
            return try P256.KeyAgreement.PrivateKey(rawRepresentation: blob).sharedSecretFromKeyAgreement(with: publicKey)
        }))
    }

    private let template = FaceTemplate(models: Data([1, 2, 3]), vectors: [[Float](repeating: 0.5, count: 512), (0 ..< 512).map(Float.init)])

    func testTheTemplateComesBackExactlyAndTheFileIsPrivate() throws {
        let vault = try vault()
        try vault.save(template)
        XCTAssertEqual(try vault.open(), template)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: vault.url.path)[.posixPermissions] as? Int, 0o600)
        try vault.remove()
        XCTAssertFalse(vault.exists)
        XCTAssertThrowsError(try vault.open())
    }

    func testADamagedFileAndALostKeyAreRefused() throws {
        var isUsable = true
        let vault = try vault(usable: { isUsable })
        try vault.save(template)
        isUsable = false
        XCTAssertThrowsError(try vault.open())
        isUsable = true
        var data = try Data(contentsOf: vault.url)
        data[data.count / 2] ^= 1
        try data.write(to: vault.url)
        XCTAssertThrowsError(try vault.open())
    }

    func testEnrollmentNeedsEveryPoseAndOnePerson() {
        var enrollment = FaceEnrollment(limits: FaceLimits())
        var own = [Float](repeating: 0, count: 512)
        own[0] = 1
        var other = [Float](repeating: 0, count: 512)
        other[1] = 1
        var time = 0.0
        func show(_ pose: FaceEnrollment.Pose, _ vector: [Float]) {
            for _ in 0 ..< 12 {
                time += 0.05
                var sample = FaceSample(time: time, faces: 1)
                (sample.height, sample.brightness, sample.sharpness, sample.live, sample.lift) = (0.3, 120, 20, 0.9, 0.4)
                switch pose {
                case .straight: break
                case .left: sample.turn = -0.2
                case .right: sample.turn = 0.2
                case .up: sample.lift = 0.5
                case .down: sample.lift = 0.3
                }
                enrollment.see(sample, vector: vector)
            }
        }
        show(.straight, own)
        XCTAssertEqual(enrollment.pose, .left)
        show(.straight, own)
        show(.right, own)
        show(.left, other)
        XCTAssertEqual(enrollment.pose, .left)
        for pose in [FaceEnrollment.Pose.left, .right, .up, .down] { show(pose, own) }
        XCTAssertNil(enrollment.pose)
        XCTAssertEqual(enrollment.vectors.count, 20)
    }
}
