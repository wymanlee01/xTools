import AppKit
import ToolboxCore

/// 固定侧栏与可滚动表单；所有页面使用相同的间距、行高和控件对齐。
@MainActor
final class SettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let pages: [SettingsPageInfo]
    private var moduleRows: [String: Int] = [:]
    private let table = NSTableView()
    private let content = NSView(frame: CGRect(x: 176, y: 0, width: 644, height: 640))

    init(general: SettingsPageInfo, modules: [ToolModule]) {
        var pages = [general]
        for module in modules {
            let entries = module.settingsPages()
            guard !entries.isEmpty else { continue }
            moduleRows[module.id] = pages.count
            pages.append(contentsOf: entries)
        }
        self.pages = pages
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 820, height: 640),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "xTools 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentMinSize = CGSize(width: 680, height: 500)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildLayout()
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(moduleID: String?) {
        let row = moduleID.flatMap { moduleRows[$0] } ?? max(0, table.selectedRow)
        if table.selectedRow != row {
            table.selectRowIndexes([row], byExtendingSelection: false)
        } else if row == 0, window?.isVisible == false {
            // 关闭后重开通用页也要刷新版本和权限状态。
            displayPage(row)
        }
        table.scrollRowToVisible(row)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildLayout() {
        guard let root = window?.contentView else { return }
        let sidebar = NSVisualEffectView(frame: CGRect(x: 0, y: 0, width: 184, height: root.bounds.height))
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.autoresizingMask = [.height]
        root.addSubview(sidebar)
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 8, width: 184, height: root.bounds.height - 54))
        scroll.drawsBackground = false
        scroll.autoresizingMask = [.width, .height]
        let column = NSTableColumn(identifier: .init("page"))
        column.width = 172
        table.addTableColumn(column)
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = 36
        table.style = .sourceList
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        sidebar.addSubview(scroll)
        content.frame = CGRect(x: 184, y: 0, width: root.bounds.width - 184, height: root.bounds.height)
        content.autoresizingMask = [.width, .height]
        root.addSubview(content)
    }
    func numberOfRows(in tableView: NSTableView) -> Int { pages.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let icon = NSImageView(image: NSImage(systemSymbolName: pages[row].symbol, accessibilityDescription: nil) ?? NSImage())
        icon.frame = CGRect(x: 10, y: 9, width: 18, height: 18)
        icon.contentTintColor = .controlAccentColor
        let label = NSTextField(labelWithString: pages[row].title)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.frame = CGRect(x: 36, y: 9, width: 128, height: 18)
        cell.addSubview(icon)
        cell.addSubview(label)
        return cell
    }
    func tableViewSelectionDidChange(_ notification: Notification) {
        displayPage(table.selectedRow)
    }

    private func displayPage(_ row: Int) {
        guard pages.indices.contains(row) else { return }
        content.subviews.forEach { $0.removeFromSuperview() }
        let page = pages[row].makeView()
        page.frame = content.bounds
        page.autoresizingMask = [.width, .height]
        content.addSubview(page)
        if !DesignTokens.reduceMotion {
            page.alphaValue = 0
            Motion.animate(duration: DesignTokens.quickDuration) {
                page.animator().alphaValue = 1
            }
        }
    }
}
