import AppKit
import Testing
import ToolboxCore
@testable import FeatureScreenshot

@MainActor
struct ToolbarClickTests {
    final class DragReceiver: NSView {
        var forwardedDrags = 0
        override func mouseDragged(with event: NSEvent) { forwardedDrags += 1 }
    }

    func mouse(_ type: NSEvent.EventType, _ point: CGPoint = CGPoint(x: 18, y: 24)) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                        windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
    }

    @Test func 点击确认时轻微拖动不冒泡且松开只触发一次() throws {
        let parent = DragReceiver(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let button = IconButton(symbol: "checkmark", label: "拷贝截图到剪切板")
        button.frame = CGRect(x: 0, y: 0, width: 36, height: 48)
        parent.addSubview(button)
        var copies = 0
        button.onClick = { copies += 1 }
        button.mouseDown(with: try mouse(.leftMouseDown))
        button.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 19, y: 25)))
        button.mouseUp(with: try mouse(.leftMouseUp, CGPoint(x: 19, y: 25)))
        button.mouseUp(with: try mouse(.leftMouseUp))
        #expect(parent.forwardedDrags == 0)
        #expect(copies == 1)
    }

    @Test func 拖出按钮再松开不执行复制() throws {
        let button = IconButton(symbol: "checkmark", label: "copy")
        button.frame = CGRect(x: 0, y: 0, width: 36, height: 48)
        var copies = 0
        button.onClick = { copies += 1 }
        button.mouseDown(with: try mouse(.leftMouseDown))
        button.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: 80, y: 25)))
        button.mouseUp(with: try mouse(.leftMouseUp, CGPoint(x: 80, y: 25)))
        #expect(copies == 0)
    }

    @Test func 子控件转发的拖动不能隐藏已就绪的截图工具栏() throws {
        let screen = try #require(NSScreen.main)
        let context = try #require(CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let store = SettingsStore(defaults: UserDefaults(suiteName: "xtools.toolbar.\(UUID())")!)
        let settings = ScreenshotSettings(store: store)
        let shortcuts = ToolShortcuts(settings: store)
        let session = CaptureSession(screens: [], windows: [], shortcuts: shortcuts, settings: settings) { _, _ in }
        let view = SelectionView(frozen: FrozenScreen(screen: screen, image: image), windowRects: [],
                                 shortcuts: shortcuts, settings: settings, purpose: nil, session: session)
        view.mouseDown(with: try mouse(.leftMouseDown))
        view.mouseUp(with: try mouse(.leftMouseUp))
        let toolbar = try #require(view.subviews.compactMap { $0 as? AnnotationToolbar }.first)
        #expect(!toolbar.isHidden)
        let selection = view.selection
        view.mouseDragged(with: try mouse(.leftMouseDragged))
        #expect(!toolbar.isHidden)
        #expect(view.selection == selection)
    }
}
