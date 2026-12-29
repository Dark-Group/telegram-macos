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

    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("face-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    private func key(usable: @escaping () -> Bool = { true }) -> SecretFile.Key {
        return SecretFile.Key(create: {
            let key = P256.KeyAgreement.PrivateKey()
            return (key.rawRepresentation, key.publicKey)
        }, sharedSecret: { blob, publicKey in
            guard usable() else { throw SecretFile.Failure.unavailable }
            return try P256.KeyAgreement.PrivateKey(rawRepresentation: blob).sharedSecretFromKeyAgreement(with: publicKey)
        })
    }

    private func vault(usable: @escaping () -> Bool = { true }) throws -> FaceTemplateVault {
        return FaceTemplateVault(url: try folder().appendingPathComponent("face-template"), key: key(usable: usable))
    }

    private let template = FaceTemplate(models: Data([1, 2, 3]), vectors: [[Float](repeating: 0.5, count: 512), (0 ..< 512).map(Float.init)])

    func testTheTemplateComesBackExactlyAndTheFileIsPrivate() throws {
        let vault = try vault()
        let seal = try vault.save(template)
        XCTAssertEqual(try vault.open(seal: seal), template)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: vault.url.path)[.posixPermissions] as? Int, 0o600)
        try vault.remove()
        XCTAssertFalse(vault.exists)
        XCTAssertThrowsError(try vault.open(seal: seal))
    }

    func testAFaceSavedBySomebodyElseIsRefused() throws {
        let vault = try vault()
        let seal = try vault.save(template)
        let other = try vault.save(FaceTemplate(models: Data([1, 2, 3]), vectors: [[Float](repeating: 1, count: 512)]))
        XCTAssertNotEqual(seal, other)
        XCTAssertThrowsError(try vault.open(seal: seal))
        XCTAssertNoThrow(try vault.open(seal: other))
    }

    func testADamagedFileAndALostKeyAreRefused() throws {
        var isUsable = true
        let vault = try vault(usable: { isUsable })
        let seal = try vault.save(template)
        isUsable = false
        XCTAssertThrowsError(try vault.open(seal: seal))
        isUsable = true
        var data = try Data(contentsOf: vault.url)
        data[data.count / 2] ^= 1
        try data.write(to: vault.url)
        XCTAssertThrowsError(try vault.open(seal: seal))
        XCTAssertThrowsError(try vault.openUnverified())
    }

    private func events(_ journal: FaceJournal) -> [FaceEvent] {
        let done = expectation(description: "events")
        var result = [FaceEvent]()
        journal.events {
            result = $0
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        return result
    }

    private func picture(_ journal: FaceJournal, _ id: String) -> Data? {
        let done = expectation(description: "picture")
        var result: Data?
        journal.picture(id) {
            result = $0
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        return result
    }

    func testTheJournalKeepsEventsAndPicturesForTheChosenDays() throws {
        let place = try folder().appendingPathComponent("journal")
        let journal = FaceJournal(folder: place, key: key())
        XCTAssertEqual(events(journal), [])
        let now = Date()
        let old = FaceEvent(date: now.addingTimeInterval(-8 * 86_400), place: .lock, outcome: .user)
        let stranger = FaceEvent(date: now.addingTimeInterval(-6 * 86_400), place: .blur, outcome: .stranger, likeness: 0.1, live: 0.9)
        let user = FaceEvent(date: now, place: .launch, outcome: .user, likeness: 0.8, live: 0.9)
        journal.add(old, picture: Data([1]), keepDays: 30)
        journal.add(stranger, picture: Data([2, 3]), keepDays: 30)
        XCTAssertEqual(events(journal).count, 2)
        journal.add(user, picture: nil, keepDays: 7)
        XCTAssertEqual(events(journal).map(\.id), [user.id, stranger.id])
        XCTAssertEqual(events(journal).map(\.hasPicture), [false, true])
        XCTAssertEqual(picture(journal, stranger.id), Data([2, 3]))
        XCTAssertNil(picture(journal, user.id))
        XCTAssertNil(picture(journal, "../key"))
        journal.clean(keepDays: 1)
        XCTAssertEqual(events(journal).map(\.outcome), [.user])
        journal.clear()
        XCTAssertEqual(events(journal), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: place.path))
    }

    func testTheJournalIsUnreadableOnDiskAndCannotBeRearranged() throws {
        let place = try folder().appendingPathComponent("journal")
        let journal = FaceJournal(folder: place, key: key())
        let first = FaceEvent(place: .lock, outcome: .stranger)
        let second = FaceEvent(date: Date().addingTimeInterval(1), place: .lock, outcome: .user)
        let secret = Data("a picture of a stranger".utf8)
        journal.add(first, picture: secret, keepDays: 7)
        journal.add(second, picture: Data([1]), keepDays: 7)
        XCTAssertEqual(events(FaceJournal(folder: place, key: key())).count, 2)
        let files = try FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 5)
        for file in files {
            XCTAssertNil(try Data(contentsOf: file).range(of: secret))
            XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        }
        try Data(contentsOf: place.appendingPathComponent(second.id + ".picture")).write(to: place.appendingPathComponent(first.id + ".picture"))
        XCTAssertNil(picture(journal, first.id))
    }

    func testDarknessIsNotedOnlyAfterTheCameraWokeUp() {
        var darkness = FaceDarkness(darkest: 35)
        func sample(_ time: Double, _ brightness: Double) -> FaceSample {
            var sample = FaceSample(time: time, faces: 0)
            sample.brightness = brightness
            return sample
        }
        XCTAssertFalse([0, 0.1, 0.2, 0.3, 0.4].contains { darkness.needsLight(sample($0, 1)) })
        XCTAssertFalse(darkness.needsLight(sample(0.5, 1)))
        XCTAssertFalse(darkness.needsLight(sample(0.54, 90)))
        XCTAssertFalse(darkness.needsLight(sample(0.58, 10)))
        XCTAssertFalse(darkness.needsLight(sample(0.62, 10)))
        XCTAssertTrue(darkness.needsLight(sample(0.66, 10)))
        XCTAssertEqual(FaceDarkness.hint(.dark, at: 0.1), .find)
        XCTAssertEqual(FaceDarkness.hint(.dark, at: 0.6), .dark)
        XCTAssertEqual(FaceDarkness.hint(.closer, at: 0.1), .closer)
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
