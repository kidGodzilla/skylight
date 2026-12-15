import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

struct Shot {
    var jpeg: Data
    var thumb: [UInt8]  // 64x40 gray, for change detection

    func differs(from other: Shot) -> Bool {
        zip(thumb, other.thumb).contains { abs(Int($0) - Int($1)) > 10 }
    }
}

/// Screenshots of the main display, without Skylite's own windows.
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

        var thumb = [UInt8](repeating: 0, count: 64 * 40)
        thumb.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: 64, height: 40, bitsPerComponent: 8, bytesPerRow: 64,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 40))
        }
        return Shot(jpeg: data as Data, thumb: thumb)
    }
}
