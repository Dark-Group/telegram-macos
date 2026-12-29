struct FaceLook {
    let brightness: Double
    let sharpness: Double

    init(_ face: [UInt8]) {
        let side = 112
        func luma(_ x: Int, _ y: Int) -> Double {
            let at = (y * side + x) * 3
            return 0.299 * Double(face[at]) + 0.587 * Double(face[at + 1]) + 0.114 * Double(face[at + 2])
        }
        var light = 0.0
        var sum = 0.0
        var squares = 0.0
        var count = 0.0
        for y in 20 ..< side - 12 {
            for x in 20 ..< side - 20 {
                let center = luma(x, y)
                let edge = luma(x - 1, y) + luma(x + 1, y) + luma(x, y - 1) + luma(x, y + 1) - 4 * center
                light += center
                sum += edge
                squares += edge * edge
                count += 1
            }
        }
        let mean = sum / count
        brightness = light / count
        sharpness = max(0, squares / count - mean * mean).squareRoot()
    }
}
