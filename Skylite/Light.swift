import AppKit
import Metal
import QuartzCore

/// What the light should look like once it settles.
struct Look: Equatable {
    var intensity: Float = 0
    var reach: Float = 1                 // 0 pulls the light back up into the notch
    var cloud: Float = 0                 // Cloud cover, while thinking
    var tint = SIMD3<Float>(1, 0.93, 0.78)
    var breathes = false                 // Follows the voice level
    var moves = false                    // Keeps drawing after it settles
    var bloom = false                    // One bright pulse on arrival

    static let off = Look()
    static let day = SIMD3<Float>(1, 0.93, 0.78)
    static let overcast = SIMD3<Float>(0.84, 0.90, 1)
    static let gold = SIMD3<Float>(1, 0.86, 0.58)
    static let amber = SIMD3<Float>(1, 0.70, 0.34)
    static let ember = SIMD3<Float>(1, 0.40, 0.30)
}

/// A damped spring, the same maths as SwiftUI's spring(response:dampingFraction:).
struct Spring {
    var x: Float
    var v: Float = 0
    var to: Float

    init(_ x: Float) { (self.x, to) = (x, x) }

    mutating func step(_ dt: Float, response: Float, damping: Float) {
        let k = pow(2 * .pi / response, 2), c = 4 * .pi * damping / response
        let n = max(1, Int((dt / 0.004).rounded(.up)))
        for _ in 0..<n {
            v += (k * (to - x) - c * v) * dt / Float(n)
            x += v * dt / Float(n)
        }
    }

    func settled(_ eps: Float) -> Bool { abs(to - x) < eps && abs(v) < eps * 4 }
    mutating func snap() { (x, v) = (to, 0) }
}

/// The shaft of daylight under the notch. Draws at a quarter of the pixels, at most 30 times a second,
/// and not at all once it has settled or gone.
@MainActor final class Light: NSView {
    /// Voice level, read once per frame while the light breathes.
    var level: () -> Float = { 0 }
    var reduceMotion = false
    var onDark: () -> Void = {}  // The light has gone out

    private(set) var look = Look.off
    private var device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var metal: CAMetalLayer? { layer as? CAMetalLayer }
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var time: Float = 0

    private var intensity = Spring(0), reach = Spring(0), cloud = Spring(0), aimed = Spring(0)
    private var slitX = Spring(0), slitY = Spring(0), slitHalf = Spring(60)
    private var aimX = Spring(0), aimY = Spring(0)
    private var tint = [Spring(1), Spring(0.93), Spring(0.78)]
    private var voice: Float = 0
    private var placed = false

    private let pointsPerPixel: CGFloat = 2  // Drawable is half the points each way

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        self.device = device
        queue = device.makeCommandQueue()
        let d = MTLRenderPipelineDescriptor()
        do {
            let lib = try device.makeLibrary(source: Self.shader, options: nil)
            d.vertexFunction = lib.makeFunction(name: "vmain")
            d.fragmentFunction = lib.makeFunction(name: "fmain")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: d)
        } catch { NSLog("Skylight light: \(error)") }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func makeBackingLayer() -> CALayer {
        let l = CAMetalLayer()
        l.device = MTLCreateSystemDefaultDevice()
        l.pixelFormat = .bgra8Unorm
        l.isOpaque = false
        l.framebufferOnly = true
        l.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        l.magnificationFilter = .linear
        return l
    }

    override func layout() {
        super.layout()
        metal?.drawableSize = CGSize(width: max(1, bounds.width / pointsPerPixel), height: max(1, bounds.height / pointsPerPixel))
        wake()
    }

    /// `slit` is the island's lower edge and `aim` the point to light, both in this view's top-left points.
    func set(_ new: Look, slit: CGRect, aim: CGPoint?) {
        let arriving = intensity.to == 0 && new.intensity > 0 && intensity.x < 0.02
        if new.bloom, !look.bloom, !reduceMotion { intensity.v += 7 }
        look = new
        (intensity.to, reach.to, cloud.to) = (new.intensity, new.reach, new.cloud)
        for i in 0..<3 { tint[i].to = new.tint[i] }
        (slitX.to, slitY.to) = (Float(slit.midX), Float(slit.maxY))
        slitHalf.to = Float(slit.width / 2)
        if let aim {
            (aimX.to, aimY.to, aimed.to) = (Float(aim.x), Float(aim.y), 1)
            if aimed.x < 0.05 { aimX.snap(); aimY.snap() }  // Swing out from straight down, not from the last target.
        } else {
            aimed.to = 0
        }
        if arriving || !placed {
            for i in 0..<3 { tint[i].snap() }
            slitX.snap(); slitY.snap(); slitHalf.snap(); cloud.snap()
            reach.x = 0
            placed = true
        }
        if reduceMotion { settle() }
        wake()
    }

    /// Jumps to the resting state.
    func settle() {
        intensity.snap(); reach.snap(); cloud.snap(); aimed.snap()
        slitX.snap(); slitY.snap(); slitHalf.snap(); aimX.snap(); aimY.snap()
        for i in 0..<3 { tint[i].snap() }
    }

    func wake() {
        guard pipeline != nil, window != nil else { return }
        if link == nil {
            let l = displayLink(target: self, selector: #selector(tick))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            l.add(to: .main, forMode: .common)
            link = l
        }
        if link?.isPaused != false { last = 0 }
        link?.isPaused = false
    }

    func sleep() { link?.isPaused = true }

    @objc private func tick(_ l: CADisplayLink) {
        let dt = Float(last == 0 ? 1 / 30 : min(l.timestamp - last, 0.1))
        last = l.timestamp
        advance(dt)
        if let d = metal?.nextDrawable() { draw(to: d.texture) { $0.present(d) } }
        let still = !look.moves || reduceMotion
        if isSettled, still, !(look.breathes && voice > 0.02) { sleep() }
        if isSettled, intensity.to == 0 { sleep(); onDark() }
    }

    private var isSettled: Bool {
        intensity.settled(0.004) && reach.settled(0.004) && cloud.settled(0.01) && aimed.settled(0.004)
            && aimX.settled(0.4) && aimY.settled(0.4) && slitY.settled(0.3) && slitHalf.settled(0.3)
            && tint.allSatisfy { $0.settled(0.004) }
    }

    private func advance(_ dt: Float) {
        if !reduceMotion { time += dt }
        intensity.step(dt, response: 0.55, damping: 0.62)
        reach.step(dt, response: reach.to < reach.x ? 0.45 : 0.7, damping: 1)
        cloud.step(dt, response: 0.9, damping: 1)
        aimed.step(dt, response: 0.5, damping: 0.9)
        aimX.step(dt, response: 0.5, damping: 0.7)
        aimY.step(dt, response: 0.5, damping: 0.7)
        slitX.step(dt, response: 0.42, damping: 0.76)
        slitY.step(dt, response: 0.42, damping: 0.76)
        slitHalf.step(dt, response: 0.42, damping: 0.76)
        for i in 0..<3 { tint[i].step(dt, response: 0.6, damping: 1) }
        let heard = look.breathes && !reduceMotion ? level() : 0
        voice += (heard - voice) * (heard > voice ? 0.5 : 0.12)
    }

    private func draw(to texture: MTLTexture, wait: Bool = false, then: (MTLCommandBuffer) -> Void = { _ in }) {
        guard let pipeline, let buffer = queue?.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let enc = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        let scale = Float(texture.width) / Float(max(bounds.width, 1))
        let a = min(max(aimed.x, 0), 1)
        let h = Float(bounds.height), w = Float(bounds.width)
        // Straight down, the light washes the wall. Aimed, it narrows to a beam with a pool at the target.
        let wash = SIMD2(slitX.x, slitY.x + h * 0.72)
        let dst = SIMD2(wash.x + (aimX.x - wash.x) * a, wash.y + (aimY.x - wash.y) * a)
        let srcHalf = max(8, slitHalf.x - 22) * (1 - 0.72 * a) * (1 + 0.12 * voice)
        let dstHalf = (srcHalf + min(w, h) * 0.34) * (1 - a) + 46 * a
        var u = [
            SIMD4(Float(texture.width), Float(texture.height), slitX.x, slitY.x - 3),
            SIMD4(dst.x, dst.y, srcHalf, dstHalf),
            SIMD4(max(0, intensity.x) * (1 + 0.75 * voice), max(0, reach.x) * (1 + 0.1 * voice), a, cloud.x),
            SIMD4(time, 0.085, scale, 0),
            SIMD4(tint[0].x, tint[1].x, tint[2].x, 1),
        ]
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<SIMD4<Float>>.stride * u.count, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        then(buffer)
        buffer.commit()
        if wait { buffer.waitUntilCompleted() }
    }

    /// The settled light as a premultiplied image, for snapshots.
    func image() -> CGImage? {
        guard let device, let size = metal?.drawableSize, size.width > 1 else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(size.width), height: Int(size.height), mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        draw(to: t, wait: true)
        var bytes = [UInt8](repeating: 0, count: t.width * t.height * 4)
        t.getBytes(&bytes, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        return bytes.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: t.width, height: t.height, bitsPerComponent: 8, bytesPerRow: t.width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)?.makeImage()
        }
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct U { float4 a; float4 b; float4 c; float4 d; float4 tint; };
    struct V { float4 pos [[position]]; };

    vertex V vmain(uint id [[vertex_id]]) {
        V o;
        o.pos = float4(float2((id << 1) & 2, id & 2) * 2.0 - 1.0, 0.0, 1.0);
        return o;
    }

    static float hash(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    static float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash(i), hash(i + float2(1, 0)), f.x), mix(hash(i + float2(0, 1)), hash(i + float2(1, 1)), f.x), f.y);
    }

    static float fbm(float2 p) {
        return 0.55 * noise(p) + 0.3 * noise(p * 2.1 + 7.0) + 0.15 * noise(p * 4.3 + 19.0);
    }

    fragment float4 fmain(V in [[stage_in]], constant U &u [[buffer(0)]]) {
        float px = u.d.z;
        float2 p = in.pos.xy / px;                       // points, from the top left
        float2 S = u.a.zw, T = u.b.xy;
        float srcHalf = u.b.z, dstHalf = u.b.w;
        float power = u.c.x, reach = max(u.c.y, 0.001), aim = u.c.z, cloud = u.c.w, time = u.d.x;

        float2 ax = T - S;
        float L = max(length(ax), 1.0);
        float2 d = ax / L, n = float2(-d.y, d.x);
        float2 r = p - S;
        float along = dot(r, d), t = along / L, s = dot(r, n);
        float tc = clamp(t, 0.0, 1.5);

        // The slit is level, so a slanted beam starts narrower across its own axis.
        float w = mix(srcHalf * max(abs(d.y), 0.3), dstHalf, tc);
        float soft = mix(11.0, mix(0.6 * dstHalf, 30.0, aim), min(tc, 1.0));
        float edge = 1.0 - smoothstep(w - soft, w + soft, abs(s));
        edge *= edge;
        float gate = smoothstep(0.0, 9.0, p.y - S.y);

        float washFade = exp(-1.7 * max(t, 0.0) / reach) * smoothstep(reach, reach * 0.25, t);
        float beamFade = smoothstep(1.08 * reach, 0.8 * reach, t) * mix(1.0, 0.5, smoothstep(0.0, 0.45, t));
        float fade = mix(washFade, beamFade, aim);
        float spread = sqrt(srcHalf / max(w, 1.0));

        float ang = s / max(w, 1.0);
        float streak = 0.26 * noise(float2(ang * 3.2 + 3.1, time * 0.10)) + 0.10 * noise(float2(ang * 9.0 - 8.0, time * 0.17 + 4.0));
        float rays = 1.0 + (streak - 0.18) * mix(0.75, 1.1, aim);
        float shaft = edge * gate * fade * mix(spread, 0.62, aim) * rays;

        float2 q = p - T;
        float q2 = dot(q, q);
        float landed = aim * smoothstep(0.8, 1.0, reach);
        float pool = landed * (0.8 * exp(-q2 / (2.0 * 40.0 * 40.0)) + 0.55 * exp(-q2 / (2.0 * 15.0 * 15.0)));

        float c = fbm(p * 0.0042 + float2(time * 0.085, -time * 0.02));
        float cover = mix(1.0, 0.22 + 1.05 * smoothstep(0.32, 0.68, c), cloud);

        float I = power * (shaft + pool) * cover;

        // A little shade around the light, so it still reads on a white page.
        float band = smoothstep(w + soft + 70.0, w - soft, abs(s)) - edge;
        float shade = u.d.y * min(power, 1.0) * gate * max(band, 0.0) * fade;
        shade += u.d.y * min(power, 1.0) * landed * max(exp(-q2 / (2.0 * 120.0 * 120.0)) - exp(-q2 / (2.0 * 52.0 * 52.0)), 0.0) * 0.9;

        float alpha = min(0.46 * I, 0.6) + shade * (1.0 - min(I, 1.0));
        float3 rgb = u.tint.rgb * min(0.60 * I, 0.82);
        float grain = (hash(in.pos.xy + fract(time) * 61.0) - 0.5) * 1.6 / 255.0 * step(0.002, alpha);
        return float4(max(rgb + grain, 0.0), clamp(alpha + grain, 0.0, 1.0));
    }
    """
}
