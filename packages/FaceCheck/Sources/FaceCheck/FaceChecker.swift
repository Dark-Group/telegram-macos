import AVFoundation
import Foundation
import os

@available(macOS 14.0, *)
public final class FaceChecker {
    public enum Task: Equatable {
        case check(FaceCheckKind)
        case enroll(more: Bool)
    }

    public enum Failure: String, Error {
        case noModels
        case noTemplate
        case cameraNotAllowed
        case noBuiltInCamera
        case failed
    }

    public struct State: Equatable {
        public var isRunning = false
        public var hint = FaceHint.find
        public var action: LiveAction?
        public var pose: FaceEnrollment.Pose?
        public var progress = 0.0
        public var likeness = 0.0
        public var live = 0.0
        public var verdict: FaceVerdict?
        public var isSaved = false
        public var failure: Failure?
        public var seconds = 0.0

        public init() {
        }
    }

    public struct Report: Codable {
        public var kind: String
        public var verdict: String
        public var seconds: Double
        public var firstFrame: Double
        public var likeness: Double
        public var live: Double
        public var action: LiveAction?
        public var samples: [FaceSample]
    }

    public var onChange: ((State) -> Void)?
    public var onReport: ((Report) -> Void)?
    public let preview: AVCaptureVideoPreviewLayer
    public let vault: FaceTemplateVault

    private let folder: URL
    private let limits: FaceLimits
    private let queue = DispatchQueue(label: "FaceCheck", qos: .userInitiated)
    private let camera: FaceCamera
    private let isCancelled = OSAllocatedUnfairLock(initialState: false)
    private var state = State()
    private var work: Work?

    private final class Work {
        let task: Task
        let started: Double
        let meter: FaceMeter
        var session: FaceSession?
        var action: LiveAction?
        var enrollment: FaceEnrollment?
        var samples = [FaceSample]()
        var firstFrame: Double?

        init(task: Task, started: Double, meter: FaceMeter, limits: FaceLimits) {
            self.task = task
            self.started = started
            self.meter = meter
            switch task {
            case let .check(kind):
                let asked = LiveAction.allCases.randomElement() ?? .up
                action = kind == .full ? asked : nil
                session = FaceSession(kind, limits: limits, action: asked)
            case .enroll: enrollment = FaceEnrollment(limits: limits)
            }
        }
    }

    private final class Loading {
        private let done = DispatchGroup()
        private var result: Result<FaceMeter, Error>?

        init(folder: URL) {
            DispatchQueue.global(qos: .userInitiated).async(group: done) { self.result = Result { try FaceMeter(folder: folder) } }
        }

        func wait() throws -> FaceMeter {
            done.wait()
            return try result!.get()
        }
    }

    public init(folder: URL, vault: FaceTemplateVault, limits: FaceLimits = FaceLimits()) {
        self.folder = folder
        self.vault = vault
        self.limits = limits
        camera = FaceCamera(queue: queue)
        preview = AVCaptureVideoPreviewLayer(session: camera.session)
        preview.videoGravity = .resizeAspectFill
    }

    public static func requestCamera(_ completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { allowed in
            DispatchQueue.main.async { completion(allowed) }
        }
    }

    public func start(_ task: Task) {
        queue.async { [self] in
            guard work == nil else { return }
            isCancelled.withLock { $0 = false }
            let started = Self.now()
            state = State()
            state.isRunning = true
            publish()
            let loading = Loading(folder: folder)
            camera.start(onFrame: { [weak self] in self?.see($0) }, onFailure: { [weak self] failure in
                switch failure {
                case .notAllowed: self?.fail(.cameraNotAllowed)
                case .noBuiltInCamera: self?.fail(.noBuiltInCamera)
                case .failed: self?.fail(.failed)
                }
            })
            guard state.failure == nil else { return }
            do {
                let meter = try loading.wait()
                let saved = try? vault.open()
                meter.template = saved?.models == meter.digest ? saved : nil
                if case .check = task, meter.template == nil {
                    fail(.noTemplate)
                    return
                }
                work = Work(task: task, started: started, meter: meter, limits: limits)
            } catch {
                fail(.noModels)
            }
        }
    }

    public func stop() {
        isCancelled.withLock { $0 = true }
        queue.async { [self] in cancel() }
    }

    private func cancel() {
        guard state.isRunning else { return }
        end()
        state.isRunning = false
        publish()
    }

    private static func now() -> Double {
        return Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }

    private func see(_ image: FaceFrame) {
        guard let work else { return }
        guard !isCancelled.withLock({ $0 }) else {
            cancel()
            return
        }
        let now = Self.now()
        let first = work.firstFrame ?? now
        work.firstFrame = first
        let time = now - first
        do {
            let measured = try work.meter.measure(image, time: time, looksForScreen: work.samples.count % FaceMeter.framesPerScreenLook == 0)
            let sample = measured.sample
            work.samples.append(sample)
            state.likeness = sample.likeness
            state.live = sample.live
            state.seconds = now - work.started
            switch work.task {
            case .check: check(sample, work)
            case let .enroll(more): try enroll(sample, measured.vector, more: more, work)
            }
        } catch {
            fail(.failed)
            return
        }
        publish()
    }

    private func check(_ sample: FaceSample, _ work: Work) {
        work.session?.see(sample)
        guard let session = work.session else { return }
        state.hint = session.hint
        state.action = session.prompt
        if let verdict = session.verdict {
            state.verdict = verdict
            report(session.kind.rawValue, verdict.rawValue, session)
        }
    }

    private func enroll(_ sample: FaceSample, _ vector: [Float]?, more: Bool, _ work: Work) throws {
        work.enrollment?.see(sample, vector: vector)
        guard let enrollment = work.enrollment else { return }
        state.hint = enrollment.hint
        state.pose = enrollment.pose
        state.progress = enrollment.progress
        guard enrollment.pose == nil else { return }
        var template = more ? work.meter.template ?? FaceTemplate(models: work.meter.digest) : FaceTemplate(models: work.meter.digest)
        template.add(enrollment.vectors)
        try vault.save(template)
        state.isSaved = true
        report("enroll", "saved", nil)
    }

    private func report(_ kind: String, _ verdict: String, _ session: FaceSession?) {
        guard let work else { return }
        let report = Report(
            kind: kind, verdict: verdict, seconds: Self.now() - work.started, firstFrame: (work.firstFrame ?? work.started) - work.started,
            likeness: session?.likeness ?? 0, live: session?.live ?? 0, action: work.action, samples: work.samples
        )
        state.seconds = report.seconds
        end()
        state.isRunning = false
        DispatchQueue.main.async { [weak self] in self?.onReport?(report) }
    }

    private func fail(_ failure: Failure) {
        state.failure = failure
        state.isRunning = false
        end()
        publish()
    }

    private func end() {
        camera.stop()
        work = nil
        state.action = nil
        state.pose = nil
    }

    private func publish() {
        let state = state
        DispatchQueue.main.async { [weak self] in self?.onChange?(state) }
    }
}
