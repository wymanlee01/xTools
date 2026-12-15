import AppKit
import FinderMenuShared
import ToolboxCore

/// 右键菜单模块：和访达扩展握手、推送菜单配置，执行扩展转来的命令（新建文件、剪切粘贴、复制移动、用 App 打开）
/// 扩展在沙盒里读写不了任意目录，文件操作都在这里做
@MainActor
public final class FinderMenuModule: ToolModule {
    public let id = "finder"
    public let title = "右键菜单"
    public let requiredPermissions: [Permission] = []

    private var context: ToolContext?
    private var settings: FinderMenuSettings?
    private let cutBoard = CutBoard()
    private var observers: [NSObjectProtocol] = []
    /// 监听自定义模板目录，有文件增删就更新菜单
    private let creationQueue = DispatchQueue(label: "xTools.finder.create", qos: .userInitiated)
    private var templateWatcher: DispatchSourceFileSystemObject?
    /// 这次运行是否已经重启过扩展，避免反复重启
    private var restarted = false
    private let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    public init() {}

    public func menuItems() -> [NSMenuItem] {
        guard !FinderExtensionStatus.isEnabled else { return [] }
        let item = NSMenuItem(title: "开启访达右键功能…", action: #selector(openExtensionSettings), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        return [item]
    }

    @objc private func openExtensionSettings() {
        FinderExtensionStatus.openManagement()
    }

    private func showExtensionGuideIfNeeded() {
        guard settings?.shouldShowExtensionGuide(enabled: FinderExtensionStatus.isEnabled) == true else { return }
        let alert = NSAlert()
        alert.messageText = "开启访达右键功能"
        alert.informativeText = "开启后，在文件夹空白处右键即可新建 TXT、Word、Excel 文件，也可以剪切文件、拷贝路径。\n\n请在系统设置的「访达」扩展中开启 xTools。"
        alert.addButton(withTitle: "前往开启")
        alert.addButton(withTitle: "暂不开启").keyEquivalent = "\u{1b}"
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { openExtensionSettings() }
    }

    public func start(context: ToolContext) {
        self.context = context
        settings = FinderMenuSettings(store: context.settings.scoped(id))
        let center = DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName: FinderChannel.hello, object: nil, queue: .main) { [weak self] note in
            guard let hello = FinderChannel.decode(FinderHello.self, from: note) else { return }
            MainActor.assumeIsolated { self?.handle(hello) }
        })
        observers.append(center.addObserver(forName: FinderChannel.command, object: nil, queue: .main) { [weak self] note in
            guard let command = FinderChannel.decode(FinderCommand.self, from: note) else { return }
            MainActor.assumeIsolated { self?.handle(command) }
        })
        watchTemplateFolder()
        // 登记扩展要几百毫秒，放到后台；登记完让已在运行的扩展报到
        DispatchQueue.global().async { [weak self] in
            FinderExtensionStatus.register()
            FinderChannel.post(FinderChannel.ping)
            DispatchQueue.main.async { [weak self] in self?.showExtensionGuideIfNeeded() }
        }
    }

    public func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        observers = []
        settings = nil
        templateWatcher?.cancel()
        templateWatcher = nil
        FinderChannel.post(FinderChannel.config, FinderConfig(version: appVersion, running: false))
    }

    public func reloadSettings() {
        pushConfig()
    }

    public func settingsPages() -> [SettingsPageInfo] {
        guard let settings else { return [] }
        let onChange: () -> Void = { [weak self] in self?.pushConfig() }
        return [FinderMenuSettingsPage.make(settings: settings, onChange: onChange)]
    }

    // MARK: - 和扩展握手

    /// 扩展报到：推送配置；扩展进程还是旧版本时重启它
    private func handle(_ hello: FinderHello) {
        NotificationCenter.default.post(name: FinderExtensionStatus.didConnect, object: nil)
        pushConfig()
        guard FinderExtensionStatus.needsRestart(extensionVersion: hello.version, appVersion: appVersion,
                                                 restartedAlready: restarted) else { return }
        restarted = true
        NSLog("[finder] 扩展版本 \(hello.version) 和主程序 \(appVersion) 不一致，重启扩展")
        DispatchQueue.global().async { FinderExtensionStatus.restart() }
    }

    /// 把菜单要用的模板、App、常用目录、剪切状态推给扩展
    func pushConfig() {
        guard let settings else { return }
        let templates = currentTemplates().map { FinderMenuEntry(id: $0.id, title: $0.title, iconType: $0.ext) }
        let apps = currentApps().map { FinderMenuEntry(id: $0.id, title: $0.name, iconPath: $0.url.path) }
        let favorites = settings.favorites.map {
            FinderMenuEntry(id: $0, title: FileManager.default.displayName(atPath: $0), iconPath: $0)
        }
        let pending = cutBoard.pending()
        let config = FinderConfig(version: appVersion, running: true, templates: templates, apps: apps, favorites: favorites,
                                  cutChangeCount: pending.isEmpty ? nil : cutBoard.changeCount, cutCount: pending.count)
        FinderChannel.post(FinderChannel.config, config)
    }

    /// 启用的内置模板 + 模板目录里的文件
    private func currentTemplates() -> [FinderTemplate] {
        let disabled = settings?.disabledTemplates ?? []
        return FinderTemplates.builtins.filter { !disabled.contains($0.id) } + FinderTemplates.custom()
    }

    private func currentApps() -> [OpenWithApp] {
        let disabled = settings?.disabledApps ?? []
        return OpenWithApps.available(custom: settings?.customApps ?? []).filter { !disabled.contains($0.id) }
    }

    /// 模板目录有文件增删时重新推送配置
    private func watchTemplateFolder() {
        let folder = FinderTemplates.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.pushConfig() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        templateWatcher = source
    }

    // MARK: - 执行命令

    private func handle(_ command: FinderCommand) {
        let items = command.items.map { URL(fileURLWithPath: $0) }
        let directory = command.directory.map { URL(fileURLWithPath: $0, isDirectory: true) }
        switch command.action {
        case .newFile:
            guard let directory, let template = currentTemplates().first(where: { $0.id == command.arg }) else { return }
            newFile(template, in: directory)
        case .cut:
            guard !items.isEmpty, let context else { return }
            cutBoard.cut(items, pasteboard: context.pasteboard)
            pushConfig()
            HUD.show("已剪切 \(items.count) 项，到目标位置右键「粘贴」")
        case .paste:
            let pending = cutBoard.pending()
            guard let directory, !pending.isEmpty else { HUD.show("没有可以粘贴的剪切项"); return }
            transfer(pending, to: directory, move: true) { [weak self] in
                self?.cutBoard.clear()
                self?.pushConfig()
            }
        case .copyTo, .moveTo:
            let move = command.action == .moveTo
            guard !items.isEmpty, let target = command.arg.map({ URL(fileURLWithPath: $0, isDirectory: true) })
                    ?? chooseFolder(prompt: move ? "移动到这里" : "复制到这里") else { return }
            transfer(items, to: target, move: move)
        case .openWith:
            guard let app = currentApps().first(where: { $0.id == command.arg }),
                  let target = FileOps.directoryToOpen(selected: items, current: directory, isDirectory: FileOps.isDirectory)
            else { return }
            OpenWithApps.open(target, with: app)
        case .addFavorite:
            guard let settings, let folder = items.first, FileOps.isDirectory(folder) else { return }
            let name = FileManager.default.displayName(atPath: folder.path)
            guard !settings.favorites.contains(folder.path) else { HUD.show("「\(name)」已经在常用目录里了"); return }
            settings.set(favorites: settings.favorites + [folder.path])
            pushConfig()
            HUD.show("已把「\(name)」加入常用目录")
        }
    }

    /// 新建文件，在访达里选中它（按回车即可改名）；设置了自动打开就直接打开
    private func newFile(_ template: FinderTemplate, in directory: URL) {
        let autoOpen = settings?.autoOpenNewFile == true
        creationQueue.async {
            let result = Result { try FinderTemplates.create(template, in: directory) }
            DispatchQueue.main.async {
                switch result {
                case .success(let file):
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                    if autoOpen { NSWorkspace.shared.open(file) }
                case .failure(let error):
                    HUD.show("新建失败：\(error.localizedDescription)")
                }
            }
        }
    }

    /// 后台复制 / 移动，完成后提示结果
    private func transfer(_ items: [URL], to directory: URL, move: Bool, completion: (() -> Void)? = nil) {
        let verb = move ? "移动" : "复制"
        let name = FileManager.default.displayName(atPath: directory.path)
        DispatchQueue.global().async {
            let result = FileOps.transfer(items, to: directory, move: move)
            Task { @MainActor in
                if let error = result.errors.first {
                    HUD.show("\(result.errors.count) 项\(verb)失败：\(error)")
                } else if result.done.isEmpty {
                    HUD.show("已经在「\(name)」里了")
                } else {
                    HUD.show("已\(verb) \(result.done.count) 项到「\(name)」")
                }
                completion?()
            }
        }
    }

    /// 弹窗选择目标文件夹；取消返回 nil
    private func chooseFolder(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        // 菜单栏应用默认不在前台，先激活，弹窗才会出现在最前面
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
