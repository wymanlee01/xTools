import CoreGraphics
import Foundation
import ImageIO
import Testing
import ToolboxCore
@testable import FeatureScreenshot

struct ScreenshotSettingsTests {
    func makeSettings() -> ScreenshotSettings {
        let defaults = UserDefaults(suiteName: "xtools.tests.\(UUID().uuidString)")!
        return ScreenshotSettings(store: SettingsStore(defaults: defaults).scoped("screenshot"))
    }

    @Test func 截图设置默认值() {
        let settings = makeSettings()
        #expect(settings.captureHotkey?.displayName == "F5")
        #expect(!settings.captureCursor)
        #expect(!settings.crosshair)
        #expect(settings.rightClickExit)
        #expect(settings.addShadow && settings.shadowSize == 4)
        #expect(settings.addCorner && settings.cornerSize == 16)
        #expect(settings.format == .png)
        #expect(!settings.playSound && !settings.alsoCopy && settings.genericRGB)
        #expect(settings.doubleClickAction == .copy)  // iShot doubleLeftButtonAction = 4
        #expect(settings.tipDelay == 0.5)
    }

    func makeWhite(width: Int = 40, height: Int = 20) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    @Test func 连续圆角在半径处仍平滑过渡() throws {
        let settings = makeSettings()
        settings.store.set(false, for: "addShadow")
        let effects = ScreenshotOutput.Effects(settings: settings, pixelScale: 2)
        #expect(effects.cornerRadius == 32)
        let image = ScreenshotOutput.applyEffects(to: makeWhite(width: 200, height: 120), effects: effects)
        let data = try #require(image.dataProvider?.data)
        let pixels = try #require(CFDataGetBytePtr(data))
        // 白底图最外行在普通圆弧的切点已经完全不透明，连续曲线会更晚贴合直边。
        #expect(pixels[3] == 0)
        #expect((1...254).contains(pixels[32 * 4 + 3]))
        #expect(pixels[100 * 4 + 3] == 255)
    }

    @Test func 阴影四周留出阴影大小的边() {
        let settings = makeSettings()
        // 默认阴影 4 点，2 倍图每边多 8 像素
        let image = ScreenshotOutput.applyEffects(to: makeWhite(), pixelScale: 2, settings: settings)
        #expect(image.width == 40 + 16 && image.height == 20 + 16)
    }

    @Test func 后台效果使用拷贝时的设置快照() {
        let settings = makeSettings()
        let effects = ScreenshotOutput.Effects(settings: settings, pixelScale: 2)
        settings.store.set(false, for: "addShadow")
        settings.store.set(false, for: "addCorner")
        let image = ScreenshotOutput.applyEffects(to: makeWhite(), effects: effects)
        #expect(image.width == 40 + 16 && image.height == 20 + 16)
    }

    @Test func 关掉阴影和圆角时原样输出() {
        let settings = makeSettings()
        settings.store.set(false, for: "addShadow")
        settings.store.set(false, for: "addCorner")
        let image = ScreenshotOutput.applyEffects(to: makeWhite(), pixelScale: 2, settings: settings)
        #expect(image.width == 40 && image.height == 20)
    }

    @Test func 按格式编码() throws {
        let settings = makeSettings()
        let png = try #require(ScreenshotOutput.encode(makeWhite(), pixelScale: 1, settings: settings))
        #expect(png.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        settings.store.set("jpg", for: "format")
        let jpg = try #require(ScreenshotOutput.encode(makeWhite(), pixelScale: 1, settings: settings))
        #expect(jpg.prefix(2) == Data([0xFF, 0xD8]))
        settings.store.set("pdf", for: "format")
        let pdf = try #require(ScreenshotOutput.encode(makeWhite(), pixelScale: 1, settings: settings))
        #expect(pdf.prefix(4) == Data("%PDF".utf8))
    }

    @Test func 普通质量缩成1倍() throws {
        let settings = makeSettings()
        settings.store.set(true, for: "normalQuality")
        let data = try #require(ScreenshotOutput.encode(makeWhite(), pixelScale: 2, settings: settings))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 20 && image.height == 10)
    }
}
