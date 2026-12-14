import AppKit
import ApplicationServices
import ToolboxCore

/// 粘贴板模块：记录剪贴板历史；快捷键打开面板，选中后粘贴到当前应用
@MainActor
public final class ClipboardModule: ToolModule {
    public let id = "clipboard"
    public let title = "粘贴板"
    /// 自动粘贴要模拟 ⌘V，需要辅助功能权限（不授权也能用，只是要手动按 ⌘V）
    public let requiredPermissions: [Permission] = [.accessibility]

    private var context: ToolContext?
    private var settings: ClipboardSettings?
    private var store: ClipStore?
    private var panel: ClipboardPanel?

    private let captureQueue = DispatchQueue(label: "xTools.clipboard.capture", qos: .utility)
    private var retentionTimer: Timer?
    private var running = false
    private var showWhenLoaded = false
    private var lifecycle = UUID()
    private var captureGeneration = UUID()
    private var pasteGeneration = UUID()
    private let pasteQueue = DispatchQueue(label: "xTools.clipboard.paste", qos: .userInitiated)

    public init() {}

    public func menuItems() -> [NSMenuItem] {
        let item = NSMenuItem(title: "粘贴板", action: #selector(togglePanel), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: nil)
        item.setHotkey(settings?.hotkey)
        return [item]
    }

    public func start(context: ToolContext) {
        self.context = context
        settings = ClipboardSettings(store: context.settings.scoped(id))
        running = true
        let session = UUID()
        lifecycle = session
        // 加载和采集共用串行队列，确保新记录在索引加载之后再合并。
        captureQueue.async { [weak self] in
            let loaded = ClipStore(directory: ClipStore.defaultDirectory, asynchronousWrites: true)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.lifecycle == session else { return }
                self.store = loaded
                loaded.onWriteError = { error in
                    NSLog("[clipboard] 保存失败：\(error)")
                    HUD.show("粘贴板历史保存失败，请检查磁盘空间与目录权限")
                }
                self.maintainHistory()
                if self.showWhenLoaded {
                    self.showWhenLoaded = false
                    self.togglePanel()
                }
            }
        }
        retentionTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.maintainHistory() }
        }
        context.pasteboard.onChange { [weak self] board in self?.record(board) }
        registerHotkey()
    }

    public func stop() {
        running = false
        lifecycle = UUID()
        showWhenLoaded = false
        pasteGeneration = UUID()
        captureGeneration = UUID()
        retentionTimer?.invalidate()
        retentionTimer = nil
        captureQueue.sync {}
        store?.flush()
        context?.hotkeys.unregisterAll(owner: id)
        panel?.hide()
        panel = nil
        store = nil
    }

    public func reloadSettings() {
        maintainHistory()
        registerHotkey()
    }

    public func settingsPages() -> [SettingsPageInfo] {
        guard let settings else { return [] }
        return [ClipboardSettingsPage.make(settings: settings, onHotkeyChange: { [weak self] in self?.registerHotkey() },
                                           onClear: { [weak self] in self?.confirmClear() },
                                           onRetentionChange: { [weak self] in self?.maintainHistory() })]
    }

    private func registerHotkey() {
        guard let context else { return }
        context.hotkeys.unregisterAll(owner: id)
        guard let hotkey = settings?.hotkey else { return }
        do {
            try context.hotkeys.register(hotkey, owner: id) { [weak self] in self?.togglePanel() }
        } catch {
            NSLog("[clipboard] 快捷键注册失败：\(error)")
                HUD.show("快捷键 \(hotkey.displayName) 未启用：\(error.localizedDescription)")
        }
    }

    // MARK: - 记录

    private func record(_ board: NSPasteboard) {
        guard running, let settings else { return }
        // 从历史里粘贴时我们自己写的剪贴板，不重复记录
        if board.string(forType: PasteboardService.sourceType) == id { return }
        let source = NSWorkspace.shared.frontmostApplication
        if let bundleID = source?.bundleIdentifier, settings.ignoredApps.contains(bundleID) { return }
        let options = ClipCapture.Options(recordImages: settings.recordImages, recordFiles: settings.recordFiles)
        guard let snapshot = ClipCapture.snapshot(board, options: options, source: source) else { return }
        let generation = captureGeneration
        let directories = ClipStore.Directories(root: ClipStore.defaultDirectory)
        captureQueue.async { [weak self] in
            let item = autoreleasepool { ClipCapture.materialize(snapshot, directories: directories) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.captureGeneration == generation, let settings = self.settings, let store = self.store else {
                    if let item { DispatchQueue.global(qos: .utility).async { ClipCapture.discard(item, directories: directories) } }
                    return
                }
                guard let item else { HUD.show("未能保存这条粘贴板记录，请检查磁盘空间"); return }
                if (snapshot.kind == .image && !settings.recordImages) || (snapshot.kind == .files && !settings.recordFiles) ||
                    snapshot.sourceID.map({ settings.ignoredApps.contains($0) }) == true {
                    self.captureQueue.async { ClipCapture.discard(item, directories: directories) }
                    return
                }
                store.add(item, limit: settings.limit, keepDays: settings.keepDays == 0 ? nil : settings.keepDays)
                if self.panel?.isVisible == true { self.panel?.reload() }
            }
        }
    }

    private func maintainHistory() {
        guard let settings, let store else { return }
        store.trim(limit: settings.limit, keepDays: settings.keepDays == 0 ? nil : settings.keepDays)
        if panel?.isVisible == true { panel?.reload() }
    }

    // MARK: - 面板

    @objc private func togglePanel() {
        guard running else { return }
        guard let store else { showWhenLoaded.toggle(); return }
        if panel?.isVisible == true { panel?.hide(); return }
        if panel == nil {
            let panel = ClipboardPanel(store: store)
            panel.onPaste = { [weak self] item, plain in self?.paste(item, plainText: plain) }
            panel.onCopy = { [weak self] item in
                self?.panel?.hide()
                self?.copy(item, plainText: false) { copied in if copied { HUD.show("已拷贝") } }
            }
            panel.onTogglePin = { [weak self] item in self?.store?.togglePin(id: item.id); self?.panel?.reload() }
            panel.onDelete = { [weak self] item in self?.store?.delete(id: item.id); self?.panel?.reload() }
            panel.onPinToScreen = { [weak self] item in self?.pinToScreen(item) }
            panel.onClearAll = { [weak self] in self?.confirmClear() }
            panel.onOpenSettings = { [weak self] in
                guard let self else { return }
                NotificationCenter.default.post(name: .xToolsOpenSettings, object: self)
            }
            // 调整后的大小存在设置里，下次按这个大小弹出
            panel.savedSize = { [weak self] in
                let value = self?.settings?.store.string("panelSize", default: "") ?? ""
                return value.isEmpty ? nil : value
            }
            panel.saveSize = { [weak self] value in self?.settings?.store.set(value, for: "panelSize") }
            self.panel = panel
        }
        panel?.show()
    }

    /// 写回剪贴板（打上本模块的来源标记，避免被重复记录），并移到历史最前面
    private func copy(_ item: ClipItem, plainText: Bool, completion: @escaping (Bool) -> Void) {
        guard let store, let pasteboard = context?.pasteboard else { completion(false); return }
        let generation = UUID()
        pasteGeneration = generation
        let request = pasteboard.beginWrite()
        let directories = store.directories
        if item.kind == .image { HUD.show("正在准备图片…") }
        pasteQueue.async { [weak self] in
            let payloads = autoreleasepool { ClipCapture.prepare(item, directories: directories, plainText: plainText) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running, self.pasteGeneration == generation else { completion(false); return }
                guard pasteboard.isCurrent(request) else {
                    HUD.show("剪贴板已有新内容，已取消本次粘贴")
                    completion(false)
                    return
                }
                guard !payloads.isEmpty else {
                    HUD.show("记录附件不存在，无法拷贝")
                    completion(false)
                    return
                }
                guard pasteboard.write(ClipCapture.pasteboardItems(payloads), source: self.id) else {
                    HUD.show("写入剪贴板失败")
                    completion(false)
                    return
                }
                self.store?.moveToTop(id: item.id)
                completion(true)
            }
        }
    }

    /// 后台读取完成后确认前台应用没有变化，再模拟粘贴，避免写进其他窗口。
    private func paste(_ item: ClipItem, plainText: Bool) {
        guard let settings else { return }
        let targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let autoPaste = settings.autoPaste
        panel?.hide()
        copy(item, plainText: plainText || settings.plainTextByDefault) { [weak self] copied in
            guard copied else { return }
            guard autoPaste, NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID else {
                HUD.show("已拷贝，按 ⌘V 粘贴")
                return
            }
            guard targetPID == ProcessInfo.processInfo.processIdentifier || AXIsProcessTrusted() else {
                HUD.show("已拷贝。开启“辅助功能”权限后可自动粘贴")
                self?.context?.permissions.request(.accessibility)
                return
            }
            guard let self, let board = self.context?.pasteboard else { return }
            let revision = board.changeCount
            let generation = self.pasteGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard self?.pasteGeneration == generation, board.changeCount == revision else { return }
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID else {
                    HUD.show("已拷贝，按 ⌘V 粘贴")
                    return
                }
                Self.sendCommandV()
            }
        }
    }

    /// 模拟按下 ⌘V
    private static func sendCommandV() {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            return
        }
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9
        for keyDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: keyDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    /// 图片贴到屏幕（通过底座的 PinService，不 import 贴图模块）
    private func pinToScreen(_ item: ClipItem) {
        guard let url = store?.imageURL(for: item), let image = NSImage(contentsOf: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        panel?.hide()
        // 按图片保存的显示尺寸还原，不能用当前屏幕倍率代替截图所在屏幕倍率。
        let scale = image.size.width > 0 ? CGFloat(cg.width) / image.size.width : 1
        let content = PasteboardService.pinContent(cg, shadowInset: item.shadowInset)
        context?.services.resolve(PinService.self)?.pin(image: content, frame: nil, scale: scale)
    }

    private func confirmClear() {
        guard store != nil else { HUD.show("正在加载粘贴板历史"); return }
        let alert = NSAlert()
        alert.messageText = "清空粘贴板历史？"
        alert.informativeText = "收藏的记录会保留。"
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        captureGeneration = UUID()
        store?.clearUnpinned()
        panel?.reload()
    }
}

