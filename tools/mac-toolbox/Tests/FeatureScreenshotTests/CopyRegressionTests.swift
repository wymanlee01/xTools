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
    func module(_ board: NSPasteboard, configure: (SettingsStore) -> Void = { _ in }) -> ScreenshotModule {
        let defaults = UserDefaults(suiteName: "xtools.copy.\(UUID())")!
        let settings = SettingsStore(defaults: defaults)
        settings.scoped("screenshot").set("", for: "hotkey.capture")
        configure(settings.scoped("screenshot"))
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
    @Test(arguments: [false, true])
    func 保存截图会同时复制且不受旧版关闭设置影响(legacyDisabled: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = NSPasteboard.withUniqueName()
        let module = module(board) { store in
            store.set(directory.path, for: "saveDirectory")
            if legacyDisabled { store.set(false, for: "alsoCopy") }
        }
        defer { module.stop(); board.releaseGlobally() }
        module.handle(.save, output: CaptureOutput(image: try image(), frame: nil, scale: 2, displayID: 0))
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while board.data(forType: .png) == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let png = try #require(board.data(forType: .png))
        #expect(CGImageSourceCreateWithData(png as CFData, nil) != nil)
        #expect(board.string(forType: PasteboardService.sourceType) == "screenshot")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let file = try #require(files.first)
        #expect(file.pathExtension == "png")
        #expect(CGImageSourceCreateWithURL(file as CFURL, nil) != nil)
    }

    @Test func 复制截图时标记实际增加的阴影宽度() async throws {
        let board = NSPasteboard(name: .init(UUID().uuidString))
        let module = module(board)
        defer { module.stop(); board.releaseGlobally() }
        module.handle(.copy, output: CaptureOutput(image: try image(), frame: nil, scale: 2, displayID: 0))
        try await wait(module)
        let png = try #require(board.data(forType: .png))
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let result = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let pad = try #require(board.string(forType: PasteboardService.shadowInsetType).flatMap(Int.init))
        #expect(pad > 0)
        #expect(result.width == 32 + 2 * pad)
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

extension CopyRegressionTests {
    @Test func 后台保存和复制共用快照且不覆盖同名文件() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let settings = ScreenshotSettings(store: SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        settings.store.set(false, for: "addCorner")
        settings.store.set(false, for: "addShadow")
        let effects = ScreenshotOutput.Effects(settings: settings, pixelScale: 2)
        let encoding = ScreenshotOutput.Encoding(settings)
        let source = try image()
        var style = AnnotationStyle()
        style.filled = true
        let box = CGRect(x: 0, y: 0, width: 16, height: 16)
        let mark = Annotation(shape: .rectangle(box), style: style)
        let snapshot = AnnotationRenderSnapshot(baseImage: source, canvasSize: box.size, items: [mark])
        let output = CaptureOutput(image: source, frame: box, scale: 2, displayID: 0, exportSnapshot: snapshot)
        let png = try await ScreenshotExporter.shared.save(output, to: url, overwrite: false, effects: effects,
                                                            encoding: encoding, copy: true).png
        let file = try Data(contentsOf: url)
        for data in [file, try #require(png)] {
            let decoder = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let result = try #require(CGImageSourceCreateImageAtIndex(decoder, 0, nil))
            #expect(result.width == 32)
            let pixel = try #require(PixelColor.read(from: result, x: 16, y: 16))
            #expect(pixel.hex == "#FF0000")
        }
        do {
            _ = try await ScreenshotExporter.shared.save(output, to: url, overwrite: false, effects: effects,
                                                           encoding: encoding, copy: false)
            Issue.record("同名截图不应覆盖")
        } catch {
            #expect(try Data(contentsOf: url) == file)
        }
    }
}

extension CopyRegressionTests {
    @Test func 连续画笔保留完整轨迹且只产生一次撤销() throws {
        let canvas = AnnotationCanvas(frame: CGRect(x: 0, y: 0, width: 32, height: 32), baseImage: try image())
        canvas.tool = .pencil
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 10), modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        }
        canvas.mouseDown(with: try mouse(.leftMouseDown, 1))
        for x in 2...30 { canvas.mouseDragged(with: try mouse(.leftMouseDragged, CGFloat(x))) }
        #expect(canvas.document.items.isEmpty)
        canvas.mouseUp(with: try mouse(.leftMouseUp, 30))
        #expect(canvas.subviews.isEmpty)
        #expect(canvas.document.items.first?.shape == .pencil((1...30).map { CGPoint(x: $0, y: 10) }))
        canvas.undo()
        #expect(canvas.document.items.isEmpty)
    }
}
