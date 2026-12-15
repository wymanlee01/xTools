import Cocoa
import FinderMenuShared
import FinderSync
import UniformTypeIdentifiers

/// 访达扩展：只负责生成右键菜单、把点击转给主程序；拷贝路径在这里直接做完
/// 在沙盒里运行，读写不了任意目录，文件操作都交给主程序
/// 访达会复制菜单项，representedObject 带不过去，子菜单项用 tag 记下标
@objc(FinderExt)
final class FinderExt: FIFinderSync {
    /// 主程序推来的最新配置；为空表示主程序没在运行
    private var config: FinderConfig?
    /// 这次右键是在选中的文件上（true）还是空白处（false）：空白处的命令只用当前目录
    private var onItems = false

    override init() {
        super.init()
        watchVolumes()
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: FinderChannel.config, object: nil, queue: .main) { [weak self] note in
            guard let config = FinderChannel.decode(FinderConfig.self, from: note) else { return }
            self?.config = config.running ? config : nil
        }
        center.addObserver(forName: FinderChannel.ping, object: nil, queue: .main) { _ in Self.sayHello() }
        Self.sayHello()
    }

    /// 报到，主程序收到后推送配置
    private static func sayHello() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        FinderChannel.post(FinderChannel.hello, FinderHello(version: version))
    }

    /// 监听全部磁盘：系统盘 + 外接磁盘，插拔磁盘时更新
    private func watchVolumes() {
        updateDirectories()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.updateDirectories() }
        }
    }

    private func updateDirectories() {
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                            options: [.skipHiddenVolumes]) ?? []
        FIFinderSyncController.default().directoryURLs = Set(volumes + [URL(fileURLWithPath: "/")])
    }

    // MARK: - 菜单

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")
        onItems = menuKind == .contextualMenuForItems
        guard onItems || menuKind == .contextualMenuForContainer else { return menu }

        guard let config else {
            // 主程序没运行：只能拷贝路径，其他功能要先启动主程序
            menu.addItem(item("拷贝路径", "doc.on.clipboard", #selector(copyPath(_:))))
            menu.addItem(item("启动 xTools", "wrench.and.screwdriver", #selector(launchApp(_:))))
            return menu
        }

        if onItems {
            // 选中文件：拷贝路径、剪切、复制到、移动到、用 App 打开；只选中一个文件夹时可加入常用目录
            menu.addItem(item("拷贝路径", "doc.on.clipboard", #selector(copyPath(_:))))
            menu.addItem(item("剪切", "scissors", #selector(cut(_:))))
            menu.addItem(submenu("复制到", "doc.on.doc", entries: config.favorites, action: #selector(copyTo(_:)),
                                 choose: "选择文件夹…"))
            menu.addItem(submenu("移动到", "folder", entries: config.favorites, action: #selector(moveTo(_:)),
                                 choose: "选择文件夹…"))
            if !config.apps.isEmpty {
                menu.addItem(submenu("用 App 打开", "arrow.up.forward.app", entries: config.apps, action: #selector(openWith(_:))))
            }
            let selected = FIFinderSyncController.default().selectedItemURLs() ?? []
            if selected.count == 1, selected[0].hasDirectoryPath {
                menu.addItem(item("添加到常用目录", "star", #selector(addFavorite(_:))))
            }
        } else {
            // 空白处：新建文件、拷贝路径、粘贴、用 App 打开
            if !config.templates.isEmpty {
                menu.addItem(submenu("新建文件", "doc.badge.plus", entries: config.templates, action: #selector(newFile(_:))))
            }
            menu.addItem(item("拷贝路径", "doc.on.clipboard", #selector(copyPath(_:))))
            if config.cutCount > 0, config.cutChangeCount == NSPasteboard.general.changeCount {
                menu.addItem(item("粘贴 \(config.cutCount) 项", "doc.on.clipboard.fill", #selector(paste(_:))))
            }
            if !config.apps.isEmpty {
                menu.addItem(submenu("用 App 打开", "arrow.up.forward.app", entries: config.apps, action: #selector(openWith(_:))))
            }
        }
        return menu
    }

    private func item(_ title: String, _ symbol: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.image = menuIcon(symbol, appearance: NSApp?.effectiveAppearance ?? NSAppearance.currentDrawing())
        return item
    }

    /// 访达跨进程复制菜单时可能丢失模板着色，先按当前外观绘制成 2× 位图。
    private func menuIcon(_ name: String, appearance: NSAppearance) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        bitmap.size = NSSize(width: 16, height: 16)
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let scale = 16 / max(symbol.size.width, symbol.size.height)
        let width = symbol.size.width * scale
        let height = symbol.size.height * scale
        symbol.draw(in: NSRect(x: (16 - width) / 2, y: (16 - height) / 2, width: width, height: height))
        appearance.performAsCurrentDrawingAppearance {
            NSColor.labelColor.setFill()
            NSRect(origin: .zero, size: bitmap.size).fill(using: .sourceIn)
        }
        let image = NSImage(size: bitmap.size)
        image.addRepresentation(bitmap)
        image.isTemplate = false
        return image
    }

    /// 子菜单：每项的 tag 是在 entries 里的下标；choose 不为空时末尾加一项“弹窗选择”（tag = -1）
    private func submenu(_ title: String, _ symbol: String, entries: [FinderMenuEntry], action: Selector,
                         choose: String? = nil) -> NSMenuItem {
        let root = item(title, symbol, action)
        root.action = nil
        let sub = NSMenu(title: title)
        for (index, entry) in entries.enumerated() {
            let child = NSMenuItem(title: entry.title, action: action, keyEquivalent: "")
            child.tag = index
            child.image = icon(for: entry)
            sub.addItem(child)
        }
        if let choose {
            if !entries.isEmpty { sub.addItem(.separator()) }
            let child = NSMenuItem(title: choose, action: action, keyEquivalent: "")
            child.tag = -1
            sub.addItem(child)
        }
        root.submenu = sub
        return root
    }

    private func icon(for entry: FinderMenuEntry) -> NSImage? {
        let image: NSImage
        if let path = entry.iconPath {
            image = NSWorkspace.shared.icon(forFile: path)
        } else if let type = entry.iconType {
            image = NSWorkspace.shared.icon(for: UTType(filenameExtension: type) ?? .data)
        } else {
            return nil
        }
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    // MARK: - 动作

    @objc private func copyPath(_ sender: NSMenuItem) {
        guard let text = FinderPaths.copyText(selected: selectedItems(),
                                              target: FIFinderSyncController.default().targetedURL()) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func newFile(_ sender: NSMenuItem) { send(.newFile, arg: entry(config?.templates, sender.tag)?.id) }
    @objc private func cut(_ sender: NSMenuItem) { send(.cut) }
    @objc private func paste(_ sender: NSMenuItem) { send(.paste) }
    @objc private func copyTo(_ sender: NSMenuItem) { send(.copyTo, arg: entry(config?.favorites, sender.tag)?.id) }
    @objc private func moveTo(_ sender: NSMenuItem) { send(.moveTo, arg: entry(config?.favorites, sender.tag)?.id) }
    @objc private func openWith(_ sender: NSMenuItem) { send(.openWith, arg: entry(config?.apps, sender.tag)?.id) }
    @objc private func addFavorite(_ sender: NSMenuItem) { send(.addFavorite) }

    private func entry(_ entries: [FinderMenuEntry]?, _ index: Int) -> FinderMenuEntry? {
        guard let entries, entries.indices.contains(index) else { return nil }
        return entries[index]
    }

    /// 带上选中项和当前目录，转给主程序执行
    private func send(_ action: FinderCommand.Action, arg: String? = nil) {
        let command = FinderCommand(action: action, items: selectedItems().map(\.path),
                                    directory: FIFinderSyncController.default().targetedURL()?.path, arg: arg)
        FinderChannel.post(FinderChannel.command, command)
    }

    /// 选中的文件；在空白处右键时不算
    private func selectedItems() -> [URL] {
        onItems ? FIFinderSyncController.default().selectedItemURLs() ?? [] : []
    }

    /// 打开所在的 xTools.app（扩展在 xTools.app/Contents/PlugIns/ 下）
    @objc private func launchApp(_ sender: NSMenuItem) {
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
}
