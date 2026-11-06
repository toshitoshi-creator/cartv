import CoreImage
import ReplayKit

/// ReplayKit broadcast upload extension: captures the whole iPhone screen and publishes it
/// as an MJPEG stream at http://<iPhone IP>:8081/stream.mjpg for the car's browser.
///
/// Broadcast extensions have a ~50 MB memory limit, so frames are downscaled, JPEG-encoded
/// on a single serial queue, and dropped whenever the encoder or a client is still busy.
final class SampleHandler: RPBroadcastSampleHandler {
    private let server = MJPEGServer(port: 8081)
    private let encodeQueue = DispatchQueue(label: "cartv.broadcast.encode", qos: .userInteractive)
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    private var isEncoding = false
    private var lastFrameTime: CFTimeInterval = 0
    private let lock = NSLock()

    /// Target frame interval (~20 fps) and longest output edge.
    private let frameInterval: CFTimeInterval = 1.0 / 20.0
    private let maxEdge: CGFloat = 1280
    private let jpegQuality: CGFloat = 0.55

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        do {
            try server.start()
        } catch {
            finishBroadcastWithError(NSError(domain: "CarTV", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "ミラーリングサーバーを起動できませんでした: \(error.localizedDescription)",
            ]))
        }
    }

    override func broadcastPaused() {}
    override func broadcastResumed() {}

    override func broadcastFinished() {
        server.stop()
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, server.hasClients else { return }

        let now = CACurrentMediaTime()
        lock.lock()
        let skip = isEncoding || now - lastFrameTime < frameInterval
        if !skip {
            isEncoding = true
            lastFrameTime = now
        }
        lock.unlock()
        if skip { return }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            finishEncoding()
            return
        }
        let orientation = Self.orientation(of: sampleBuffer)

        encodeQueue.async { [weak self] in
            guard let self else { return }
            defer { self.finishEncoding() }
            autoreleasepool {
                var image = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
                let extent = image.extent
                let scale = min(1, self.maxEdge / max(extent.width, extent.height))
                if scale < 1 {
                    image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                }
                let options: [CIImageRepresentationOption: Any] = [
                    CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): self.jpegQuality,
                ]
                if let jpeg = self.ciContext.jpegRepresentation(of: image, colorSpace: self.colorSpace, options: options) {
                    self.server.broadcast(jpeg: jpeg)
                }
            }
        }
    }

    private func finishEncoding() {
        lock.lock()
        isEncoding = false
        lock.unlock()
    }

    private static func orientation(of sampleBuffer: CMSampleBuffer) -> CGImagePropertyOrientation {
        guard let number = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
              let o = CGImagePropertyOrientation(rawValue: number.uint32Value) else { return .up }
        // ReplayKit tags each frame with the orientation needed to display it upright.
        return o
    }
}
