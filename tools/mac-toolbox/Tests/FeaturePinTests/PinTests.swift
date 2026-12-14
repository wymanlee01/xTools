import AppKit
import Testing
import ToolboxCore
@testable import FeaturePin

struct PinRulesTests {
    @Test func 滚轮缩放按速度分档() {
        #expect(PinRules.zoomStep(forDelta: 3) == 1)
        #expect(PinRules.zoomStep(forDelta: -8) == 5)
        #expect(PinRules.zoomStep(forDelta: 15) == 10)
        #expect(PinRules.zoomStep(forDelta: 40) == 20)
        #expect(PinRules.zoomStep(forDelta: 100) == 30)
    }

    @Test func 透明度按速度分档() {
        #expect(PinRules.opacityStep(forDelta: 2) == 1)
        #expect(PinRules.opacityStep(forDelta: 9) == 2)
        #expect(PinRules.opacityStep(forDelta: 25) == 5)
        #expect(PinRules.opacityStep(forDelta: 60) == 10)
        #expect(PinRules.opacityStep(forDelta: 90) == 30)
        #expect(PinRules.clampOpacity(0.02) == 0.1)
        #expect(PinRules.clampOpacity(1.5) == 1)
    }

    @Test func 缩放不小于60乘30也不超过800() {
        let size = CGSize(width: 300, height: 100)
        #expect(PinRules.clampScale(5, baseSize: size) == 30)    // 高度 30 点 → 30%
        #expect(PinRules.clampScale(2000, baseSize: size) == 800)
        #expect(PinRules.clampScale(150, baseSize: size) == 150)
    }

    @Test func 超大图片初始缩小到屏幕90以内() {
        #expect(PinRules.initialScale(imageSize: CGSize(width: 400, height: 300), screenSize: CGSize(width: 1440, height: 900)) == 100)
        #expect(PinRules.initialScale(imageSize: CGSize(width: 2880, height: 900), screenSize: CGSize(width: 1440, height: 900)) == 44)
    }

    @Test func 以鼠标位置为中心缩放() {
        let original = CGRect(x: 100, y: 100, width: 222, height: 122)
        let base = CGSize(width: 200, height: 100)
        let frame = PinImageOps.zoomedFrame(original, baseSize: base, to: 200, anchor: CGPoint(x: 61, y: 61))
        #expect(frame == CGRect(x: 50, y: 50, width: 422, height: 222))
        let restored = PinImageOps.zoomedFrame(frame, baseSize: base, to: 100, anchor: CGPoint(x: 111, y: 111))
        #expect(restored == original)
    }
}

struct PinImageOpsTests {
    /// 2×1 的图：左红右蓝
    func makeImage() -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
        return context.makeImage()!
    }

    /// 读像素颜色（原点左上），返回 "R" / "B"
    func color(_ image: CGImage, _ x: Int, _ y: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes[0] > 200 ? "R" : (bytes[2] > 200 ? "B" : "?")
    }

    @Test func 向左旋转后红色在下() throws {
        let image = try #require(PinImageOps.apply(.rotateLeft, to: makeImage()))
        #expect(image.width == 1 && image.height == 2)
        // 左红右蓝逆时针转 90°：右边（蓝）转到上面，左边（红）转到下面
        #expect(color(image, 0, 0) == "B")
        #expect(color(image, 0, 1) == "R")
    }

    @Test func 向右旋转后红色在上() throws {
        let image = try #require(PinImageOps.apply(.rotateRight, to: makeImage()))
        #expect(color(image, 0, 0) == "R")
        #expect(color(image, 0, 1) == "B")
    }

    @Test func 水平翻转左右互换() throws {
        let image = try #require(PinImageOps.apply(.flipHorizontal, to: makeImage()))
        #expect(color(image, 0, 0) == "B")
        #expect(color(image, 1, 0) == "R")
    }

    @Test func 文字转成图片带边距和倍率() throws {
        let text = NSAttributedString(string: "贴图", attributes: [.font: NSFont.systemFont(ofSize: 14)])
        let image = try #require(PinImageOps.image(from: text, scale: 2))
        // 四周各 10 点边距，2 倍像素
        #expect(image.width > 40 * 2 && image.height > 20 * 2)
        #expect(image.width % 2 == 0)
        #expect(PinImageOps.image(from: NSAttributedString(string: ""), scale: 2) == nil)
    }
}

struct PinShadowTests {
    @Test func 贴回原位时窗口比选区四周大11点() {
        #expect(PinRules.windowFrame(forContent: CGRect(x: 100, y: 100, width: 50, height: 40))
                == CGRect(x: 89, y: 89, width: 72, height: 62))
    }
}

@MainActor
struct PinPasteboardTests {
    @Test func Retina截图复制后贴图保持原始显示尺寸() throws {
        let board = NSPasteboard(name: .init("xtools.tests.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let image = try #require(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let service = PasteboardService(pasteboard: board)
        for pixelScale: CGFloat in [1, 2] {
            let png = try #require(PasteboardService.encodePNG(image, pixelScale: pixelScale))
            #expect(service.write(png: png, source: "screenshot"))
            let (pinned, scale) = try #require(PinManager.image(from: board))
            #expect(abs(CGFloat(pinned.width) / scale - 400 / pixelScale) < 0.1)
            #expect(abs(CGFloat(pinned.height) / scale - 200 / pixelScale) < 0.1)
            // 贴图再复制，倍率仍保留，不会越贴越大。
            #expect(service.write(image: pinned, source: "pin", pixelScale: scale))
            let (repinned, nextScale) = try #require(PinManager.image(from: board))
            #expect(abs(CGFloat(repinned.width) / nextScale - 400 / pixelScale) < 0.1)
        }
    }

    @Test func 剪贴板文字能转成贴图() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("xtools.tests.\(UUID().uuidString)"))
        board.clearContents()
        board.setString("hello", forType: .string)
        let (image, scale) = try #require(PinManager.image(from: board))
        #expect(image.width > 0 && scale > 0)
        board.releaseGlobally()
    }

    @Test func 空剪贴板没有可贴内容() {
        let board = NSPasteboard(name: NSPasteboard.Name("xtools.tests.\(UUID().uuidString)"))
        board.clearContents()
        #expect(PinManager.image(from: board) == nil)
        board.releaseGlobally()
    }
}

struct PinSettingsTests {
    @Test func 默认值和iShot一致() {
        let defaults = UserDefaults(suiteName: "xtools.tests.\(UUID().uuidString)")!
        let settings = PinSettings(store: SettingsStore(defaults: defaults).scoped("pin"))
        #expect(settings.showsControls && settings.doubleClickClose && !settings.pinnedToOneSpace)
        #expect(settings.cornerRadius == 8)
        #expect(settings.defaultOpacity == 1)
        #expect(settings.pasteHotkey?.displayName == "F6")
        #expect(settings.toggleHotkey?.displayName == "⇧F6")
    }
}

@MainActor
struct PinLayerTests {
    @Test func 新复制的截图贴回时去除导出阴影并保留倍率() throws {
        let board = NSPasteboard(name: .init(UUID().uuidString))
        defer { board.releaseGlobally() }
        let service = PasteboardService(pasteboard: board)
        let context = try #require(CGContext(data: nil, width: 472, height: 272, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let png = try #require(PasteboardService.encodePNG(image, pixelScale: 2))
        #expect(service.write(png: png, source: "screenshot", request: service.beginWrite(), shadowInset: 36))
        let (content, scale) = try #require(PinManager.image(from: board))
        #expect(content.width == 400 && content.height == 200)
        #expect(abs(scale - 2) < 0.01)
        #expect(board.data(forType: .png) == png)
    }

    @Test func 不裁剪未标记和非法留边的图片() throws {
        let context = try #require(CGContext(data: nil, width: 12, height: 8, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        for inset in [nil, -1, 0, 4, Int.max] {
            #expect(PasteboardService.pinContent(image, shadowInset: inset) === image)
        }
    }


    @Test func Retina贴图切换焦点和缩放不会更换原图() throws {
        let context = try #require(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let view = PinView(frame: CGRect(x: 0, y: 0, width: 222, height: 122), image: image, pixelScale: 2)
        view.setDecoration(radius: 8, shadow: PinRules.activeShadow)
        view.layoutSubtreeIfNeeded()
        let outline = try #require(view.layer?.sublayers?.first { $0.shadowPath != nil })
        let content = try #require(outline.sublayers?.first)
        #expect(content.frame == CGRect(x: 0, y: 0, width: 200, height: 100))
        #expect((content.contents as AnyObject?) === image)
        #expect(outline.shadowOpacity == 1)
        #expect(outline.shadowRadius == 3.6)
        #expect(outline.shadowOffset == .zero)
        #expect(outline.shadowPath?.boundingBox == outline.bounds.insetBy(dx: -1, dy: -1))
        #expect(outline.frame == view.bounds.insetBy(dx: 11, dy: 11))
        #expect(outline.shadowColor == PinRules.activeShadow)
        view.setFrameSize(CGSize(width: 422, height: 222))
        view.setDecoration(radius: 8, shadow: PinRules.inactiveShadow)
        view.layoutSubtreeIfNeeded()
        #expect(outline.shadowOpacity == 1)
        #expect(outline.shadowRadius == 3.6)
        #expect(outline.shadowOffset == .zero)
        #expect(outline.shadowPath?.boundingBox == outline.bounds.insetBy(dx: -1, dy: -1))
        #expect(outline.frame == view.bounds.insetBy(dx: 11, dy: 11))
        #expect(outline.shadowColor == PinRules.inactiveShadow)
        #expect(outline.borderWidth == 0)
        view.setDecoration(radius: 8, shadow: nil)
        view.layoutSubtreeIfNeeded()
        #expect(content.frame == CGRect(x: 0, y: 0, width: 400, height: 200))
        #expect(outline.shadowOpacity == 0)
        #expect(outline.borderWidth == 0)
        #expect(content.cornerRadius == 16)
        #expect((content.contents as AnyObject?) === image)
    }
}
