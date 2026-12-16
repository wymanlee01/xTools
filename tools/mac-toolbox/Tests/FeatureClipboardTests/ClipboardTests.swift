import AppKit
import Testing
import ToolboxCore
@testable import FeatureClipboard

/// 每个测试用独立的临时目录和私有剪贴板，不碰真实的历史和系统剪贴板
struct ClipStoreTests {
    func makeStore() -> ClipStore {
        ClipStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("xtools-tests-\(UUID().uuidString)"))
    }

    func text(_ value: String, date: Date = Date(), pinned: Bool = false) -> ClipItem {
        ClipItem(kind: .text, text: value, date: date, pinned: pinned,
                 fingerprint: ClipItem.fingerprint(kind: .text, data: Data(value.utf8)))
    }

    @Test func 新记录在最前面且相同内容去重() {
        let store = makeStore()
        store.add(text("a"), limit: 10, keepDays: nil)
        store.add(text("b"), limit: 10, keepDays: nil)
        store.add(text("a"), limit: 10, keepDays: nil)
        #expect(store.items.map(\.text) == ["a", "b"])
    }

    @Test func 去重时保留收藏状态() {
        let store = makeStore()
        store.add(text("a"), limit: 10, keepDays: nil)
        store.togglePin(id: store.items[0].id)
        store.add(text("a"), limit: 10, keepDays: nil)
        #expect(store.items[0].pinned)
    }

    @Test func 超出数量和天数时清理但保留收藏() {
        let store = makeStore()
        store.add(text("旧收藏", date: Date().addingTimeInterval(-40 * 86_400), pinned: true), limit: 2, keepDays: nil)
        store.add(text("过期", date: Date().addingTimeInterval(-40 * 86_400)), limit: 2, keepDays: nil)
        store.add(text("1"), limit: 2, keepDays: 30)
        #expect(Set(store.items.map(\.text)) == ["1", "旧收藏"])
        store.add(text("2"), limit: 2, keepDays: 30)
        store.add(text("3"), limit: 2, keepDays: 30)
        #expect(store.items.map(\.text) == ["3", "2", "旧收藏"])
    }

    @Test func 移到最前和删除和清空() {
        let store = makeStore()
        for value in ["a", "b", "c"] { store.add(text(value), limit: 10, keepDays: nil) }
        store.moveToTop(id: store.items[2].id)  // a
        #expect(store.items.map(\.text) == ["a", "c", "b"])
        store.delete(id: store.items[1].id)
        #expect(store.items.map(\.text) == ["a", "b"])
        store.togglePin(id: store.items[1].id)
        store.clearUnpinned()
        #expect(store.items.map(\.text) == ["b"])
    }

    @Test func 按分类和搜索词筛选() {
        let store = makeStore()
        store.add(text("Hello World"), limit: 10, keepDays: nil)
        store.add(text("你好"), limit: 10, keepDays: nil)
        #expect(store.filtered(.all, query: "hello").map(\.text) == ["Hello World"])
        #expect(store.filtered(.image, query: "").isEmpty)
        #expect(store.filtered(.text, query: "").count == 2)
    }

    @Test func 重新打开能读回历史() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("xtools-tests-\(UUID().uuidString)")
        ClipStore(directory: directory).add(text("持久化"), limit: 10, keepDays: nil)
        #expect(ClipStore(directory: directory).items.map(\.text) == ["持久化"])
    }
}

@MainActor
struct ClipCaptureTests {
    func makeBoard() -> NSPasteboard {
        let board = NSPasteboard(name: NSPasteboard.Name("xtools.tests.\(UUID().uuidString)"))
        board.clearContents()
        return board
    }

    func makeStore() -> ClipStore {
        ClipStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("xtools-tests-\(UUID().uuidString)"))
    }

    @Test func 读取文字并保存富文本() throws {
        let board = makeBoard(), store = makeStore()
        let rich = NSAttributedString(string: "粗体", attributes: [.font: NSFont.boldSystemFont(ofSize: 14)])
        let item = NSPasteboardItem()
        item.setString("粗体", forType: .string)
        item.setData(try rich.data(from: NSRange(location: 0, length: rich.length),
                                   documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]), forType: .rtf)
        board.writeObjects([item])
        let clip = try #require(ClipCapture.read(board, store: store, options: .init(), source: nil))
        #expect(clip.kind == .text && clip.text == "粗体")
        #expect(clip.rtfFile != nil)
        // 写回：纯文本时不带 RTF
        let plain = ClipCapture.pasteboardItems(for: clip, store: store, plainText: true)
        #expect(plain.first?.data(forType: .rtf) == nil)
        let full = ClipCapture.pasteboardItems(for: clip, store: store, plainText: false)
        #expect(full.first?.data(forType: .rtf) != nil)
        board.releaseGlobally()
    }

    @Test func 密码管理器的隐藏内容不记录() {
        let board = makeBoard()
        let item = NSPasteboardItem()
        item.setString("p@ssw0rd", forType: .string)
        item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        board.writeObjects([item])
        #expect(ClipCapture.read(board, store: makeStore(), options: .init(), source: nil) == nil)
        board.releaseGlobally()
    }

    @Test func 读取文件() throws {
        let board = makeBoard()
        board.writeObjects([URL(fileURLWithPath: "/tmp/a.txt") as NSURL, URL(fileURLWithPath: "/tmp/b.png") as NSURL])
        let clip = try #require(ClipCapture.read(board, store: makeStore(), options: .init(), source: nil))
        #expect(clip.kind == .files)
        #expect(clip.filePaths == ["/tmp/a.txt", "/tmp/b.png"])
        #expect(ClipCapture.read(board, store: makeStore(), options: .init(recordFiles: false), source: nil) == nil)
        board.releaseGlobally()
    }

    @Test func 读取图片并记下xTools来源() throws {
        let board = makeBoard(), store = makeStore()
        let image = NSImage(size: CGSize(width: 8, height: 4), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }
        let item = NSPasteboardItem()
        item.setData(try #require(image.tiffRepresentation), forType: .tiff)
        item.setString("screenshot", forType: PasteboardService.sourceType)
        board.writeObjects([item])
        let clip = try #require(ClipCapture.read(board, store: store, options: .init(), source: nil))
        #expect(clip.kind == .image)
        #expect(clip.origin == "screenshot")
        #expect(clip.imageWidth ?? 0 > 0)
        #expect(FileManager.default.fileExists(atPath: try #require(store.imageURL(for: clip)).path))
        board.releaseGlobally()
    }

    @Test func 空白文字不记录() {
        let board = makeBoard()
        board.setString("   \n", forType: .string)
        #expect(ClipCapture.read(board, store: makeStore(), options: .init(), source: nil) == nil)
        board.releaseGlobally()
    }

    @Test func PNG截图保存原始数据并保持像素尺寸() throws {
        let board = makeBoard(), store = makeStore()
        defer { board.releaseGlobally() }
        let image = NSImage(size: CGSize(width: 8, height: 4), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let png = try #require(PasteboardService.encodePNG(cg, pixelScale: 2))
        board.setData(png, forType: .png)
        board.setString("1", forType: PasteboardService.shadowInsetType)
        let clip = try #require(ClipCapture.read(board, store: store, options: .init(), source: nil))
        #expect(clip.shadowInset == 1)
        let saved = try Data(contentsOf: #require(store.imageURL(for: clip)))
        #expect(saved == png)
        #expect(clip.imageWidth == cg.width && clip.imageHeight == cg.height)
        // 历史回写剪贴板后，也应保留截图所在屏幕的倍率。
        let restored = ClipCapture.pasteboardItems(for: clip, store: store, plainText: false)
        board.clearContents()
        board.writeObjects(restored)
        #expect(board.string(forType: PasteboardService.shadowInsetType) == "1")
        let restoredImage = try #require(NSImage(pasteboard: board))
        #expect(abs(restoredImage.size.width - CGFloat(cg.width) / 2) < 0.1)
        #expect(ClipCapture.read(board, store: store, options: .init(recordImages: false), source: nil) == nil)
    }

    @Test func PNG损坏时仍能记录TIFF图片() throws {
        let board = makeBoard(), store = makeStore()
        defer { board.releaseGlobally() }
        let image = NSImage(size: CGSize(width: 8, height: 4), flipped: false) { rect in
            NSColor.red.setFill(); rect.fill(); return true
        }
        let item = NSPasteboardItem()
        item.setData(Data("invalid".utf8), forType: .png)
        item.setData(try #require(image.tiffRepresentation), forType: .tiff)
        board.writeObjects([item])
        let clip = try #require(ClipCapture.read(board, store: store, options: .init(), source: nil))
        #expect(clip.kind == .image)
        #expect(clip.imageWidth ?? 0 > 0)
    }
}

struct ClipCardStyleTests {
    func text(_ value: String) -> ClipItem {
        ClipItem(kind: .text, text: value, fingerprint: value)
    }

    @Test func 颜色值卡片铺成该颜色() {
        let purple = ClipCardStyle.color(red: 95.0 / 255, green: 46.0 / 255, blue: 234.0 / 255)
        #expect(ClipCardStyle.detect(text("#5F2EEA")) == purple)
        #expect(ClipCardStyle.detect(text(" ffffff ")) == .color(red: 1, green: 1, blue: 1))
        #expect(ClipCardStyle.detect(text("#5F2EE")) == .plain)
    }

    @Test func 代码用黑底() {
        #expect(ClipCardStyle.detect(text("def hello_world():\n    print(1)")) == .code)
        #expect(ClipCardStyle.detect(text("SELECT * FROM t WHERE id = 1")) == .code)
        #expect(ClipCardStyle.detect(text("你好，这是一段普通文字")) == .plain)
    }

    @Test func 图片和文件() {
        #expect(ClipCardStyle.detect(ClipItem(kind: .image, fingerprint: "i")) == .image)
        #expect(ClipCardStyle.detect(ClipItem(kind: .files, filePaths: ["/a"], fingerprint: "f")) == .plain)
    }
}

/// 面板跟着鼠标出现的位置
@MainActor
struct ClipboardPanelPlacementTests {
    let main = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let external = CGRect(x: 1440, y: 0, width: 2560, height: 1415)

    let size = ClipboardPanel.defaultSize
    let gap = ClipboardPanel.margin

    @Test func 默认在鼠标右下方() {
        let frame = ClipboardPanel.frame(near: CGPoint(x: 300, y: 700), size: size, in: main)
        #expect(frame.minX == 300 + gap)
        #expect(frame.maxY == 700 - gap)
        #expect(frame.size == size)
    }

    @Test func 靠右靠下时翻到鼠标左边和上方() {
        let frame = ClipboardPanel.frame(near: CGPoint(x: 1400, y: 100), size: size, in: main)
        #expect(frame.maxX == 1400 - gap)
        #expect(frame.minY == 100 + gap)
    }

    @Test func 外接屏上也跟着鼠标() {
        let frame = ClipboardPanel.frame(near: CGPoint(x: 2000, y: 1000), size: size, in: external)
        #expect(frame.minX == 2000 + gap)
        #expect(external.contains(frame))
    }

    @Test func 放不下时缩小并放进屏幕() {
        let frame = ClipboardPanel.frame(near: CGPoint(x: 700, y: 400), size: CGSize(width: 500, height: 1400), in: main)
        #expect(main.contains(frame))
        #expect(frame.height == main.height - gap * 2)
    }
}

struct ClipSearchTests {
    @Test func 新查询可中止旧查询且不返回部分结果() {
        let items = (0..<5000).map { ClipItem(kind: .text, text: "hello", fingerprint: String($0)) }
        var scanned = 0
        let result = ClipStore.search(items, filter: .all, query: "hello") {
            scanned += 1
            return scanned == 16
        }
        #expect(result == nil)
        #expect(scanned == 16)
    }

    @Test func 快照搜索保留顺序和分类() {
        let a = ClipItem(kind: .text, text: "Swift", fingerprint: "a")
        let b = ClipItem(kind: .image, sourceName: "Swift Editor", pinned: true, fingerprint: "b")
        let c = ClipItem(kind: .files, filePaths: ["/tmp/main.swift"], fingerprint: "c")
        let items = [a, b, c]
        #expect(ClipStore.search(items, filter: .all, query: "  SWIFT ") == items)
        #expect(ClipStore.search(items, filter: .pinned, query: "swift") == [b])
        #expect(ClipStore.search(items, filter: .files, query: "main") == [c])
        #expect(ClipStore.search(items, filter: .all, query: " ") == items)
    }
}

struct ClipboardSettingsShortcutTests {
    @Test func 默认快捷键() {
        #expect(ClipboardSettings.defaultHotkey.displayName == "F7")
    }
}

@MainActor
struct ClipboardGlassTests {
    @Test func 玻璃栏覆盖滚动区并为首尾记录留出空间() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipStore(directory: directory)
        for i in 1...10 {
            store.add(ClipItem(kind: .text, text: "示例 \(i)", fingerprint: String(i)), limit: 10, keepDays: nil)
        }
        let panel = ClipboardPanel(store: store)
        let root = try #require(panel.contentView)
        let scroll = try #require(root.subviews.compactMap { $0 as? NSScrollView }.first)
        let table = try #require(scroll.documentView as? NSTableView)
        panel.reload()
        for size in [CGSize(width: 320, height: 560), CGSize(width: 460, height: 420)] {
            panel.setContentSize(size)
            root.layoutSubtreeIfNeeded()
            #expect(scroll.frame == root.bounds)
            let bars = root.subviews.filter { $0.frame.width == size.width && $0.frame.height < 100 && !($0 is NSTextField) }
            #expect(bars.count == 2)
            let top = try #require(bars.first { $0.frame.maxY == size.height })
            let bottom = try #require(bars.first { $0.frame.minY == 0 })
            for index in [0, 5, 9, 0] {
                table.scrollRowToVisible(index)
                let rect = table.convert(table.rect(ofRow: index), to: root)
                #expect(rect.minY >= bottom.frame.maxY)
                #expect(rect.maxY <= top.frame.minY)
            }
        }
    }
}

@MainActor
struct ClipboardResizeTests {
    @Test func 拖动右下角期间不收起且松开后保存大小() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let panel = ClipboardPanel(store: ClipStore(directory: directory))
        defer { panel.hide() }
        panel.center()
        panel.alphaValue = 0
        panel.orderFront(nil)
        let root = try #require(panel.contentView)
        let grip = try #require(root.subviews.compactMap { $0 as? ClipboardResizeGrip }.first)
        var saved: [String] = []
        panel.saveSize = { saved.append($0) }
        let original = panel.frame
        let down = CGPoint(x: original.maxX - 16, y: original.minY + 16)
        func mouse(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: point),
                modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
        }
        #expect(root.hitTest(panel.convertPoint(fromScreen: down)) === grip)
        let outside = CGPoint(x: original.minX - 100, y: original.midY)
        panel.dismissIfOutside(CGPoint(x: original.maxX + 2, y: original.midY))
        #expect(panel.isVisible)
        grip.mouseDown(with: try mouse(.leftMouseDown, at: down))
        panel.dismissIfOutside(outside)
        #expect(panel.isVisible)
        let end = CGPoint(x: down.x - 120, y: down.y + 300)
        grip.mouseDragged(with: try mouse(.leftMouseDragged, at: end))
        #expect(panel.frame.size == panel.minSize)
        #expect(panel.frame.minX == original.minX)
        #expect(panel.frame.maxY == original.maxY)
        #expect(grip.frame.maxX == root.bounds.maxX)
        #expect(saved.isEmpty)
        grip.mouseUp(with: try mouse(.leftMouseUp, at: end))
        #expect(saved == [NSStringFromSize(panel.minSize)])
        panel.dismissIfOutside(outside)
        #expect(!panel.isVisible)
    }
}
