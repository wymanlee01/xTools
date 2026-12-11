import AppKit
import ImageIO
import Testing
import ToolboxCore
@testable import FeatureScreenshot

@MainActor
struct CopyRegressionTests {
    func image() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        return try #require(context.makeImage())
    }
    func module(_ board: NSPasteboard) -> ScreenshotModule {
        let defaults = UserDefaults(suiteName: "xtools.copy.\(UUID())")!
        let settings = SettingsStore(defaults: defaults)
        settings.scoped("screenshot").set("", for: "hotkey.capture")
        settings.scoped("screenshot").set(false, for: "playSound")
        let module = ScreenshotModule()
        module.start(context: ToolContext(settings: settings, hotkeys: HotkeyCenter(), permissions: PermissionCenter(),
                                         pasteboard: PasteboardService(pasteboard: board), services: ServiceRegistry()))
        return module
    }
    func wait(_ module: ScreenshotModule) async throws {
        let deadline = Date().addingTimeInterval(5)
        while module.copyTask != nil, Date() < deadline { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(module.copyTask == nil)
    }
    @Test func 取消下一次框选不会静默丢弃正在复制的截图() async throws {
        let board = NSPasteboard(name: .init("xtools.copy.\(UUID())"))
        let module = module(board)
        defer { module.stop(); board.releaseGlobally() }
        module.handle(.copy, output: CaptureOutput(image: try image(), frame: nil, scale: 2, displayID: 0))
        module.handle(.cancel, output: nil)
        try await wait(module)
        let data = try #require(board.data(forType: .png))
        #expect(CGImageSourceCreateWithData(data as CFData, nil) != nil)
        #expect(board.string(forType: PasteboardService.sourceType) == "screenshot")
    }
    @Test func 编码期间复制的新内容不会被迟到截图覆盖() async throws {
        let board = NSPasteboard(name: .init("xtools.copy.\(UUID())"))
        let module = module(board)
        defer { module.stop(); board.releaseGlobally() }
        module.handle(.copy, output: CaptureOutput(image: try image(), frame: nil, scale: 2, displayID: 0))
        board.clearContents()
        board.setString("new content", forType: .string)
        try await wait(module)
        #expect(board.string(forType: .string) == "new content")
        #expect(board.data(forType: .png) == nil)
    }
    @Test func 后台导出的标注快照不随界面修改而变化() throws {
        let canvas = AnnotationCanvas(frame: CGRect(x: 0, y: 0, width: 32, height: 32), baseImage: try image())
        var style = AnnotationStyle()
        style.filled = true
        let mark = Annotation(shape: .rectangle(CGRect(x: 0, y: 0, width: 32, height: 32)), style: style)
        canvas.document.add(mark)
        let snapshot = canvas.exportSnapshot()
        canvas.document.remove(id: mark.id)
        let rendered = try #require(snapshot.render())
        let context = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(rendered, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let pixel = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        #expect(pixel[0] > 240 && pixel[2] < 10)
        #expect(canvas.document.items.isEmpty)
    }
}
