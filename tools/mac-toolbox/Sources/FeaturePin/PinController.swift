import AppKit
import UniformTypeIdentifiers
import ToolboxCore

/// 一张贴图：窗口 + 视图 + 状态（缩放比例、透明度、阴影），处理右键菜单和快捷键
@MainActor
final class PinController: NSObject {
    private(set) var image: CGImage
    /// 图片像素 / 点
    private let pixelScale: CGFloat
    /// 当前缩放比例（%），100 表示原始大小
    private var scale = 100
    private var opacity: CGFloat = 1
    /// 阴影一起切换
    private var shadowEnabled = true
    let window: PinWindow
    private let view: PinView
    private weak var manager: PinManager?

    var showsControls: Bool { manager?.settings.showsControls ?? true }
    var doubleClickCloses: Bool { manager?.settings.doubleClickClose ?? true }

    /// 图片原始大小（点），不含固定的阴影留边
    private var baseSize: CGSize { Self.displaySize(image, scale: pixelScale) }

    private static func displaySize(_ image: CGImage, scale: CGFloat) -> CGSize {
        CGSize(width: CGFloat(image.width) / scale,
               height: CGFloat(image.height) / scale)
    }

    init(image: CGImage, frame: CGRect?, pixelScale: CGFloat, manager: PinManager) {
        self.image = image
        self.pixelScale = pixelScale
        self.manager = manager
        let size = Self.displaySize(image, scale: pixelScale)

        // 截图贴回原位：窗口比选区四周大一圈留边；否则放在鼠标所在屏幕中央，太大先缩小到屏幕 90% 以内
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        if frame == nil { scale = PinRules.initialScale(imageSize: size, screenSize: visible.size) }
        let shown = CGSize(width: size.width * CGFloat(scale) / 100, height: size.height * CGFloat(scale) / 100)
        let contentFrame = frame
            ?? CGRect(x: visible.midX - shown.width / 2, y: visible.midY - shown.height / 2,
                      width: shown.width, height: shown.height)

        let windowFrame = PinRules.windowFrame(forContent: contentFrame)
        window = PinWindow(frame: windowFrame, allSpaces: !manager.settings.pinnedToOneSpace)
        view = PinView(frame: CGRect(origin: .zero, size: windowFrame.size), image: image, pixelScale: pixelScale)
        super.init()
        view.controller = self
        refreshDecoration()
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        opacity = manager.settings.defaultOpacity
        view.setOpacity(opacity)

        // 选中（成为当前窗口）时蓝色光晕，失去焦点时变回灰色阴影
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyStateChanged), name: name, object: window)
        }
    }

    @objc private func keyStateChanged() {
        refreshDecoration()
    }

    /// 按当前状态重画显示图：选中蓝色光晕、未选中灰色阴影、关闭阴影则不画
    private func refreshDecoration() {
        let shadow = shadowEnabled ? (window.isKeyWindow ? PinRules.activeShadow : PinRules.inactiveShadow) : nil
        view.setDecoration(radius: manager?.settings.cornerRadius ?? 0, shadow: shadow)
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
    }

    func close() {
        NotificationCenter.default.removeObserver(self)
        window.orderOut(nil)
        manager?.remove(self)
    }

    // MARK: - 缩放、透明度、变换

    /// 以 anchor（视图内的点）为中心缩放
    func zoom(byPercent delta: Int, anchor: CGPoint) {
        setScale(scale + delta, anchor: anchor)
    }

    func setScale(_ newValue: Int, anchor: CGPoint? = nil) {
        let target = PinRules.clampScale(newValue, baseSize: baseSize)
        guard target != scale else { return }
        let frame = window.frame
        let point = anchor ?? CGPoint(x: frame.width / 2, y: frame.height / 2)
        let newFrame = PinImageOps.zoomedFrame(frame, baseSize: baseSize, to: target, anchor: point)
        scale = target
        window.setFrame(newFrame, display: true)
        view.showHint("\(scale)%")
    }

    func adjustOpacity(byPercent delta: Int) {
        setOpacity(opacity + CGFloat(delta) / 100)
        view.showHint("透明度 \(Int((opacity * 100).rounded()))%")
    }

    func setOpacity(_ value: CGFloat) {
        opacity = PinRules.clampOpacity(value)
        view.setOpacity(opacity)
    }

    /// 旋转、翻转：保持窗口中心不动
    func transform(_ kind: PinImageOps.Transform) {
        guard let result = PinImageOps.apply(kind, to: image) else { return }
        image = result
        view.setImage(result)
        refreshDecoration()
        let center = CGPoint(x: window.frame.midX, y: window.frame.midY)
        let size = CGSize(width: baseSize.width * CGFloat(scale) / 100, height: baseSize.height * CGFloat(scale) / 100)
        let content = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                             width: size.width, height: size.height)
        window.setFrame(PinRules.windowFrame(forContent: content), display: true)
    }

    func move(dx: CGFloat, dy: CGFloat) {
        window.setFrameOrigin(CGPoint(x: window.frame.minX + dx, y: window.frame.minY + dy))
    }

    func toggleShadow() {
        shadowEnabled.toggle()
        refreshDecoration()
    }

    // MARK: - 拷贝、保存、打开方式

    func copyToPasteboard() {
        guard let board = manager?.pasteboard else { return }
        let request = board.beginWrite()
        Task { [image, pixelScale] in
            guard let data = await PinImageWorker.shared.png(image, scale: pixelScale) else { HUD.show("贴图复制失败"); return }
            if !board.write(png: data, source: "pin", request: request) {
                HUD.show("未覆盖剪贴板新内容")
            }
        }
    }

    func saveAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH.mm.ss"
        panel.nameFieldStringValue = "xTools_\(formatter.string(from: Date())).png"
        panel.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        export(to: url)
    }

    /// 用其他应用打开：先存成临时 PNG，再交给选中的应用
    func open(with appURL: URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("xTools-pin-\(UUID().uuidString).png")
        export(to: url, openWith: appURL)
    }

    private func export(to url: URL, openWith app: URL? = nil) {
        Task { [image, pixelScale] in
            do {
                try await PinImageWorker.shared.save(image, scale: pixelScale, to: url)
                if let app {
                    do { _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) }
                    catch { HUD.show("无法打开贴图：\(error.localizedDescription)") }
                }
            } catch {
                HUD.show("贴图保存失败：\(error.localizedDescription)")
            }
        }
    }

    func showHelp() {
        let alert = NSAlert()
        alert.messageText = "贴图"
        alert.informativeText = "上下滚轮放大、缩小，按住 ⌥ 滚动调透明度，双击鼠标关闭贴图，点击右键查看更多操作。"
        alert.window.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
        alert.runModal()
    }

    // MARK: - 右键菜单和快捷键（菜单项、快捷键与 iShot 一致）

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        func item(_ title: String, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = [.command],
                  enabled: Bool = true, action: @escaping () -> Void) {
            let menuItem = ClosureMenuItem(title: title, keyEquivalent: key, handler: action)
            menuItem.keyEquivalentModifierMask = modifiers
            menuItem.isEnabled = enabled
            menu.addItem(menuItem)
        }
        item("拷贝", "c") { [weak self] in self?.copyToPasteboard() }
        item("保存至贴图库（开发中）", "s", enabled: false) {}
        item("另存为...", "s", [.command, .shift]) { [weak self] in self?.saveAs() }
        menu.addItem(openWithItem())
        item("标注（开发中）", " ", [], enabled: false) {}
        item(shadowEnabled ? "取消阴影" : "阴影", "h", []) { [weak self] in self?.toggleShadow() }
        menu.addItem(.separator())
        item("50%", "0", []) { [weak self] in self?.setScale(50) }
        item("100%", "1", []) { [weak self] in self?.setScale(100) }
        item("200%", "2", []) { [weak self] in self?.setScale(200) }
        menu.addItem(.separator())
        // 方向键在菜单里要用功能键字符表示
        func arrow(_ key: Int) -> String { String(UnicodeScalar(UInt16(key)).map(Character.init) ?? " ") }
        item("向左位移一个像素", arrow(NSLeftArrowFunctionKey), []) { [weak self] in self?.move(dx: -1, dy: 0) }
        item("向右位移一个像素", arrow(NSRightArrowFunctionKey), []) { [weak self] in self?.move(dx: 1, dy: 0) }
        item("向上位移一个像素", arrow(NSUpArrowFunctionKey), []) { [weak self] in self?.move(dx: 0, dy: 1) }
        item("向下位移一个像素", arrow(NSDownArrowFunctionKey), []) { [weak self] in self?.move(dx: 0, dy: -1) }
        menu.addItem(.separator())
        item("向左旋转") { [weak self] in self?.transform(.rotateLeft) }
        item("向右旋转") { [weak self] in self?.transform(.rotateRight) }
        item("水平翻转") { [weak self] in self?.transform(.flipHorizontal) }
        item("垂直翻转") { [weak self] in self?.transform(.flipVertical) }
        menu.addItem(.separator())
        item("关闭", "w") { [weak self] in self?.close() }
        item("全部关闭", "w", [.command, .shift]) { [weak self] in self?.manager?.closeAll() }
        item("隐藏/显示全部贴图") { [weak self] in self?.manager?.toggleAll() }
        return menu
    }

    /// “从文件打开...”：列出能打开 PNG 的应用
    private func openWithItem() -> NSMenuItem {
        let parent = NSMenuItem(title: "从文件打开...", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for appURL in NSWorkspace.shared.urlsForApplications(toOpen: .png).prefix(12) {
            let name = FileManager.default.displayName(atPath: appURL.path)
            let item = ClosureMenuItem(title: name, keyEquivalent: "") { [weak self] in self?.open(with: appURL) }
            item.image = NSWorkspace.shared.icon(forFile: appURL.path)
            item.image?.size = CGSize(width: 16, height: 16)
            submenu.addItem(item)
        }
        parent.submenu = submenu
        return parent
    }

    /// 贴图获得焦点时的快捷键；返回 false 表示没处理
    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let char = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (flags, char, event.keyCode) {
        case ([.command], "c", _): copyToPasteboard()
        case ([.command, .shift], "s", _): saveAs()
        case ([.command], "w", _): close()
        case ([.command, .shift], "w", _): manager?.closeAll()
        case ([], "0", _): setScale(50)
        case ([], "1", _): setScale(100)
        case ([], "2", _): setScale(200)
        case ([], "h", _): toggleShadow()
        case (_, _, 123): move(dx: -1, dy: 0)
        case (_, _, 124): move(dx: 1, dy: 0)
        case (_, _, 125): move(dx: 0, dy: -1)
        case (_, _, 126): move(dx: 0, dy: 1)
        default: return false
        }
        return true
    }
}

/// 用闭包处理点击的菜单项
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}

private actor PinImageWorker {
    static let shared = PinImageWorker()

    func png(_ image: CGImage, scale: CGFloat) -> Data? {
        PasteboardService.encodePNG(image, pixelScale: scale)
    }

    func save(_ image: CGImage, scale: CGFloat, to url: URL) throws {
        guard let data = png(image, scale: scale) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: .atomic)
    }
}
