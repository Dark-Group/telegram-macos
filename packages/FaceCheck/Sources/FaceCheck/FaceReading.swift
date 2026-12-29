import CoreGraphics
import Foundation

public struct FaceAnchors: Equatable {
    public var leftEye: CGPoint
    public var rightEye: CGPoint
    public var nose: CGPoint
    public var leftMouth: CGPoint
    public var rightMouth: CGPoint

    public init(leftEye: CGPoint, rightEye: CGPoint, nose: CGPoint, leftMouth: CGPoint, rightMouth: CGPoint) {
        self.leftEye = leftEye
        self.rightEye = rightEye
        self.nose = nose
        self.leftMouth = leftMouth
        self.rightMouth = rightMouth
    }

    var points: [CGPoint] {
        return [leftEye, rightEye, nose, leftMouth, rightMouth]
    }

    var turn: Double {
        let eyes = CGPoint(x: (leftEye.x + rightEye.x) / 2, y: (leftEye.y + rightEye.y) / 2)
        let across = CGPoint(x: rightEye.x - leftEye.x, y: rightEye.y - leftEye.y)
        let squared = across.x * across.x + across.y * across.y
        guard squared > 0 else { return 0 }
        return -Double(((nose.x - eyes.x) * across.x + (nose.y - eyes.y) * across.y) / squared)
    }

    var lift: Double {
        guard mouthDrop > 0 else { return 0 }
        return Double(1 - drop(of: nose) / mouthDrop)
    }

    private var mouthDrop: CGFloat {
        return (drop(of: leftMouth) + drop(of: rightMouth)) / 2
    }

    private func drop(of point: CGPoint) -> CGFloat {
        let across = CGPoint(x: rightEye.x - leftEye.x, y: rightEye.y - leftEye.y)
        let length = hypot(across.x, across.y)
        return length > 0 ? ((point.x - leftEye.x) * across.y - (point.y - leftEye.y) * across.x) / length : 0
    }
}

public struct FaceReading: Equatable {
    public var faces: Int
    public var face: CGRect
    public var frame: CGSize
    public var anchors: FaceAnchors?
    public var turn: Double
    public var lift: Double

    public init(faces: Int, face: CGRect = .zero, frame: CGSize, anchors: FaceAnchors? = nil, turn: Double = 0, lift: Double = 0) {
        self.faces = faces
        self.face = face
        self.frame = frame
        self.anchors = anchors
        self.turn = turn
        self.lift = lift
    }
}
