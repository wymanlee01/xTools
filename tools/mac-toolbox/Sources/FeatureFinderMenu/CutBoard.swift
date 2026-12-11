import AppKit
import ToolboxCore

/// 剪切状态：剪切时把文件写进剪贴板（和 ⌘C 一样），记下当时剪贴板的 changeCount
/// 剪贴板又复制了别的东西，或者文件已经不在原处了，剪切就失效
@MainActor
final class CutBoard {
    private(set) var items: [URL] = []
    private(set) var changeCount: Int?

    func cut(_ urls: [URL], pasteboard: PasteboardService) {
        let entries = urls.map { url -> NSPasteboardItem in
            let entry = NSPasteboardItem()
            entry.setString(url.absoluteString, forType: .fileURL)
            return entry
        }
        pasteboard.write(entries, source: "finder")
        items = urls
        changeCount = NSPasteboard.general.changeCount
    }

    /// 还能粘贴的项
    func pending() -> [URL] {
        Self.pending(items: items, cutChangeCount: changeCount, currentChangeCount: NSPasteboard.general.changeCount) {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }

    func clear() {
        items = []
        changeCount = nil
    }

    /// 剪贴板没被换过、文件还在原处的项
    nonisolated static func pending(items: [URL], cutChangeCount: Int?, currentChangeCount: Int,
                                    exists: (URL) -> Bool) -> [URL] {
        guard cutChangeCount == currentChangeCount else { return [] }
        return items.filter(exists)
    }
}
