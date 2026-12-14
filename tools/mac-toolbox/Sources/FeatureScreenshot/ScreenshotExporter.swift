import Foundation
import CoreGraphics
import ToolboxCore

/// 串行处理大图，避免连续保存时同时分配多套全尺寸位图。
actor ScreenshotExporter {
    static let shared = ScreenshotExporter()

    func render(_ snapshot: AnnotationRenderSnapshot) -> CGImage? {
        autoreleasepool { snapshot.render() }
    }

    func save(_ output: CaptureOutput, to url: URL, overwrite: Bool,
              effects: ScreenshotOutput.Effects, encoding: ScreenshotOutput.Encoding, copy: Bool) throws -> (png: Data?, shadowInset: Int) {
        try autoreleasepool {
            let rendered: CGImage
            if let snapshot = output.exportSnapshot {
                guard let image = snapshot.render() else { throw CocoaError(.fileWriteUnknown) }
                rendered = image
            } else {
                rendered = output.image
            }
            let image = ScreenshotOutput.applyEffects(to: rendered, effects: effects)
            guard let data = ScreenshotOutput.encode(image, pixelScale: output.scale, settings: encoding) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try data.write(to: url, options: overwrite ? .atomic : .withoutOverwriting)
            let png = copy ? PasteboardService.encodePNG(image, pixelScale: output.scale) : nil
            return (png, (image.width - rendered.width) / 2)
        }
    }
}
