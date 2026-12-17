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
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "xTools 设置"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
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
        let sidebar = NSVisualEffectView(frame: CGRect(x: 0, y: 0, width: 176, height: 640))
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        root.addSubview(sidebar)
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 176, height: 586))
        scroll.drawsBackground = false
        let column = NSTableColumn(identifier: .init("page"))
        column.width = 168
        table.addTableColumn(column)
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = 38
        table.style = .sourceList
        table.dataSource = self
        table.delegate = self
        scroll.documentView = table
        sidebar.addSubview(scroll)
        root.addSubview(content)
    }
    func numberOfRows(in tableView: NSTableView) -> Int { pages.count }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let icon = NSImageView(image: NSImage(systemSymbolName: pages[row].symbol, accessibilityDescription: nil) ?? NSImage())
        icon.frame = CGRect(x: 10, y: 9, width: 18, height: 18)
        icon.contentTintColor = .controlAccentColor
        let label = NSTextField(labelWithString: pages[row].title)
        label.font = .systemFont(ofSize: 13)
        label.frame = CGRect(x: 38, y: 10, width: 122, height: 18)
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
    }
}
