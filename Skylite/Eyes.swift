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

    /// How wide open they usually are.
    var usual: Double { recent.isEmpty ? 0.25 : recent.map(\.open).sorted()[recent.count / 2] }

    /// `open` is 0 when only the head could be seen.
    mutating func add(_ e: Eyes) {
        let eyes = e.open > 0
        guard abs(e.yaw) < 0.45, !eyes || Self.facing(e) else { return }  // Eyes on something else say nothing about this screen
        let gap = min(max(e.t - last, 0), 0.3)
        last = e.t
        var raw: Double
        if eyes {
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

/// Where on the screen they look, from their own setup: -1 at the top, 0 in the middle, 1 at the bottom.
struct Fit: Codable {
    struct Row: Codable { var at: Double, side: Double? = nil, eyes: Eyes }
    private var side: Side?  // Missing when left couldn't be told from right, or the setup was made before it asked
    private var mean = [0.0, 0, 0, 0], size = [1.0, 1, 1, 1], weight = [0.0, 0, 0, 0], base = 0.0
    private var knots = [-1.0, 0, 1]  // What the top, middle and bottom came out as

    private static func parts(_ e: Eyes) -> [Double] { [e.pupilY, e.open, e.pitch, e.yaw * e.yaw] }  // Eyes turned to a side look raised from the front

    /// Nothing if the bottom can't be told from the middle.
    init?(_ all: [Row]) {
        let usual = all.map(\.eyes.open).sorted()
        guard usual.count >= 30 else { return nil }
        let open = all.filter { $0.eyes.open > usual[usual.count / 2] * 0.55 }, rows = open, x = rows.map { Self.parts($0.eyes) }, n = Double(rows.count), k = 4
        mean = (0..<k).map { c in x.reduce(0) { $0 + $1[c] } / n }
        let m = mean
        let sd = (0..<k).map { c in max(1e-4, (x.reduce(0) { $0 + pow($1[c] - m[c], 2) } / n).squareRoot()) }
        size = sd
        let base = rows.reduce(0) { $0 + $1.at } / n
        let z = x.map { r in (0..<k).map { (r[$0] - m[$0]) / sd[$0] } }
        self.base = base
        // Least squares, held back a little so that few pictures can't give wild weights
        var a = (0..<k).map { i in (0..<k).map { j in z.reduce(0) { $0 + $1[i] * $1[j] } + (i == j ? 0.05 * n : 0) } }
        var b = (0..<k).map { i in zip(z, rows).reduce(0) { $0 + $1.0[i] * ($1.1.at - base) } }
        for i in 0..<k { for r in (i + 1)..<max(k, i + 1) { let f = a[r][i] / a[i][i]; for c in i..<k { a[r][c] -= f * a[i][c] }; b[r] -= f * b[i] } }
        var w = [0.0, 0, 0, 0]
        for i in stride(from: k - 1, through: 0, by: -1) { w[i] = (b[i] - ((i + 1)..<max(k, i + 1)).reduce(0) { $0 + a[i][$1] * w[$1] }) / a[i][i] }
        weight = w
        let me = self
        func at(_ spot: Double, _ p: Double) -> Double { let v = rows.filter { $0.at == spot && ($0.side ?? 0) == 0 }.map { me.raw($0.eyes) }.sorted(); return v.isEmpty ? 0 : v[Int(p * Double(v.count - 1))] }
        knots = [at(-1, 0.5), at(0, 0.5), at(1, 0.5)]
        guard knots[2] - knots[1] > 0.25, knots[1] - knots[0] > 0.1, at(0, 0.8) < at(1, 0.3) else { return nil }
        side = Side(open)
    }
    /// Where across the screen, -1 at its left edge and 1 at its right. Rough: enough to tell a sidebar from the page.
    func across(_ e: Eyes) -> Double? { side?.across(e) }

    /// Left from right, by the pupil and by how far the head turned along with it.
    private struct Side: Codable {
        var mean = [0.0, 0], size = [1.0, 1], weight = [0.0, 0], base = 0.0, knots = [-1.0, 0, 1]
        static let shown = 0.76  // How far out the setup's words are, of the way to the edge
        init?(_ rows: [Row]) {
            let x = rows.map { Self.parts($0.eyes) }, y = rows.map { $0.side ?? 0 }, n = Double(rows.count)
            guard y.filter({ $0 < 0 }).count >= 12, y.filter({ $0 > 0 }).count >= 12 else { return nil }
            for c in 0..<2 {
                let m = x.reduce(0) { $0 + $1[c] } / n, v = x.reduce(0) { $0 + ($1[c] - m) * ($1[c] - m) } / n
                (mean[c], size[c]) = (m, max(1e-4, v.squareRoot()))
            }
            base = y.reduce(0, +) / n
            var aa = 0.05 * n, ab = 0.0, bb = 0.05 * n, ya = 0.0, yb = 0.0
            for (r, t) in zip(x, y) {
                let a = (r[0] - mean[0]) / size[0], b = (r[1] - mean[1]) / size[1], d = t - base
                aa += a * a; ab += a * b; bb += b * b; ya += a * d; yb += b * d
            }
            let det = aa * bb - ab * ab
            weight = [(ya * bb - yb * ab) / det, (yb * aa - ya * ab) / det]
            var got: [[Double]] = [[], [], []]
            for r in rows { got[(r.side ?? 0) < 0 ? 0 : (r.side ?? 0) > 0 ? 2 : 1].append(raw(r.eyes)) }
            got = got.map { $0.sorted() }
            guard got.allSatisfy({ !$0.isEmpty }) else { return nil }
            knots = got.map { $0[$0.count / 2] }
            guard knots[1] - knots[0] > 0.2, knots[2] - knots[1] > 0.2, got[0][got[0].count * 4 / 5] < got[2][got[2].count / 5] else { return nil }
        }
        static func parts(_ e: Eyes) -> [Double] { [e.pupilX, e.yaw] }
        func raw(_ e: Eyes) -> Double { let p = Self.parts(e); return base + (p[0] - mean[0]) / size[0] * weight[0] + (p[1] - mean[1]) / size[1] * weight[1] }
        func across(_ e: Eyes) -> Double {
            let r = raw(e) - knots[1], reach = r > 0 ? knots[2] - knots[1] : knots[1] - knots[0]
            return max(-1.3, min(1.3, r / reach * Self.shown))
        }
    }
    private func raw(_ e: Eyes) -> Double { base + zip(Self.parts(e), mean.indices).reduce(0) { $0 + ($1.0 - mean[$1.1]) / size[$1.1] * weight[$1.1] } }
    func place(_ e: Eyes) -> Double {
        let r = raw(e)
        return max(-1.6, min(1.6, r > knots[1] ? (r - knots[1]) / (knots[2] - knots[1]) : (r - knots[1]) / (knots[1] - knots[0])))
    }
}

/// Moves the page at about the pace of reading while the eyes are near the bottom, and stops when they leave it.
/// The whole middle does nothing. Going back takes a slightly longer look at the top.
struct Creep {
    private(set) var speed = 0.0  // Points a second, down the page
    private var way = 0.0, since = 0.0, last = 0.0, peak = 0.0
    /// What the sliders set.
    struct Tune {
        var grabs = false  // Holds still, then moves up a little, as a hand would
        var amount = 0.2   // How much of the page one grab moves
        var glide = 0.8    // Seconds it takes: slow enough for eyes to stay on their line
        static let amounts = 0.05...0.6, glides = 0.3...2.0, grabArea = 0.2
        var speed = 215.0   // Points a second, at most
        var area = 0.3    // How much of the page, up from its bottom, sets it off. The top takes a bit over half of that
        var wait = 0.3    // Seconds of looking there first
        var line: Double { 1 - 2 * area }
        var top: Double { 1.2 * area - 1 }
        static let speeds = 10.0...400, areas = 0.1...0.48, waits = 0.0...1.0
        @MainActor static var saved: Tune {
            let d = UserDefaults.standard
            func v(_ k: String, _ usual: Double) -> Double { d.object(forKey: k) as? Double ?? usual }
            let grabs = d.bool(forKey: "eyeGrabs")
            return Tune(grabs: grabs, amount: v("eyeAmount", 0.2), glide: v("eyeGlide", 0.8), speed: v("eyeSpeed", 215), area: grabs ? v("eyeGrabArea", Tune.grabArea) : v("eyeArea", 0.3), wait: v("eyeWait", 0.3))
        }
    }

    /// How far to move since the last call.
    mutating func step(down: Double?, tune: Tune = Tune(), tall: Double = 800, at now: Double) -> Double {
        if tune.grabs { return grab(down, tune, tall, now) }
        let dt = min(max(now - last, 0), 0.1), line = tune.line, top = tune.top
        last = now
        peak = way > 0 ? max(peak - dt * 0.5, down ?? 0) : 0
        // On the way up counts as gone, without waiting for them to arrive
        let lean = down.map { $0 > (way > 0 ? max(line - 0.25, peak - 0.5) : line) ? 1.0 : $0 < (way < 0 ? top + 0.15 : top) ? -1 : 0 } ?? 0
        if lean != way { (way, since) = (lean, now) }
        // Looking up is where reading starts, so it waits a little longer
        let held = now - since - tune.wait - (way < 0 ? 0.25 : 0), deep = max(0, min(1, ((down ?? 0) - line) / 0.7))
        let want = way != 0 && held > 0 ? way * tune.speed * (way < 0 ? 1 : 0.6 + 0.4 * deep) : 0  // Never past the setting: people read only so fast
        speed += (want - speed) * (1 - exp(-dt / (want == 0 ? 0.12 : 0.25)))
        if want == 0, abs(speed) < 3 { speed = 0 }
        return speed * dt
    }

    private var from = 0.0, total = 0.0, done = 0.0, rested = 0.0, fresh = true
    /// One smooth move, then still.
    private mutating func grab(_ down: Double?, _ tune: Tune, _ tall: Double, _ now: Double) -> Double {
        let dt = min(max(now - last, 0.001), 0.1)
        last = now
        if total != 0 {
            let x = min(1, (now - from) / tune.glide), at = total * x * x * (3 - 2 * x), move = at - done  // Eases in and out
            (done, speed) = (at, move / dt)
            if x >= 1 { (total, done, speed, rested) = (0, 0, 0, now) }
            return move
        }
        guard let down else { return 0 }  // Eyes lost for a moment say nothing either way
        let line = tune.line, top = min(tune.top, -0.76)  // Clear of where a grab lands, or it would go straight back
        let lean = down > (way > 0 ? line - 0.15 : line) ? 1.0 : down < (way < 0 ? top + 0.15 : top) ? -1 : 0
        if lean != way { (way, since, fresh) = (lean, now, true) }
        // One a look. Still there well after it landed means they want more
        guard way != 0, now - since > tune.wait + (way < 0 ? 0.25 : 0), now - rested > (fresh ? 0.6 : 1.5) else { return 0 }
        // Never so far that the line they look at leaves the page, even if the guess is a bit off
        let y = min(0.95, max(0.05, (down + 1) / 2))
        (from, total, done, fresh) = (now, way * min(tune.amount, max(0.05, (way > 0 ? y : 1 - y) - 0.2)) * tall, 0, false)
        return 0
    }
}

/// Who has the page. Once hands take it, the eyes get it back only after a rest and a look at the middle:
/// eyes that were low all along would otherwise pull again between two swipes.
struct Yield {
    private var until = 0.0, handed = false
    /// macOS counts these in half seconds and never says less than 0.5, so anything nearer than 0.6 is now.
    /// `scrolled` and `touched`: seconds since the page was scrolled by hand, and since anything else was touched.
    mutating func eyes(scrolled: Double, touched: Double, down: Double?, at now: Double) -> Bool {
        if scrolled < 0.6 { (until, handed) = (now + 1.2, true) } else if touched < 0.6 { until = max(until, now + 0.7) }  // A click or a moved pointer only pauses it
        guard handed else { return now >= until }
        // A few seconds of leaving it alone will do too, or someone who reads low would never get it back
        if now >= until, let down, abs(down) < 0.4 || now > until + 1.5 { handed = false }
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
