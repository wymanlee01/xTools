import AppKit
import Testing
import ToolboxCore
@testable import FeatureOCR

@MainActor
struct OCRWindowTests {
    @Test func 缩放窗口后仍可拷贝编辑过的文字() throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = OCRWindowController(pasteboard: PasteboardService(pasteboard: board))
        let window = try #require(controller.window)
        let root = try #require(window.contentView)
        let scroll = try #require(root.subviews.compactMap { $0 as? NSScrollView }.first)
        let editor = try #require(scroll.documentView as? NSTextView)
        let buttons = root.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }.sorted { $0.frame.minX < $1.frame.minX }
        try #require(buttons.map(\.title) == ["拷贝", "拷贝后退出"])
        for size in [root.bounds.size, window.contentMinSize] {
            window.setContentSize(size)
            root.layoutSubtreeIfNeeded()
            #expect(buttons[0].frame.maxX <= buttons[1].frame.minX)
            for button in buttons {
                #expect(root.bounds.contains(button.frame))
                #expect(button.frame.maxY <= scroll.frame.minY)
            }
        }
        for button in buttons {
            editor.string = "编辑后的文字 " + button.title
            controller.showStatus("识别完成")
            button.performClick(nil)
            #expect(board.string(forType: .string) == editor.string)
        }
    }
}
