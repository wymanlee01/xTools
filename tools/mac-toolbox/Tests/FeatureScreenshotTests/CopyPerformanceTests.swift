import CoreGraphics
import Foundation
import Testing
import ToolboxCore
@testable import FeatureScreenshot

struct CopyPerformanceTests {
    @Test func 大图复制分段耗时() throws {
        let width = 3840, height = 2160
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt32.self)
        var seed: UInt32 = 42
        for i in 0..<(width * height) {
            seed = seed &* 1664525 &+ 1013904223
            pixels[i] = seed | 0xff000000
        }
        let image = try #require(context.makeImage())
        let start = Date()
        let rounded = try #require(ScreenshotOutput.roundCorners(image, radius: 36))
        let rounding = Date()
        let shadow = try #require(ScreenshotOutput.addShadow(rounded, size: 36, color: CGColor(gray: 0, alpha: 0.3)))
        let shadowing = Date()
        let png = try #require(PasteboardService.encodePNG(shadow, pixelScale: 2))
        let encoded = Date()
        print("COPY_BENCH round=\(rounding.timeIntervalSince(start)) shadow=\(shadowing.timeIntervalSince(rounding)) png=\(encoded.timeIntervalSince(shadowing)) bytes=\(png.count)")
        #expect(!png.isEmpty)
    }
}
