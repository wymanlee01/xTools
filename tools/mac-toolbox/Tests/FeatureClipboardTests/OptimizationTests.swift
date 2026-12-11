import AppKit
import Testing
import ToolboxCore
@testable import FeatureClipboard

struct ClipPersistenceRegressionTests {
    func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("xtools-regression-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    func text(_ value: String, rtf: String? = nil, date: Date = Date(), pinned: Bool = false) -> ClipItem {
        ClipItem(kind: .text, text: value, rtfFile: rtf, date: date, pinned: pinned,
                 fingerprint: ClipItem.fingerprint(kind: .text, data: Data(value.utf8)))
    }
    @Test func 重复文字采用最新富文本并清理旧附件() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipStore(directory: directory)
        try Data("old-format".utf8).write(to: store.rtfDirectory.appendingPathComponent("old.rtf"))
        try Data("new-format".utf8).write(to: store.rtfDirectory.appendingPathComponent("new.rtf"))
        store.add(text("same", rtf: "old.rtf", pinned: true), limit: 100, keepDays: nil)
        store.add(text("same", rtf: "new.rtf"), limit: 100, keepDays: nil)
        #expect(store.items.count == 1)
        #expect(store.items[0].rtfFile == "new.rtf")
        #expect(store.items[0].pinned)
        #expect(!FileManager.default.fileExists(atPath: store.rtfDirectory.appendingPathComponent("old.rtf").path))
        #expect(try Data(contentsOf: store.rtfDirectory.appendingPathComponent("new.rtf")) == Data("new-format".utf8))
        store.add(text("same"), limit: 100, keepDays: nil)
        #expect(store.items[0].rtfFile == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.rtfDirectory.path).isEmpty)
    }
    @Test func 启动清理无需新增记录且持久化结果() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = ClipStore(directory: directory)
        let old = Date().addingTimeInterval(-40 * 86400)
        first.add(text("expired", date: old), limit: 100, keepDays: nil)
        first.add(text("favorite", date: old, pinned: true), limit: 100, keepDays: nil)
        let reopened = ClipStore(directory: directory)
        reopened.trim(limit: 100, keepDays: 30)
        #expect(reopened.items.map(\.text) == ["favorite"])
        #expect(ClipStore(directory: directory).items.map(\.text) == ["favorite"])
    }
    @Test func 异步写入按顺序完成且退出刷新保留最终结果() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipStore(directory: directory, asynchronousWrites: true)
        for i in 0..<100 { store.add(text("value-\(i)"), limit: 10, keepDays: nil) }
        store.togglePin(id: store.items[0].id)
        store.clearUnpinned()
        store.flush()
        let reopened = ClipStore(directory: directory)
        #expect(reopened.items.count == 1)
        #expect(reopened.items[0].text == "value-99")
        #expect(reopened.items[0].pinned)
    }
}

@MainActor
struct ClipSnapshotRegressionTests {
    @Test func 后台处理使用复制时的快照且缩略图限制像素() throws {
        let board = NSPasteboard(name: .init("xtools.snapshot.\(UUID())"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("xtools-snapshot-\(UUID())")
        defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: directory) }
        let store = ClipStore(directory: directory)
        board.setString("first", forType: .string)
        let snapshot = try #require(ClipCapture.snapshot(board, options: .init(), source: nil))
        board.clearContents()
        board.setString("second", forType: .string)
        #expect(ClipCapture.materialize(snapshot, directories: store.directories)?.text == "first")
        let image = NSImage(size: NSSize(width: 1600, height: 800), flipped: false) { rect in
            NSColor.blue.setFill(); rect.fill(); return true
        }
        let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let url = directory.appendingPathComponent("large.png")
        try #require(PasteboardService.encodePNG(cg)).write(to: url)
        let thumbnail = try #require(ClipThumbnailLoader.thumbnail(url, maxPixels: 200))
        #expect(thumbnail.width == 200)
        #expect(thumbnail.height == 100)
    }
}
