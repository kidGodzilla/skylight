import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

struct Shot {
    var jpeg: Data
    var thumb: [UInt8]  // Small and gray, for change detection
    var full: CGImage?  // As sharp as it was taken, for a closer look

    init(jpeg: Data, thumb: [UInt8]) { (self.jpeg, self.thumb) = (jpeg, thumb) }
    init(of image: CGImage, width: Int) throws {
        let small = image.width > width ? Self.scaled(image, to: width) ?? image : image
        (jpeg, thumb, full) = (try Self.encode(small), Self.thumb(of: small), image)
    }

    /// Half the screen around a point (0 to 1000 each way), and the part of the screen it shows, measured the same way.
    func closer(_ x: Int, _ y: Int) -> (jpeg: Data, area: CGRect)? {
        guard let full, full.width >= 1200 else { return nil }
        let area = CGRect(x: min(max(x - 250, 0), 500), y: min(max(y - 250, 0), 500), width: 500, height: 500)
        let k = (Double(full.width) / 1000, Double(full.height) / 1000)
        guard let part = full.cropping(to: CGRect(x: area.minX * k.0, y: area.minY * k.1, width: area.width * k.0, height: area.height * k.1).integral),
              let jpeg = try? Self.encode(part.width > 1024 ? Self.scaled(part, to: 1024) ?? part : part) else { return nil }
        return (jpeg, area)
    }

    /// One part of the screen, as sharp as it was taken. The area is 0 to 1000 each way.
    func part(_ area: CGRect) -> Data? {
        guard let full else { return nil }
        let k = (Double(full.width) / 1000, Double(full.height) / 1000)
        guard let part = full.cropping(to: CGRect(x: area.minX * k.0, y: area.minY * k.1, width: area.width * k.0, height: area.height * k.1).integral) else { return nil }
        return try? Self.encode(part.width > 1600 ? Self.scaled(part, to: 1600) ?? part : part)
    }

    private static func scaled(_ i: CGImage, to width: Int) -> CGImage? {
        let h = Int((Double(width) * Double(i.height) / Double(i.width)).rounded())
        guard let g = CGContext(data: nil, width: width, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        g.interpolationQuality = .high
        g.draw(i, in: CGRect(x: 0, y: 0, width: width, height: h))
        return g.makeImage()
    }
    private static func encode(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { throw ModelError("JPEG encoder unavailable") }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ModelError("JPEG encode failed") }
        return data as Data
    }

    private static let across = 512, down = 320
    static func thumb(of image: CGImage) -> [UInt8] {
        var thumb = [UInt8](repeating: 0, count: across * down)
        thumb.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: across, height: down, bitsPerComponent: 8, bytesPerRow: across,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            ctx?.interpolationQuality = .high
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: across, height: down))
        }
        return thumb
    }

    /// How much of a window shows something that nothing in the list of controls accounts for: a game's cards, a map, a photo. 0 to 1.
    func unnamed(in window: CGRect, besides controls: [Control], on screen: CGRect) -> Double {
        guard thumb.count == Self.across * Self.down, window.width > 0, screen.width > 0 else { return 0 }
        let side = 8, k = screen.width / Double(Self.across), v = screen.height / Double(Self.down)
        // What spans much of the window, such as the page itself, says nothing about what is in it
        let known = controls.map(\.frame).filter { $0.width * $0.height < window.width * window.height * 0.3 }.map { $0.insetBy(dx: -8, dy: -8) }
        var all = 0, strange = 0
        for row in 0..<(Self.down / side) {
            for column in 0..<(Self.across / side) {
                let p = CGPoint(x: screen.minX + Double(column * side + side / 2) * k, y: screen.minY + Double(row * side + side / 2) * v)
                guard window.contains(p) else { continue }
                all += 1
                guard !known.contains(where: { $0.contains(p) }) else { continue }
                var low = UInt8.max, high = UInt8.min
                for y in row * side..<(row + 1) * side { for x in column * side..<(column + 1) * side { let g = thumb[y * Self.across + x]; low = min(low, g); high = max(high, g) } }
                if high - low > 40 { strange += 1 }
            }
        }
        return all == 0 ? 0 : Double(strange) / Double(all)
    }

    /// Whether anything as large as a short word is different. A blinking cursor is too narrow to count, and the menu bar's clock is left out.
    /// The area, if given, is 0 to 1000 each way.
    func differs(from other: Shot, in area: CGRect? = nil) -> Bool {
        guard thumb.count == other.thumb.count else { return true }
        var cells = 0, columns = Set<Int>()
        for i in (Self.across * 12)..<max(thumb.count, Self.across * 12) where i < thumb.count && abs(Int(thumb[i]) - Int(other.thumb[i])) > 24 {
            if let area, !area.contains(CGPoint(x: Double(i % Self.across) / Double(Self.across) * 1000, y: Double(i / Self.across) / Double(Self.down) * 1000)) { continue }
            cells += 1
            columns.insert(i % Self.across)
            if cells >= 6, columns.count >= 4 { return true }
        }
        return false
    }
}

/// Names windows, so the model can tell which one it already acted on.
enum Windows {
    /// The frontmost window, or the one under a point. Skips Skylight's own.
    static func name(at point: CGPoint? = nil) -> String { names(at: point).first ?? "none" }

    private static let askers: Set<String> = ["UserNotificationCenter", "universalAccessAuthWarn", "SecurityAgent", "CoreServicesUIAgent", "coreauthd", "LocalAuthenticationRemoteService", "tccd"]
    static func prompt() -> String? {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.contains { w in
            guard askers.contains(w[kCGWindowOwnerName as String] as? String ?? ""), w[kCGWindowAlpha as String] as? Double ?? 1 > 0.05 else { return false }
            return (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }.map { $0.width > 80 && $0.height > 50 } ?? true  // Some keep a tiny hidden window
        } ? "macOS prompt" : nil
    }

    private static func all() -> [(info: [String: Any], frame: CGRect)] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0,
                  w[kCGWindowOwnerPID as String] as? Int32 != ProcessInfo.processInfo.processIdentifier,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d),
                  r.width > 80, r.height > 80 else { return nil }
            return (w, r)
        }
    }

    static func frames() -> [CGRect] { all().map(\.frame) }
    static func frontApp() -> pid_t? { all().first?.info[kCGWindowOwnerPID as String] as? Int32 }
    static func frontFrame() -> CGRect? { all().first?.frame }

    /// Front to back.
    static func names(at point: CGPoint? = nil) -> [String] {
        all().filter { point.map($0.frame.contains) ?? true }.map { w, _ in
            let app = w[kCGWindowOwnerName as String] as? String ?? "Unknown"
            let title = w[kCGWindowName as String] as? String ?? ""
            return title.isEmpty ? app : "\(app) “\(title.prefix(60))”"
        }
    }

    /// Plain facts about what a step did to the windows.
    static func change(from old: [String], to new: [String]) -> String {
        let gone = old.filter { !new.contains($0) }, opened = new.filter { !old.contains($0) }
        return gone.prefix(3).map { "; \($0) left the screen" }.joined() + opened.prefix(3).map { "; \($0) appeared" }.joined()
    }
}

/// Screenshots of the display the front window is on, without Skylight's own windows.
final class Screen {
    /// The display being looked at, in global points. A step's 0 to 1000 coordinates are measured on it.
    private(set) static var display = CGMainDisplayID()
    static var frame: CGRect { let b = CGDisplayBounds(display); return b.isEmpty ? CGDisplayBounds(CGMainDisplayID()) : b }

    /// Moves to the display with most of the front window. Called just before looking, never between looking and acting.
    static func follow() {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success, n > 1, let w = Windows.frontFrame() else { display = CGMainDisplayID(); return }
        display = pick(for: w, from: ids.prefix(Int(n)).map { ($0, CGDisplayBounds($0)) }) ?? CGMainDisplayID()
    }
    static func pick(for w: CGRect, from all: [(CGDirectDisplayID, CGRect)]) -> CGDirectDisplayID? {
        func shared(_ r: CGRect) -> CGFloat { let i = r.intersection(w); return i.isNull ? 0 : i.width * i.height }
        return all.max { shared($0.1) < shared($1.1) }.flatMap { shared($0.1) > 0 ? $0.0 : nil }
    }

    private var filter: SCContentFilter?, shown = CGMainDisplayID()

    func prepare() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        shown = Self.display
        guard let display = content.displays.first(where: { $0.displayID == shown }) ?? content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            throw ModelError("No main display")
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
    }

    func capture(width: Int) async throws -> Shot {
        if filter == nil || shown != Self.display { try await prepare() }
        let size = Self.frame.size
        let config = SCStreamConfiguration(), whole = max(width, min(2560, CGDisplayCopyDisplayMode(shown)?.pixelWidth ?? width))
        config.width = whole
        config.height = Int(Double(whole) * size.height / size.width)
        config.showsCursor = false
        return try Shot(of: try await SCScreenshotManager.captureImage(contentFilter: filter!, configuration: config), width: width)
    }
}
