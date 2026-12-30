import AVFoundation
import Vision

/// Where someone's eyes point, roughly, from an ordinary webcam. Pictures are measured and dropped; nothing is kept or sent.
struct Eyes: Codable { var t = 0.0, open = 0.0, pupilY = 0.0, pupilX = 0.0, pitch = 0.0, yaw = 0.0, faceY = 0.0 }

/// How low the eyes are: about -1 at the top of the screen, 0 in the middle, 1 at the bottom. Learns what is usual while it runs, in place of calibration.
struct Guess {
    private var recent: [Eyes] = [], last = 0.0
    private(set) var down = 0.0

    mutating func add(_ e: Eyes) {
        guard Self.facing(e) else { return }  // Eyes on something else say nothing about this screen
        recent.append(e)
        recent.removeAll { e.t - $0.t > 60 }
        guard recent.count > 15 else { last = e.t; return }
        // The least it takes to get from top to bottom, so small movements in one place don't look like large ones
        func scale(_ v: [Double], least: Double) -> (centre: Double, range: Double) {
            let s = v.sorted(), a = s[s.count / 10], b = s[s.count * 9 / 10]
            return b - a > least * 0.8 ? ((a + b) / 2, max(b - a, least)) : (s[s.count / 2], least)
        }
        let o = scale(recent.map(\.open), least: 0.07), p = scale(recent.map(\.pupilY), least: 0.035)
        let gap = min(e.t - last, 0.3)
        last = e.t
        guard e.open > o.centre * 0.5 else { return }  // A blink
        let raw = max(-2, min(2, (o.centre - e.open) / o.range + (p.centre - e.pupilY) / p.range))
        down += (raw - down) * (1 - exp(-gap / 0.2))
    }

    /// Turned to the screen, not to someone beside it.
    static func facing(_ e: Eyes) -> Bool { abs(e.yaw) < 0.45 && (0.40...0.60).contains(e.pupilX) }
}

/// Creeps the way the eyes lean and lets go when they return to the middle. Going back takes a longer look, as reading starts at the top.
struct Creep {
    private(set) var speed = 0.0  // Points a second, down the page
    private var way = 0.0, since = 0.0, last = 0.0

    /// How far to move since the last call. `ease` runs from 0, scrolls late, to 1, soon.
    mutating func step(down: Double?, ease: Double = 0.5, at now: Double) -> Double {
        let dt = min(max(now - last, 0), 0.1), line = 0.95 - 0.6 * ease
        last = now
        let lean = down.map { $0 > line ? 1.0 : $0 < -line - 0.1 ? -1 : 0 } ?? 0
        if lean != way { (way, since) = (lean, now) }
        let held = now - since > (way < 0 ? 0.8 : 0.35)
        let want = way != 0 && held ? way * min(140, 40 + 130 * (abs(down ?? 0) - line)) : 0
        speed += (want - speed) * (1 - exp(-dt / (want == 0 ? 0.12 : 0.35)))
        if want == 0, abs(speed) < 2 { speed = 0 }
        return speed * dt
    }
}

final class EyeCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Sight { case eyes(Eyes), hidden, nobody }  // Hidden: a face, but not its eyes
    private let session = AVCaptureSession(), queue = DispatchQueue(label: "eyes", qos: .userInitiated)
    private var device: AVCaptureDevice?
    @MainActor var seen: (Sight) -> Void = { _ in }

    /// On a call, looking at the camera means looking at someone.
    var shared: Bool { device?.isInUseByAnotherApplication ?? false }

    /// Turns the camera on. Returns what stands in the way, if anything.
    func start() async -> String? {
        guard await AVCaptureDevice.requestAccess(for: .video) else { return "Camera access is off. Turn it on in System Settings, Privacy & Security, Camera." }
        return await withCheckedContinuation { c in queue.async { c.resume(returning: self.open()) } }
    }
    private func open() -> String? {
        if session.isRunning { return nil }
        if session.inputs.isEmpty {
            guard let d = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: d), session.canAddInput(input) else { return "No camera found." }
            let out = AVCaptureVideoDataOutput()
            out.alwaysDiscardsLateVideoFrames = true
            out.setSampleBufferDelegate(self, queue: queue)
            session.beginConfiguration()
            session.addInput(input)
            guard session.canAddOutput(out) else { session.commitConfiguration(); return "The camera can't be read." }
            session.addOutput(out)
            // The tallest view. Looking down lowers the head, and a wide view cuts the face off just when it matters
            func shape(_ f: AVCaptureDevice.Format) -> (tall: Double, height: Int32) { let s = CMVideoFormatDescriptionGetDimensions(f.formatDescription); return (Double(s.height) / Double(s.width), s.height) }
            if let best = d.formats.filter({ (600...1800).contains(shape($0).height) }).max(by: { shape($0) < shape($1) }), (try? d.lockForConfiguration()) != nil {
                d.activeFormat = best
                if best.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }) { d.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 15) }
                d.unlockForConfiguration()
            }
            session.commitConfiguration()
            device = d
        }
        session.startRunning()
        return session.isRunning ? nil : "The camera didn't start."
    }
    func stop() { queue.async { self.session.stopRunning() } }

    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) {
        guard let image = CMSampleBufferGetImageBuffer(b) else { return }
        let sight = Self.look(at: image)
        Task { @MainActor in self.seen(sight) }
    }

    static func look(at image: CVPixelBuffer) -> Sight {
        let hands = VNImageRequestHandler(cvPixelBuffer: image), faces = VNDetectFaceRectanglesRequest(), marks = VNDetectFaceLandmarksRequest()
        faces.revision = VNDetectFaceRectanglesRequestRevision3  // Gives how the head is turned in fine steps
        try? hands.perform([faces])
        guard let f = faces.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else { return .nobody }
        marks.inputFaceObservations = [f]
        marks.constellation = .constellation76Points
        try? hands.perform([marks])
        let size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        guard var e = marks.results?.first.flatMap({ measure($0, size) }) else { return .hidden }
        (e.pitch, e.yaw, e.faceY) = (f.pitch?.doubleValue ?? 0, f.yaw?.doubleValue ?? 0, f.boundingBox.midY)
        return .eyes(e)
    }

    private static func measure(_ f: VNFaceObservation, _ size: CGSize) -> Eyes? {
        guard let m = f.landmarks, let l = m.leftEye, let r = m.rightEye, let lp = m.leftPupil, let rp = m.rightPupil else { return nil }
        func one(_ eye: VNFaceLandmarkRegion2D, _ pupil: VNFaceLandmarkRegion2D) -> (Double, Double, Double)? {
            let p = eye.pointsInImage(imageSize: size)
            guard let q = pupil.pointsInImage(imageSize: size).first, let a = p.min(by: { $0.x < $1.x }), let b = p.max(by: { $0.x < $1.x }), b.x - a.x > 4 else { return nil }
            // Along and across the line between the corners, so a tilted head doesn't matter
            let w = hypot(b.x - a.x, b.y - a.y), ux = (b.x - a.x) / w, uy = (b.y - a.y) / w
            func across(_ v: CGPoint) -> Double { Double((-(v.x - a.x) * uy + (v.y - a.y) * ux) / w) }
            let h = p.map(across)
            return (h.max()! - h.min()!, across(q), Double(((q.x - a.x) * ux + (q.y - a.y) * uy) / w))
        }
        guard let a = one(l, lp), let b = one(r, rp) else { return nil }
        return Eyes(t: Date().timeIntervalSince1970, open: (a.0 + b.0) / 2, pupilY: (a.1 + b.1) / 2, pupilX: (a.2 + b.2) / 2)
    }
}
