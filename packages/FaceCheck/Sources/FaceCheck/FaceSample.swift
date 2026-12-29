public struct FaceSample: Codable, Equatable {
    public var time: Double
    public var faces: Int
    public var x = 0.0
    public var y = 0.0
    public var width = 0.0
    public var height = 0.0
    public var turn = 0.0
    public var lift = 0.0
    public var likeness = 0.0
    public var near = 0.0
    public var wide = 0.0
    public var live = 0.0
    public var screen: Double?
    public var brightness = 0.0
    public var sharpness = 0.0

    public init(time: Double, faces: Int) {
        self.time = time
        self.faces = faces
    }
}
