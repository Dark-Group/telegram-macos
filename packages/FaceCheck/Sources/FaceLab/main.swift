import CoreGraphics
import ImageIO
import CoreML
import FaceCheck
import Foundation

struct Row: Encodable {
    let name: String
    let faces: Int
    let points: [Double]
    let box: [Double]
    let turn, lift, live: Double
    let vector: String
}

func base64(_ values: [Float]) -> String {
    return Data(values.flatMap { value in [0, 8, 16, 24].map { UInt8(truncatingIfNeeded: value.bitPattern >> UInt32($0)) } }).base64EncodedString()
}

struct Measured: Codable {
    let sample: FaceSample
    let features: String
}

@available(macOS 14.0, *)
func picture(_ file: URL) -> FaceFrame? {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    return FaceFrame(image)
}

@available(macOS 14.0, *)
func readPhotos() throws {
    guard CommandLine.arguments.count >= 4 else {
        print("""
        FaceLab PHOTOS MODELS OUT.jsonl [r50|mbf] [PART PARTS]   reads every photo in PHOTOS/<person>/ and saves numbers only
        FaceLab replay LOG.jsonl [name=value ...]                repeats the decisions on saved numbers with other limits
        FaceLab measure FRAMES MODELS TEMPLATE OUT.jsonl [PART PARTS]   turns a recording into numbers
        FaceLab simulate OUT.jsonl [name=value ...]              starts every check at every quarter of a second of a recording
        FaceLab strangers TEMPLATE NUMBERS.jsonl ...             compares the saved face with the people in the photos
        FaceLab memory PHOTO MODELS r50|mbf cpu|gpu|ne|all        shows the memory and the time of every part
        """)
        exit(1)
    }
    let arguments = CommandLine.arguments
    let folder = URL(fileURLWithPath: arguments[1])
    let recognition = arguments.count > 4 ? FaceModels.Recognition(rawValue: arguments[4]) ?? .accurate : .accurate
    let part = arguments.count > 6 ? Int(arguments[5])! : 0
    let parts = arguments.count > 6 ? Int(arguments[6])! : 1
    let models = try FaceModels(folder: URL(fileURLWithPath: arguments[2]), recognition: recognition)
    let reader = FaceReader()
    let crops = FaceCrops()
    let people = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
    var output = Data()
    var spent: [String: [Double]] = [:]

    func timed<Result>(_ name: String, _ work: () throws -> Result) rethrows -> Result {
        let start = DispatchTime.now().uptimeNanoseconds
        defer { spent[name, default: []].append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000) }
        return try work()
    }

    for (index, person) in people.enumerated() where index % parts == part {
        for file in ((try? FileManager.default.contentsOfDirectory(at: person, includingPropertiesForKeys: nil)) ?? []).sorted(by: { $0.path < $1.path }) where file.pathExtension == "jpg" {
            try autoreleasepool {
                guard let image = picture(file) else { return }
                let reading = try timed("vision") { try reader.read(image) }
                guard let anchors = reading.anchors,
                      let face = timed("align", { crops.aligned(image, anchors) }),
                      let near = timed("near", { crops.surroundings(image, reading.face, scale: FaceModels.nearScale) }),
                  let wide = timed("wide", { crops.surroundings(image, reading.face, scale: FaceModels.wideScale) }) else { return }
                let vector = try timed("vector") { try models.vector(face) }
                let live = try timed("live") { try models.liveness(near: near, wide: wide) }
                let points = [anchors.leftEye, anchors.rightEye, anchors.nose, anchors.leftMouth, anchors.rightMouth].flatMap { [Double($0.x), Double(image.picture.height) - Double($0.y)] }
                let row = Row(name: file.lastPathComponent, faces: reading.faces, points: points,
                              box: [reading.face.minX, CGFloat(image.picture.height) - reading.face.maxY, reading.face.maxX, CGFloat(image.picture.height) - reading.face.minY].map(Double.init),
                              turn: reading.turn, lift: reading.lift, live: live.live, vector: base64(vector))
                output.append(try JSONEncoder().encode(row))
                output.append(10)
            }
        }
    }
    try output.write(to: URL(fileURLWithPath: arguments[3]))
    for (name, values) in spent.sorted(by: { $0.key < $1.key }) {
        let sorted = values.sorted()
        print(name, "median", String(format: "%.1f ms", sorted[sorted.count / 2]), "slowest 1%", String(format: "%.1f ms", sorted[sorted.count * 99 / 100]), "count", sorted.count)
    }
}

@available(macOS 14.0, *)
struct SavedLine: Decodable {
    let label: String
    let report: FaceChecker.Report
}

struct SavedVector: Decodable {
    let name: String
    let vector: String
}

func lines(_ path: String) throws -> [Data] {
    return try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10).map { Data($0) }
}

func changedLimits(_ changes: ArraySlice<String>) throws -> FaceLimits {
    var values = try JSONSerialization.jsonObject(with: JSONEncoder().encode(FaceLimits())) as? [String: Any] ?? [:]
    for argument in changes {
        let parts = argument.split(separator: "=")
        guard parts.count == 2, values[String(parts[0])] != nil, let value = Double(parts[1]) else {
            print("unknown limit \(argument)")
            exit(1)
        }
        values[String(parts[0])] = value
    }
    return try JSONDecoder().decode(FaceLimits.self, from: JSONSerialization.data(withJSONObject: values))
}

@available(macOS 14.0, *)
func replay() throws {
    let limits = try changedLimits(CommandLine.arguments.dropFirst(3))
    var totals: [String: [String: Int]] = [:]
    for line in try lines(CommandLine.arguments[2]) {
        let saved = try JSONDecoder().decode(SavedLine.self, from: line)
        guard let kind = FaceCheckKind(rawValue: saved.report.kind) else { continue }
        var session = FaceSession(kind, limits: limits, action: saved.report.action ?? .up)
        saved.report.samples.forEach { session.see($0) }
        totals["\(saved.label) \(kind.rawValue)", default: [:]][session.verdict?.rawValue ?? "unfinished", default: 0] += 1
    }
    for (name, verdicts) in totals.sorted(by: { $0.key < $1.key }) {
        print(name, verdicts.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    }
}

@available(macOS 14.0, *)
func compareStrangers() throws {
    let template = try FaceTemplateVault(url: URL(fileURLWithPath: CommandLine.arguments[2])).openUnverified()
    var scores = [(Double, String)]()
    for path in CommandLine.arguments.dropFirst(3) {
        for line in try lines(path) {
            let saved = try JSONDecoder().decode(SavedVector.self, from: line)
            guard let bytes = Data(base64Encoded: saved.vector) else { continue }
            let vector = stride(from: 0, to: bytes.count, by: 4).map { at -> Float in
                return Float(bitPattern: (0 ..< 4).reduce(UInt32(0)) { $0 | UInt32(bytes[at + $1]) << UInt32(8 * $1) })
            }
            scores.append((template.likeness(vector), saved.name))
        }
    }
    scores.sort { $0.0 > $1.0 }
    print("\(scores.count) photos of strangers, \(template.vectors.count) vectors in the template")
    for limit in [0.25, 0.3, 0.35, 0.4, 0.42, 0.45, 0.5] {
        print(limit, "accepted", scores.filter { $0.0 >= limit }.count)
    }
    print("closest", scores.prefix(5).map { String(format: "%.3f", $0.0) }.joined(separator: " "))
}

@available(macOS 14.0, *)
func measureRecording() throws {
    let arguments = CommandLine.arguments
    let part = arguments.count > 7 ? Int(arguments[6])! : 0
    let parts = arguments.count > 7 ? Int(arguments[7])! : 1
    let meter = try FaceMeter(folder: URL(fileURLWithPath: arguments[3]))
    meter.template = try FaceTemplateVault(url: URL(fileURLWithPath: arguments[4])).openUnverified()
    let files = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: arguments[2]), includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
    var output = Data()
    for (index, file) in files.enumerated() where index % parts == part {
        try autoreleasepool {
            guard let frame = picture(file), let milliseconds = Double(file.deletingPathExtension().lastPathComponent.split(separator: "-").last ?? "") else { return }
            let measured = try meter.measure(frame, time: milliseconds / 1000, looksForScreen: index % FaceMeter.framesPerScreenLook == 0)
            output.append(try JSONEncoder().encode(Measured(sample: measured.sample, features: base64(measured.features))))
            output.append(10)
        }
    }
    try output.write(to: URL(fileURLWithPath: arguments[5]))
}

func simulate() throws {
    let limits = try changedLimits(CommandLine.arguments.dropFirst(3))
    let samples = try lines(CommandLine.arguments[2]).map { try JSONDecoder().decode(Measured.self, from: $0).sample }.sorted { $0.time < $1.time }
    let checks: [(FaceCheckKind, LiveAction)] = [(.unlock, .up), (.quick, .up), (.presence, .up)] + LiveAction.allCases.map { (.full, $0) }
    var totals: [String: [String: Int]] = [:]
    for start in stride(from: 0, to: (samples.last?.time ?? 0) - 1.5, by: 0.25) {
        for (kind, action) in checks {
            var session = FaceSession(kind, limits: limits, action: action)
            var last = -Double.infinity
            for sample in samples where sample.time >= start && sample.time - last >= 0.038 && session.verdict == nil {
                last = sample.time
                session.see(sample)
            }
            totals[kind.rawValue, default: [:]][session.verdict?.rawValue ?? "unfinished", default: 0] += 1
        }
    }
    let name = URL(fileURLWithPath: CommandLine.arguments[2]).deletingPathExtension().lastPathComponent
    for (kind, verdicts) in totals.sorted(by: { $0.key < $1.key }) {
        print(name, kind, "of", verdicts.values.reduce(0, +), verdicts.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    }
}

func footprint() -> String {
    let tool = Process()
    let pipe = Pipe()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/footprint")
    tool.arguments = ["-p", "\(ProcessInfo.processInfo.processIdentifier)"]
    tool.standardOutput = pipe
    tool.standardError = FileHandle.nullDevice
    guard (try? tool.run()) != nil else { return "?" }
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return text.range(of: "Footprint: [0-9.]+ .B", options: .regularExpression).map { String(text[$0].dropFirst(11)) } ?? "?"
}

@available(macOS 14.0, *)
func showMemory() throws {
    let arguments = CommandLine.arguments
    let units: [String: MLComputeUnits] = ["cpu": .cpuOnly, "gpu": .cpuAndGPU, "ne": .cpuAndNeuralEngine, "all": .all]
    guard let image = picture(URL(fileURLWithPath: arguments[2])),
          let recognition = FaceModels.Recognition(rawValue: arguments[4]), let unit = units[arguments[5]] else { return }
    print("start", footprint())
    let reader = FaceReader()
    let crops = FaceCrops()
    var reading = try reader.read(image)
    for _ in 0 ..< 20 { reading = try autoreleasepool { try reader.read(image) } }
    print("vision", footprint())
    guard let anchors = reading.anchors, let face = crops.aligned(image, anchors), let near = crops.surroundings(image, reading.face, scale: FaceModels.nearScale),
          let wide = crops.surroundings(image, reading.face, scale: FaceModels.wideScale) else { return }
    print("crops", footprint())
    try autoreleasepool {
        let start = Date()
        let models = try FaceModels(folder: URL(fileURLWithPath: arguments[3]), recognition: recognition, units: unit)
        print("models", footprint(), String(format: "loaded in %.2f s", Date().timeIntervalSince(start)))
        var spent = [Double]()
        for _ in 0 ..< 60 {
            let start = Date()
            _ = try autoreleasepool { (try models.vector(face), try models.liveness(near: near, wide: wide)) }
            spent.append(Date().timeIntervalSince(start) * 1000)
        }
        print("used", footprint(), String(format: "%.1f ms", spent.sorted()[30]))
        spent = []
        for _ in 0 ..< 30 {
            let start = Date()
            _ = try autoreleasepool { try crops.whole(image).map { try models.screen($0, around: reading.face) } }
            spent.append(Date().timeIntervalSince(start) * 1000)
        }
        print("screen", footprint(), String(format: "%.1f ms", spent.sorted()[15]))
    }
    Thread.sleep(forTimeInterval: 1)
    print("released", footprint())
}

if #available(macOS 14.0, *) {
    switch CommandLine.arguments.dropFirst().first {
    case "replay" where CommandLine.arguments.count > 2: try replay()
    case "measure" where CommandLine.arguments.count > 5: try measureRecording()
    case "simulate" where CommandLine.arguments.count > 2: try simulate()
    case "memory" where CommandLine.arguments.count > 5: try showMemory()
    case "strangers" where CommandLine.arguments.count > 3: try compareStrangers()
    default: try readPhotos()
    }
}
