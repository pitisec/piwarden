import AppKit
import Observation
import SwiftUI

/// File and application icons for the palette's tools, ready to draw, by path and size. From nextsol.
///
/// Decoding an icon costs tens of milliseconds, far more than a key press may take, so it
/// never happens on the main thread: `icon(forPath:size:)` renders the icon into a bitmap on
/// a background queue, and a row asks `cachedIcon(forPath:size:)` for what is ready now.
@MainActor @Observable
final class FileIconCache {
    static let shared = FileIconCache()

    /// Goes up with every `removeAll()`. A view that reads it is drawn again then, and
    /// loads its icon anew.
    private(set) var generation = 0

    @ObservationIgnored private let cache = NSCache<NSString, NSImage>()
    /// The renders under way, so that one icon wanted by several rows is rendered once.
    @ObservationIgnored private var loading: [String: Task<CGImage?, Never>] = [:]

    /// One at a time: the icons of a list are wanted together, and the first ones matter most.
    private static let renderQueue = DispatchQueue(
        label: "palette.tools.icons", qos: .userInitiated)

    /// - Parameter countLimit: The most icons kept; beyond it the cache drops some.
    init(countLimit: Int = 256) {
        cache.countLimit = countLimit
    }

    /// Pixels per point of the sharpest screen attached.
    static var screenScale: CGFloat {
        NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
    }

    /// The icon if it has been loaded since the last `removeAll()`. Never touches the disk.
    func cachedIcon(forPath path: String, size: CGFloat) -> NSImage? {
        cache.object(forKey: Self.key(path, size) as NSString)
    }

    /// The icon of the file at `path` as a square of `size` points, loaded off the main
    /// thread unless it is cached. Every (path, size) pair has an image of its own, so no
    /// user of one can change it for another. A path that does not exist gets the generic
    /// icon.
    func icon(forPath path: String, size: CGFloat) async -> NSImage {
        let key = Self.key(path, size)
        if let cached = cache.object(forKey: key as NSString) { return cached }

        let generation = generation
        let task: Task<CGImage?, Never>
        if let running = loading[key] {
            task = running
        } else {
            let scale = Self.screenScale
            task = Task {
                await withCheckedContinuation { continuation in
                    Self.renderQueue.async {
                        continuation.resume(returning: Self.render(path: path, size: size, scale: scale))
                    }
                }
            }
            loading[key] = task
        }
        let bitmap = await task.value
        if loading[key] == task { loading[key] = nil }

        // Icons requested before a `removeAll()` may show the application as it was: they
        // are handed out but not kept.
        guard generation == self.generation else { return Self.image(bitmap, size: size) }
        // Another caller waiting for the same render may have stored the image already.
        if let cached = cache.object(forKey: key as NSString) { return cached }
        let image = Self.image(bitmap, size: size)
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    /// Forgets every icon: applications were installed, updated or removed.
    func removeAll() {
        cache.removeAllObjects()
        loading.removeAll()
        generation += 1
    }

    /// The icon drawn into a bitmap of `size` points at `scale` pixels per point, which
    /// decodes it. Blocking; safe on any thread.
    nonisolated static func render(path: String, size: CGFloat, scale: CGFloat) -> CGImage? {
        let pixels = Int((size * scale).rounded(.up))
        guard pixels > 0,
            let context = CGContext(
                data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        var rect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        // The proposed size picks the representation closest to what is drawn.
        guard let icon = NSWorkspace.shared.icon(forFile: path)
            .cgImage(forProposedRect: &rect, context: nil, hints: nil)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(icon, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return context.makeImage()
    }

    private static func key(_ path: String, _ size: CGFloat) -> String {
        "\(size)|\(path)"
    }

    private static func image(_ bitmap: CGImage?, size: CGFloat) -> NSImage {
        let size = NSSize(width: size, height: size)
        return bitmap.map { NSImage(cgImage: $0, size: size) } ?? NSImage(size: size)
    }
}

/// A file's or app's icon: the cached one at once, otherwise loaded off the main thread.
struct FileIcon: View {
    let path: String
    let size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image = image ?? FileIconCache.shared.cachedIcon(forPath: path, size: size) {
                Image(nsImage: image)
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .task(id: path) { image = await FileIconCache.shared.icon(forPath: path, size: size) }
    }
}
