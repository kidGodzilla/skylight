import AVFoundation
import Vision

/// Where someone's eyes point, roughly, from an ordinary webcam. Pictures are measured and dropped; nothing is kept or sent.
struct Eyes: Codable { var t = 0.0, open = 0.0, pupilY = 0.0, pupilX = 0.0, pitch = 0.0, yaw = 0.0, faceY = 0.0, noseY: Double? = nil, noseX: Double? = nil }

/// How low they look: -1 at the top of the screen, 0 in the middle, 1 at the bottom, a little past -1 at the camera.
/// Starts from where eyes usually sit at each height, and shifts to fit whoever is there and how they sit.
/// How far they travel is never learned, or one look at the keyboard would make every later move count for less.
struct Guess {
    /// One measure at the top and the bottom of the screen, and how far it has shifted for this person.
    private struct Scale {
        let top: Double, bottom: Double
        var shift = 0.0
        func place(_ v: Double) -> Double { (top + bottom + 2 * shift - 2 * v) / (top - bottom) }
        /// Measures down from the highest looks, which are at the top of the screen. The lowest say nothing: they go to the keyboard.
        /// Hardly sinks: someone reading steadily low never looks at the top, and would have to look lower and lower.
        mutating func fit(_ v: [Double], _ gap: Double) {
            guard v.count > 30 else { return }
            let high = v.sorted()[v.count * 95 / 100], span = top - bottom
            shift += (max(-0.12 * span, min(1.2 * span, high - top)) - shift) * (1 - exp(-gap / 1.5))
        }
    }
    private var pupil = Scale(top: 0.075, bottom: 0.033), lid = Scale(top: 0.268, bottom: 0.193)
    private var recent: [Eyes] = [], last = 0.0
    private(set) var down = 0.0

    /// `open` is 0 when only the head could be seen.
    mutating func add(_ e: Eyes) {
        let eyes = e.open > 0
        guard abs(e.yaw) < 0.45, !eyes || Self.facing(e) else { return }  // Eyes on something else say nothing about this screen
        let gap = min(max(e.t - last, 0), 0.3)
        last = e.t
        var raw: Double
        if eyes {
            let usual = recent.isEmpty ? 0.25 : recent.map(\.open).sorted()[recent.count / 2]
            guard e.open > usual * 0.5 else { return }  // A blink
            recent.append(e)
            recent.removeAll { e.t - $0.t > 90 }
            pupil.fit(recent.map(\.pupilY), gap)
            lid.fit(recent.map(\.open), gap)
            raw = 0.7 * pupil.place(e.pupilY) + 0.3 * lid.place(e.open)
        } else {
            // Lids cover the eyes when looking far down, so a lowered head with no eyes to see is low
            guard recent.count > 15 else { return }
            let head = (recent.map(\.faceY).sorted()[recent.count / 2] - e.faceY) / 0.04
            raw = head > 0.25 || down > 0.2 ? max(0.7, min(1.2, head)) : 0
        }
        raw = max(-1.6, min(1.6, raw))
        down += (raw - down) * (1 - exp(-gap / 0.2))
    }

    /// Turned to the screen, not to someone beside it.
    static func facing(_ e: Eyes) -> Bool { abs(e.yaw) < 0.45 && (e.open == 0 || (0.38...0.62).contains(e.pupilX)) }
}

/// Pushes the page the way the eyes lean, harder the further they lean, and lets go when they return to the middle.
/// The words carry the eyes back with them, so it ends by itself. Going back takes a longer look, as reading starts at the top.
struct Creep {
    private(set) var speed = 0.0  // Points a second, down the page
    private var way = 0.0, since = 0.0, last = 0.0
    static func line(_ ease: Double) -> Double { 0.5 - 0.4 * ease }

    /// How far to move since the last call. `ease` runs from 0, scrolls late, to 1, soon.
    mutating func step(down: Double?, ease: Double = 0.5, at now: Double) -> Double {
        let dt = min(max(now - last, 0), 0.1), line = Self.line(ease), top = line - 1.15
        last = now
        // Once moving, it goes on until the eyes are well back
        let lean = down.map { $0 > (way > 0 ? line * 0.3 : line) ? 1.0 : $0 < (way < 0 ? top + 0.25 : top) ? -1 : 0 } ?? 0
        if lean != way { (way, since) = (lean, now) }
        let held = now - since, d = abs(down ?? 0)
        // Down follows the eyes at once. Up starts gently and builds, so a glance at the top doesn't lose the place.
        let want = way > 0 && held > 0.15 ? 150 + 350 * d : way < 0 && held > 0.6 ? -min(350, 60 + 120 * (held - 0.6)) : 0
        speed += (want - speed) * (1 - exp(-dt / (want == 0 ? 0.15 : 0.3)))
        if want == 0, abs(speed) < 4 { speed = 0 }
        return speed * dt
    }
}

/// Who has the page. Once hands take it, the eyes get it back only after a rest and a look at the middle:
/// eyes that were low all along would otherwise pull again between two swipes.
struct Yield {
    private var until = 0.0, handed = false
    /// macOS counts these in half seconds and never says less than 0.5, so anything nearer than 0.6 is now.
    /// `scrolled` and `touched`: seconds since the page was scrolled by hand, and since anything else was touched.
    mutating func eyes(scrolled: Double, touched: Double, down: Double?, at now: Double) -> Bool {
        if scrolled < 0.6 { (until, handed) = (now + 4, true) } else if touched < 0.6 { (until, handed) = (max(until, now + 1.5), true) }
        guard handed else { return true }
        if now >= until, let down, abs(down) < 0.2 { handed = false }
        return !handed
    }
}

final class EyeCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Sight { case eyes(Eyes), hidden(Eyes), nobody }  // Hidden: a face, but not its eyes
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
            session.commitConfiguration()
            device = d
        }
        // The tallest view. Looking down lowers the head, and a wide view cuts the face off just when it matters.
        // Held until it runs, or starting puts the usual wide one back.
        guard let d = device, (try? d.lockForConfiguration()) != nil else { return "The camera can't be set up." }
        defer { d.unlockForConfiguration() }
        func shape(_ f: AVCaptureDevice.Format) -> (tall: Double, height: Int32) { let s = CMVideoFormatDescriptionGetDimensions(f.formatDescription); return (Double(s.height) / Double(s.width), s.height) }
        if let best = d.formats.filter({ (600...1800).contains(shape($0).height) }).max(by: { shape($0) < shape($1) }) {
            d.activeFormat = best
            if best.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 15 && $0.maxFrameRate >= 15 }) { d.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 15) }
        }
        session.startRunning()
        return session.isRunning ? nil : "The camera didn't start."
    }
    /// The size of the last picture, to see whether the tall view was kept.
    @MainActor private(set) var view = CGSize.zero
    func stop() { queue.async { self.session.stopRunning() } }

    func captureOutput(_ o: AVCaptureOutput, didOutput b: CMSampleBuffer, from c: AVCaptureConnection) {
        guard let image = CMSampleBufferGetImageBuffer(b) else { return }
        let sight = Self.look(at: image), size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        Task { @MainActor in self.view = size; self.seen(sight) }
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
        let found = marks.results?.first.flatMap { measure($0, size) }
        var e = found ?? Eyes(t: Date().timeIntervalSince1970)
        (e.pitch, e.yaw, e.faceY) = (f.pitch?.doubleValue ?? 0, f.yaw?.doubleValue ?? 0, f.boundingBox.midY)
        return found == nil ? .hidden(e) : .eyes(e)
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
        // Where the nose points, against the eyes: Vision's own angles can come in coarse steps, too coarse for a nod
        func mid(_ v: [CGPoint]) -> CGPoint { CGPoint(x: v.map(\.x).reduce(0, +) / Double(v.count), y: v.map(\.y).reduce(0, +) / Double(v.count)) }
        var nose: (Double, Double)?
        if let n = m.noseCrest?.pointsInImage(imageSize: size), let tip = n.min(by: { $0.y < $1.y }) {
            let x = mid(l.pointsInImage(imageSize: size)), y = mid(r.pointsInImage(imageSize: size)), w = hypot(y.x - x.x, y.y - x.y)
            if w > 8 { nose = (((x.y + y.y) / 2 - tip.y) / w * 2, (tip.x - (x.x + y.x) / 2) / w * 2) }  // About radians
        }
        return Eyes(t: Date().timeIntervalSince1970, open: (a.0 + b.0) / 2, pupilY: (a.1 + b.1) / 2, pupilX: (a.2 + b.2) / 2, noseY: nose?.0, noseX: nose?.1)
    }
}
