import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

struct Shot {
    var jpeg: Data
    var thumb: [UInt8]  // 64x40 gray, for change detection

    static func thumb(of image: CGImage) -> [UInt8] {
        var thumb = [UInt8](repeating: 0, count: 64 * 40)
        thumb.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: 64, height: 40, bitsPerComponent: 8, bytesPerRow: 64,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 40))
        }
        return thumb
    }

    func differs(from other: Shot) -> Bool {
        zip(thumb, other.thumb).contains { abs(Int($0) - Int($1)) > 10 }
    }
}

/// Names windows, so the model can tell which one it already acted on.
enum Windows {
    /// The frontmost window, or the one under a point. Skips Skylight's own.
    static func name(at point: CGPoint? = nil) -> String { names(at: point).first ?? "none" }

    /// Front to back.
    static func names(at point: CGPoint? = nil) -> [String] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0,
                  w[kCGWindowOwnerPID as String] as? Int32 != ProcessInfo.processInfo.processIdentifier,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d),
                  r.width > 80, r.height > 80, point.map(r.contains) ?? true else { return nil }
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

/// Screenshots of the main display, without Skylight's own windows.
final class Screen {
    private var filter: SCContentFilter?

    func prepare() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            throw ModelError("No main display")
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
    }

    func capture(width: Int) async throws -> Shot {
        if filter == nil { try await prepare() }
        let size = CGDisplayBounds(CGMainDisplayID()).size
        let config = SCStreamConfiguration()
        config.width = width
        config.height = Int(Double(width) * size.height / size.width)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter!, configuration: config)

        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ModelError("JPEG encoder unavailable")
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ModelError("JPEG encode failed") }

        return Shot(jpeg: data as Data, thumb: Shot.thumb(of: image))
    }
}
