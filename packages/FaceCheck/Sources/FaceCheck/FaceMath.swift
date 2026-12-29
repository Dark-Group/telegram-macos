import Foundation

public enum FaceMath {
    public static func likeness(_ a: [Float], _ b: [Float]) -> Double {
        var sum: Float = 0
        for (x, y) in zip(a, b) {
            sum += x * y
        }
        return Double(sum)
    }

    static func unit(_ vector: [Float]) -> [Float] {
        let length = Float(likeness(vector, vector).squareRoot())
        return length > 0 ? vector.map { $0 / length } : vector
    }

    static func unitMean(_ vectors: [[Float]]) -> [Float] {
        guard var sum = vectors.first else { return [] }
        for vector in vectors.dropFirst() {
            for index in sum.indices {
                sum[index] += vector[index]
            }
        }
        return unit(sum)
    }

    static func low(_ values: [Double]) -> Double {
        return values.isEmpty ? 0 : values.sorted()[(values.count - 1) * 3 / 10]
    }

    static func median(_ values: [Double]) -> Double {
        return values.isEmpty ? 0 : values.sorted()[values.count / 2]
    }
}
