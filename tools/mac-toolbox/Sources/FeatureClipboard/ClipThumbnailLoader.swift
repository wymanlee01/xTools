import AppKit
import ImageIO

/// 只解码展示所需的像素，避免在滚动时解码完整截图。
@MainActor
final class ClipThumbnailLoader {
    static let shared = ClipThumbnailLoader()
    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "xTools.clipboard.thumbnails", qos: .userInitiated)
    private var pending: [String: [(NSImage?) -> Void]] = [:]

    init() { cache.totalCostLimit = 24 * 1024 * 1024 }

    func load(_ url: URL, into view: NSImageView, maxPixels: Int = 400) {
        let key = "\(url.path):\(maxPixels)"
        view.identifier = NSUserInterfaceItemIdentifier(key)
        if let image = cache.object(forKey: key as NSString) { view.image = image; return }
        let apply: (NSImage?) -> Void = { [weak view] image in
            guard view?.identifier?.rawValue == key else { return }
            view?.image = image
        }
        if pending[key] != nil { pending[key]?.append(apply); return }
        pending[key] = [apply]
        queue.async { [weak self] in
            let cg = autoreleasepool { Self.thumbnail(url, maxPixels: maxPixels) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let image = cg.map { NSImage(cgImage: $0, size: .zero) }
                if let cg, let image { self.cache.setObject(image, forKey: key as NSString, cost: cg.width * cg.height * 4) }
                self.pending.removeValue(forKey: key)?.forEach { $0(image) }
            }
        }
    }

    nonisolated static func thumbnail(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}
