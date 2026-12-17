import AppKit
import Testing
import ToolboxCore
@testable import FeatureScreenshot

struct SmartRegionTests {
    private let panel = CGRect(x: 72, y: 48, width: 260, height: 156)
    private let inner = CGRect(x: 100, y: 104, width: 200, height: 72)

    private func sample(size: CGSize = CGSize(width: 480, height: 320), scale: Int = 1,
                        nested: Bool = false, open: Bool = false) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: Int(size.width) * scale, height: Int(size.height) * scale,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        func fill(_ rect: CGRect, _ value: CGFloat, radius: CGFloat = 0) {
            context.setFillColor(red: value, green: value, blue: value, alpha: 1)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
        fill(CGRect(origin: .zero, size: size), 0.095)
        fill(CGRect(x: 0, y: 0, width: 224, height: size.height), 0.13)
        if open {
            fill(CGRect(x: 72, y: 48, width: 260, height: 1), 0.7)
            fill(CGRect(x: 72, y: 204, width: 260, height: 1), 0.7)
            fill(CGRect(x: 72, y: 48, width: 1, height: 156), 0.7)
        } else {
            // 跨过侧栏的深色圆角浮层，带细描边、分隔线和一行按钮。
            fill(panel, 0.26, radius: 16)
            fill(panel.insetBy(dx: 0.5, dy: 0.5), 0.17, radius: 15.5)
            fill(CGRect(x: 84, y: 90, width: 236, height: 1), 0.25)
            fill(CGRect(x: 76, y: 52, width: 252, height: 31), 0.25, radius: 12)
            if nested { fill(inner, 0.9, radius: 6) }
        }
        return try #require(context.makeImage())
    }

    @Test(arguments: [1, 2])
    func 深色弹框跨侧栏且内部按钮不抢选区(scale: Int) throws {
        let image = try sample(scale: scale)
        let regions = SmartRegionDetector.detect(in: image, scale: CGFloat(scale))
        #expect(regions == [panel])
    }

    @Test func 缺一条边的分隔线不算面板() throws {
        #expect(SmartRegionDetector.detect(in: try sample(open: true), scale: 1).isEmpty)
    }

    @Test func 原图逐边剔除背景和透出文字的描边且不重复收缩() throws {
        let context = try #require(CGContext(data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        // 粗选区上下左右各多含 1 行背景和 1 行半透明描边。
        let coarse = CGRect(x: 20, y: 30, width: 280, height: 140)
        let clean = coarse.insetBy(dx: 2, dy: 2)
        context.setFillColor(gray: 0.12, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
        context.setFillColor(gray: 0.8, alpha: 1)
        for y in stride(from: 60, to: 140, by: 8) {
            context.fill(CGRect(x: 14, y: y, width: 20, height: 3))
        }
        context.setFillColor(gray: 0.44, alpha: 0.5)
        context.fill(clean.insetBy(dx: -1, dy: -1))
        context.setFillColor(gray: 0.18, alpha: 1)
        context.fill(clean)
        let image = try #require(context.makeImage())
        func refine(_ rect: CGRect) -> CGRect {
            SmartRegionDetector.refinedPixelRect(rect, in: image, scale: 2)
        }
        #expect(refine(coarse) == clean)
        #expect(refine(clean) == clean)
        // 左边带有杂色，其他三侧的干净描边要保留。
        #expect(refine(clean.insetBy(dx: -1, dy: -1)) == CGRect(x: 22, y: 31, width: 277, height: 138))
        let regions = SmartRegionDetector.detect(in: image, scale: 2)
        let hit = try #require(regions.first)
        #expect(SelectionGeometry.pixelRect(for: hit, viewHeight: 100, scale: 2,
                                            imageSize: CGSize(width: 320, height: 200)) == clean)
    }

    @Test func 半个屏幕点的偏差只收紧多出来的一列像素() throws {
        let image = try sample(scale: 2, nested: true)
        let pixels = SelectionGeometry.pixelRect(for: inner, viewHeight: 320, scale: 2,
                                                 imageSize: CGSize(width: 960, height: 640))
        let extra = CGRect(x: pixels.minX - 1, y: pixels.minY, width: pixels.width + 1, height: pixels.height)
        #expect(SmartRegionDetector.refinedPixelRect(extra, in: image, scale: 2) == pixels)
    }

    @Test func 紧邻的卡片不会互相借用边框() throws {
        let context = try #require(CGContext(data: nil, width: 340, height: 260, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 340, height: 260))
        let cards = (0..<9).map { CGRect(x: 12 + $0 % 3 * 104, y: 12 + $0 / 3 * 74, width: 100, height: 70) }
        context.setFillColor(gray: 0.8, alpha: 1)
        context.fill(cards)
        let result = SmartRegionDetector.detect(in: try #require(context.makeImage()), scale: 1)
        #expect(result.count == cards.count)
        #expect(cards.allSatisfy { result.contains($0) })
    }

    @MainActor
    private func makeView(legacyDisabled: Bool = false, windows: [CGRect] = []) throws -> SelectionView {
        let screen = try #require(NSScreen.main)
        let image = try sample(size: screen.frame.size, nested: true)
        let store = SettingsStore(defaults: UserDefaults(suiteName: "xtools.snap.\(UUID())")!)
        if legacyDisabled { store.set(false, for: "smartSelection") }
        let settings = ScreenshotSettings(store: store)
        let shortcuts = ToolShortcuts(settings: store)
        let session = CaptureSession(screens: [], windows: [], shortcuts: shortcuts, settings: settings) { _, _ in }
        return SelectionView(frozen: FrozenScreen(screen: screen, image: image), windowRects: windows,
                             shortcuts: shortcuts, settings: settings, purpose: nil, session: session)
    }

    private func mouse(_ type: NSEvent.EventType, x: CGFloat = 150, y: CGFloat = 130) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                                        windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    }

    @MainActor
    @Test func 悬停选内层滚轮逐层扩大再缩小单击锁定() async throws {
        let window = CGRect(x: 10, y: 20, width: 410, height: 270)
        let view = try makeView(windows: [window])
        view.mouseMoved(with: try mouse(.mouseMoved))
        await view.regionTask?.value
        func scroll(_ delta: Int32) throws {
            let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                                          wheel1: delta, wheel2: 0, wheel3: 0))
            view.scrollWheel(with: try #require(NSEvent(cgEvent: cg)))
        }
        #expect(view.highlight == inner)
        try scroll(1)
        #expect(view.highlight == panel)
        try scroll(1)
        #expect(view.highlight == window)
        try scroll(-1)
        view.mouseMoved(with: try mouse(.mouseMoved, x: 151))
        view.mouseDown(with: try mouse(.leftMouseDown))
        view.mouseUp(with: try mouse(.leftMouseUp))
        #expect(view.selection == panel)
        #expect(view.exportSnapshot()?.baseImage.width == Int(panel.width))
        try scroll(-1)
        #expect(view.selection == panel)
    }

    @MainActor
    @Test func 按下鼠标后识别完成不会改变本次单击的范围() async throws {
        let window = CGRect(x: 10, y: 20, width: 410, height: 270)
        let view = try makeView(windows: [window])
        view.mouseMoved(with: try mouse(.mouseMoved))
        view.mouseDown(with: try mouse(.leftMouseDown))
        await view.regionTask?.value
        view.mouseUp(with: try mouse(.leftMouseUp))
        #expect(view.selection == window)
        view.clearSelection()
        view.mouseMoved(with: try mouse(.mouseMoved))
        #expect(view.highlight == inner)
    }

    @MainActor
    @Test func 手动拖拽优先于自动吸附() async throws {
        let view = try makeView()
        await view.regionTask?.value
        view.mouseMoved(with: try mouse(.mouseMoved))
        #expect(view.highlight == inner)
        view.mouseDown(with: try mouse(.leftMouseDown))
        view.mouseDragged(with: try mouse(.leftMouseDragged, x: 200, y: 158))
        view.mouseUp(with: try mouse(.leftMouseUp, x: 200, y: 158))
        #expect(view.selection == CGRect(x: 150, y: 130, width: 50, height: 28))
    }

    @MainActor
    @Test func 旧版关闭设置不影响截图智能吸附() async throws {
        let view = try makeView(legacyDisabled: true, windows: [panel])
        await view.regionTask?.value
        view.mouseMoved(with: try mouse(.mouseMoved))
        #expect(view.highlight == inner)
    }

    @MainActor
    @Test func 前方有小窗口时保留窗口框选() async throws {
        let front = CGRect(x: 125, y: 120, width: 80, height: 48)
        let view = try makeView(windows: [front, panel])
        await view.regionTask?.value
        view.mouseMoved(with: try mouse(.mouseMoved))
        #expect(view.highlight == front)
    }
}
