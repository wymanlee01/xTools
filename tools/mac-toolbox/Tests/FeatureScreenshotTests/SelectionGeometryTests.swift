import CoreGraphics
import Foundation
import Testing
@testable import FeatureScreenshot

struct SelectionGeometryTests {
    @Test func 反向拖拽也能得到正矩形() {
        let rect = SelectionGeometry.rect(from: CGPoint(x: 100, y: 80), to: CGPoint(x: 40, y: 20))
        #expect(rect == CGRect(x: 40, y: 20, width: 60, height: 60))
    }

    @Test func 视图坐标转像素坐标会翻转Y轴并乘倍率() {
        // 屏幕高 100 点，2 倍屏；选区在左下角 (10,10) 大小 20×30
        let rect = SelectionGeometry.pixelRect(for: CGRect(x: 10, y: 10, width: 20, height: 30),
                                               viewHeight: 100, scale: 2,
                                               imageSize: CGSize(width: 400, height: 200))
        #expect(rect == CGRect(x: 20, y: 120, width: 40, height: 60))
    }

    @Test func 超出图片的部分会被裁掉() {
        let rect = SelectionGeometry.pixelRect(for: CGRect(x: -10, y: 0, width: 50, height: 100),
                                               viewHeight: 100, scale: 1,
                                               imageSize: CGSize(width: 200, height: 100))
        #expect(rect == CGRect(x: 0, y: 0, width: 40, height: 100))
    }

    @Test func 副屏上的窗口坐标转换() {
        // 主屏高 1000；副屏在主屏右侧，frame 原点 (1440, 0)
        let rect = SelectionGeometry.viewRect(forGlobal: CGRect(x: 1500, y: 100, width: 300, height: 200),
                                              primaryScreenHeight: 1000,
                                              screenFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1000))
        #expect(rect == CGRect(x: 60, y: 700, width: 300, height: 200))
    }

    @Test func 窗口识别保留本进程可见窗口并过滤透明窗口() {
        let frame = CGRect(x: 80, y: 60, width: 750, height: 550)
        let window: [String: Any] = [
            kCGWindowOwnerPID as String: ProcessInfo.processInfo.processIdentifier,
            kCGWindowBounds as String: frame.dictionaryRepresentation,
            kCGWindowLayer as String: 0,
            kCGWindowAlpha as String: 1.0
        ]
        var transparent = window
        transparent[kCGWindowAlpha as String] = 0.0
        let windows = ScreenCapturer.selectableWindows(from: [transparent, window])
        #expect(windows.map(\.frame) == [frame])
    }

    @Test func 窗口识别排除程序坞的整屏透明窗口() {
        let fullScreen = CGSize(width: 1920, height: 1080)
        #expect(!ScreenCapturer.isSelectable(layer: 20, alpha: 1, size: fullScreen, bundleID: "com.apple.dock"))
        #expect(ScreenCapturer.isSelectable(layer: 0, alpha: 1, size: CGSize(width: 800, height: 600), bundleID: "com.tencent.xinWeChat"))
    }

    @Test func 窗口识别排除桌面层级和透明或过小的窗口() {
        let size = CGSize(width: 800, height: 600)
        #expect(!ScreenCapturer.isSelectable(layer: -2147483601, alpha: 1, size: size, bundleID: nil))
        #expect(!ScreenCapturer.isSelectable(layer: 1000, alpha: 0.003, size: size, bundleID: nil))
        #expect(!ScreenCapturer.isSelectable(layer: 0, alpha: 1, size: CGSize(width: 1, height: 1), bundleID: nil))
        // 菜单栏（层级 24）可以选中
        #expect(ScreenCapturer.isSelectable(layer: 24, alpha: 1, size: CGSize(width: 1920, height: 30), bundleID: nil))
    }
}
