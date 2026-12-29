import AVFoundation

@available(macOS 14.0, *)
public final class FaceCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    public enum Failure: Error, Equatable {
        case notAllowed
        case noBuiltInCamera
        case failed
    }

    struct Identity: Equatable {
        var type: AVCaptureDevice.DeviceType
        var transport: Int32
        var maker: String
        var isContinuity: Bool

        var isTrusted: Bool {
            return type == .builtInWideAngleCamera && transport == 0x626C_746E && maker == "Apple Inc." && !isContinuity
        }
    }

    public let session = AVCaptureSession()
    private let queue: DispatchQueue
    private var onFrame: ((FaceFrame) -> Void)?
    private var onFailure: ((Failure) -> Void)?
    private var observer: NSObjectProtocol?

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    public static func builtIn() -> AVCaptureDevice? {
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified)
        return found.devices.first { device in
            Identity(type: device.deviceType, transport: device.transportType, maker: device.manufacturer, isContinuity: device.isContinuityCamera).isTrusted
        }
    }

    func start(onFrame: @escaping (FaceFrame) -> Void, onFailure: @escaping (Failure) -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        self.onFrame = onFrame
        self.onFailure = onFailure
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            onFailure(.notAllowed)
            return
        }
        guard let device = Self.builtIn(), let input = try? AVCaptureDeviceInput(device: device) else {
            onFailure(.noBuiltInCamera)
            return
        }
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            onFailure(.failed)
            return
        }
        session.addInput(input)
        session.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        for connection in session.connections where connection.videoPreviewLayer != nil && connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        session.commitConfiguration()
        observer = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in
            self?.queue.async { self?.onFailure?(.failed) }
        }
        session.startRunning()
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(queue))
        onFrame = nil
        onFailure = nil
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
        session.stopRunning()
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
    }

    public func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let onFrame, let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        autoreleasepool {
            if let frame = FaceFrame(pixels) { onFrame(frame) }
        }
    }
}
