import AppKit
import Testing
import ToolboxCore
@testable import FeatureOCR

@MainActor
struct OCRWindowTests {
    @Test func 选中文字或识别中按Esc关闭窗口且不拷贝() throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("原内容", forType: .string)
        let controller = OCRWindowController(pasteboard: PasteboardService(pasteboard: board))
        let window = try #require(controller.window)
        window.alphaValue = 0
        defer { controller.close() }
        let scroll = try #require(window.contentView?.subviews.compactMap { $0 as? NSScrollView }.first)
        let editor = try #require(scroll.documentView as? NSTextView)
        var closes = 0
        controller.onClose = { closes += 1 }
        func escape() throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
            window.sendEvent(event)
            #expect(!window.isVisible)
            #expect(board.string(forType: .string) == "原内容")
        }
        controller.show("识别结果")
        #expect(window.makeFirstResponder(editor))
        editor.setSelectedRange(NSRange(location: 1, length: 2))
        try escape()
        #expect(closes == 1)
        controller.showLoading()
        #expect(window.isVisible)
        try escape()
        #expect(closes == 2)
    }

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
