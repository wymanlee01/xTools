import CoreGraphics
import Foundation
import Testing
@testable import FeatureScreenshot

struct ScrollStitcherTests {
    private let width = 96
    private let viewport = 240

    /// 确定性的纹理。逐行比较输出，检测倒置、漏行和重复行。
    private func image(offset: Int, height: Int, fixedBars: Bool = false, period: Int? = nil) throws -> CGImage {
        var pixels = [UInt8]()
        for y in 0..<height {
            for x in 0..<width {
                if fixedBars && (y < 18 || y >= height - 18) {
                    pixels.append(y < 18 ? 45 : 212)
                } else {
                    let pageY = period.map { (y + offset) % $0 } ?? (y + offset)
                    let hash = UInt32(pageY * 53 + x / 6) &* 2_654_435_761
                    pixels.append(UInt8(truncatingIfNeeded: hash ^ (hash >> 13) ^ (hash >> 23)))
                }
            }
        }
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        return try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8,
                                    bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    private func pixels(_ image: CGImage) throws -> Data {
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
                                             bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: try #require(context.data), count: context.bytesPerRow * image.height)
    }

    @Test func 拼接后保留原始像素且固定栏只出现一次() throws {
        var stitcher = ScrollStitcher()
        #expect(try stitcher.append(image(offset: 0, height: viewport, fixedBars: true)) == .ready)
        #expect(try stitcher.append(image(offset: 79, height: viewport, fixedBars: true)) == .appended)
        #expect(stitcher.height == 319)
        #expect(try stitcher.append(image(offset: 210, height: viewport, fixedBars: true)) == .appended)
        let output = try #require(stitcher.render())
        #expect(output.width == width)
        #expect(output.height == 450)
        let actual = try pixels(output)
        let expected = try pixels(image(offset: 0, height: 450, fixedBars: true))
        #expect(actual == expected)
    }

    @Test func 静止回滚大跳和恢复都不会重复或漏掉内容() throws {
        var stitcher = ScrollStitcher()
        let first = try image(offset: 0, height: viewport)
        let second = try image(offset: 64, height: viewport)
        #expect(stitcher.append(first) == .ready)
        #expect(stitcher.append(first) == .unchanged)
        #expect(stitcher.append(second) == .appended)
        #expect(stitcher.height == 304)
        #expect(stitcher.append(first) == .noOverlap)
        #expect(try stitcher.append(image(offset: 700, height: viewport)) == .noOverlap)
        #expect(stitcher.append(second) == .unchanged)
        #expect(try stitcher.append(image(offset: 134, height: viewport)) == .appended)
        let output = try #require(stitcher.render())
        let actual = try pixels(output)
        let expected = try pixels(image(offset: 0, height: 374))
        #expect(actual == expected)
    }

    @Test func 重复纹理有多个相同匹配时拒绝追加() throws {
        var stitcher = ScrollStitcher()
        #expect(try stitcher.append(image(offset: 0, height: viewport, period: 30)) == .ready)
        #expect(try stitcher.append(image(offset: 13, height: viewport, period: 30)) == .noOverlap)
        #expect(stitcher.height == viewport)
    }

    @Test func 细小滚动和右侧滚动条变化不影响拼接() throws {
        func imageWithScrollbar(offset: Int, barTop: Int) throws -> CGImage {
            var pixels = [UInt8]()
            for y in 0..<viewport {
                for x in 0..<width {
                    if x >= width - 5 {
                        pixels.append((y >= barTop && y < barTop + 40) ? 10 : 240)
                    } else {
                        let pageY = y + offset
                        let hash = UInt32(pageY * 53 + x / 6) &* 2_654_435_761
                        pixels.append(UInt8(truncatingIfNeeded: hash ^ (hash >> 13) ^ (hash >> 23)))
                    }
                }
            }
            let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
            return try #require(CGImage(width: width, height: viewport, bitsPerComponent: 8, bitsPerPixel: 8,
                                        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        }
        var stitcher = ScrollStitcher()
        #expect(try stitcher.append(imageWithScrollbar(offset: 0, barTop: 10)) == .ready)
        #expect(try stitcher.append(imageWithScrollbar(offset: 6, barTop: 30)) == .appended)
        #expect(try stitcher.append(imageWithScrollbar(offset: 14, barTop: 60)) == .appended)
        #expect(stitcher.height == viewport + 14)
        #expect(stitcher.appendCount == 2)
        let preview = try #require(stitcher.previewImage(maxWidth: 48, maxHeight: 120))
        #expect(preview.width <= 48 && preview.height <= 120)
        stitcher.reset()
        #expect(stitcher.height == 0 && stitcher.appendCount == 0)
    }

    @Test func 底部补截会无损拼接到末尾并支持清除() throws {
        var stitcher = ScrollStitcher()
        let top = try image(offset: 0, height: viewport)
        let bottom = try image(offset: viewport, height: 60)
        #expect(stitcher.append(top) == .ready)
        stitcher.setBottomExtension(bottom)
        #expect(stitcher.height == viewport)
        #expect(stitcher.outputHeight == viewport + 60)
        let output = try #require(stitcher.render())
        #expect(output.height == viewport + 60)
        let actual = try pixels(output)
        let expected = try pixels(image(offset: 0, height: viewport + 60))
        #expect(actual == expected)
        stitcher.setBottomExtension(nil)
        #expect(stitcher.outputHeight == viewport)
    }
}
