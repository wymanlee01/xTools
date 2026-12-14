import AppKit
import ToolboxCore
import UniformTypeIdentifiers

/// 截图模块：快捷键 → 冻结屏幕 → 框选 → 标注 → 复制 / 保存 / 贴图 / OCR
/// 同时实现 CaptureService，给 OCR、录屏模块提供“只框选”和“截固定区域”
@MainActor
public final class ScreenshotModule: ToolModule, CaptureService {
    public let id = "screenshot"
    public let title = "截图"
    public let requiredPermissions: [Permission] = [.screenRecording]

    private var context: ToolContext?
    private var store: SettingsStore?
    private var session: CaptureSession?
    /// 只框选模式的回调（OCR、录屏）
    private var regionCompletion: ((CaptureResult?) -> Void)?

    private var settings: ScreenshotSettings? { store.map(ScreenshotSettings.init) }

    /// 正在截屏、遮罩还没显示出来
    private var startup: Task<Void, Never>?
    private var isStartingCapture: Bool { startup != nil }
    private(set) var copyTask: Task<Void, Never>?
    private var copyProgress: HUD.Progress?
    private var copyGeneration = UUID()

    public init() {}

    public func menuItems() -> [NSMenuItem] {
        let item = NSMenuItem(title: "截图", action: #selector(menuCapture), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil)
        item.setHotkey(settings?.captureHotkey)
        return [item]
    }

    public func start(context: ToolContext) {
        self.context = context
        store = context.settings.scoped(id)
        context.services.register(CaptureService.self, self)
        registerHotkey()
    }

    public func stop() {
        copyGeneration = UUID()
        copyTask?.cancel()
        copyTask = nil
        copyProgress?.close()
        copyProgress = nil
        context?.hotkeys.unregisterAll(owner: id)
        startup?.cancel()
        startup = nil
        session?.finish(.cancel)
        let completion = regionCompletion
        regionCompletion = nil
        completion?(nil)
    }

    public func reloadSettings() {
        registerHotkey()
    }

    public func settingsPages() -> [SettingsPageInfo] {
        guard let store else { return [] }
        return [
            ScreenshotSettingsPage.make(store: store) { [weak self] in self?.registerHotkey() },
        ]
    }

    /// 按设置注册截图快捷键（默认 F5；系统没开“标准功能键”时需按 fn+F5）
    private func registerHotkey() {
        guard let context, let hotkey = settings?.captureHotkey else {
            context?.hotkeys.unregisterAll(owner: id)
            return
        }
        context.hotkeys.unregisterAll(owner: id)
        do {
            try context.hotkeys.register(hotkey, owner: id) { [weak self] in self?.beginCapture() }
        } catch {
            NSLog("[screenshot] 快捷键注册失败：\(error)")
                HUD.show("快捷键 \(hotkey.displayName) 未启用：\(error.localizedDescription)")
        }
    }

    @objc private func menuCapture() {
        beginCapture()
    }

    // MARK: - CaptureService

    public func selectRegion(purpose: CapturePurpose, completion: @escaping (CaptureResult?) -> Void) {
        guard session == nil, !isStartingCapture else { completion(nil); return }
        guard context?.permissions.isGranted(.screenRecording) == true else {
            context?.permissions.request(.screenRecording)
            completion(nil)
            return
        }
        regionCompletion = completion
        beginCapture(purpose: purpose)
    }

    /// 截取固定区域：截下所在屏幕再裁出这块
    public func captureRegion(_ frame: CGRect, completion: @escaping (CaptureResult?) -> Void) {
        guard context?.permissions.isGranted(.screenRecording) == true else { completion(nil); return }
        Task { @MainActor in
            guard let target = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }),
                  let frozen = try? await ScreenCapturer.captureScreens(displayID: target.displayID).first
            else { completion(nil); return }
            let local = frame.offsetBy(dx: -frozen.screen.frame.minX, dy: -frozen.screen.frame.minY)
            let pixels = SelectionGeometry.pixelRect(for: local, viewHeight: frozen.screen.frame.height, scale: frozen.scale,
                                                     imageSize: CGSize(width: frozen.image.width, height: frozen.image.height))
            guard let image = frozen.image.cropping(to: pixels) else { completion(nil); return }
            completion(CaptureResult(image: image, frame: frame, scale: frozen.scale, displayID: frozen.screen.displayID))
        }
    }

    // MARK: - 截图

    /// 开始一次截图；purpose 不为空时是只框选模式
    func beginCapture(purpose: CapturePurpose? = nil) {
        // 截屏要零点几秒，期间 session 还没设上；用这个标记保证同一时间只开一个截图，
        // 否则后开的会顶掉先开的，先开的遮罩没人管，Esc、右键都退不出
        guard session == nil, !isStartingCapture, let context, let settings else { return }
        guard context.permissions.isGranted(.screenRecording) else {
            context.permissions.request(.screenRecording)
            return
        }
        // 先取窗口列表再截图，保证两者是同一时刻的状态
        let windows = ScreenCapturer.visibleWindows()
        startup = Task { @MainActor [weak self] in
            defer { if !Task.isCancelled { self?.startup = nil } }
            do {
                let screens = try await ScreenCapturer.captureScreens(showsCursor: settings.captureCursor)
                guard !Task.isCancelled, self != nil else { return }
                let shortcuts = ToolShortcuts(settings: settings.store)
                let session = CaptureSession(screens: screens, windows: windows, shortcuts: shortcuts,
                                             settings: settings, purpose: purpose) { result, output in
                    self?.handle(result, output: output)
                }
                self?.session = session
                // 从托盘菜单打开时按的快捷键：屏幕已冻结（截到了菜单），这时再收起菜单
                context.hotkeys.dismissOpenMenu()
                session.show()
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("[screenshot] 截屏失败：\(error)")
                let completion = self?.regionCompletion
                self?.regionCompletion = nil
                completion?(nil)
                HUD.show("截屏失败，请检查屏幕录制权限后重试")
            }
        }
    }

    func handle(_ result: CaptureSession.Result, output: CaptureOutput?) {
        session = nil
        // 只框选模式：把选区交回调用方（取消时回调 nil）
        if let completion = regionCompletion {
            regionCompletion = nil
            if case .confirm = result, let output, let frame = output.frame {
                completion(CaptureResult(image: output.image, frame: frame, scale: output.scale, displayID: output.displayID))
            } else {
                completion(nil)
            }
            return
        }
        guard let settings else { return }
        if case .copyColor(let text) = result {
            context?.pasteboard.write(string: text, source: id)
            return
        }
        guard let output else {
            if result == .copy { HUD.show("请先选择有效的截图区域") }
            return
        }
        switch result {
        case .copy:
            copyInBackground(output, settings: settings)
        case .pin, .ocr:
            let snapshot = output.exportSnapshot
            let sound = settings.playSound && result == .pin
            Task {
                let image: CGImage?
                if let snapshot, !snapshot.items.isEmpty {
                    image = await ScreenshotExporter.shared.render(snapshot)
                } else {
                    image = output.image
                }
                guard let image else { HUD.show("标注渲染失败"); return }
                if result == .pin {
                    if sound { ScreenshotOutput.playSound() }
                    context?.services.resolve(PinService.self)?.pin(image: image, frame: output.frame, scale: output.scale)
                } else {
                    context?.services.resolve(OCRService.self)?.recognize(image: image, frame: output.frame)
                }
            }
        case .save, .saveAndCopy, .saveAndOpen:
            save(output, action: result, settings: settings)
        default: break
        }
    }

    private func copyInBackground(_ output: CaptureOutput, settings: ScreenshotSettings) {
        guard let pasteboard = context?.pasteboard else { return }
        copyTask?.cancel()
        copyProgress?.close()
        copyGeneration = UUID()
        let generation = copyGeneration
        let request = pasteboard.beginWrite()
        let effects = ScreenshotOutput.Effects(settings: settings, pixelScale: output.scale)
        let playSound = settings.playSound
        let image = output.image
        let snapshot = output.exportSnapshot
        let pixelScale = output.scale
        copyProgress = HUD.progress("正在复制截图…")
        copyTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard !Task.isCancelled else { return }
            let rendered = autoreleasepool { snapshot?.render() ?? (snapshot == nil ? image : nil) }
            guard !Task.isCancelled else { return }
            let effected = rendered.map { ScreenshotOutput.applyEffects(to: $0, effects: effects) }
            guard !Task.isCancelled else { return }
            let png = effected.flatMap { PasteboardService.encodePNG($0, pixelScale: pixelScale) }
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.copyGeneration == generation else { return }
                self.copyTask = nil
                guard let png else {
                    self.copyProgress?.finish("截图复制失败，请重新截图")
                    self.copyProgress = nil
                    return
                }
                let inset = ((effected?.width ?? image.width) - image.width) / 2
                let wrote = pasteboard.write(png: png, source: self.id, request: request, shadowInset: inset)
                self.copyProgress?.finish(wrote ? "截图已复制到剪贴板" : "剪贴板已更新，未覆盖新内容")
                self.copyProgress = nil
                if wrote, playSound { ScreenshotOutput.playSound() }
            }
        }
    }

    private func save(_ output: CaptureOutput, action: CaptureSession.Result, settings: ScreenshotSettings) {
        let encoding = ScreenshotOutput.Encoding(settings)
        let effects = ScreenshotOutput.Effects(settings: settings, pixelScale: output.scale)
        let openApp = action == .saveAndOpen ? URL(fileURLWithPath: settings.openAppPath) : nil
        let sound = settings.playSound
        let shouldCopy = action == .saveAndCopy || (action == .save && settings.alsoCopy)
        let board = context?.pasteboard
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH.mm.ss.SSS"
        let name = "xTools_\(formatter.string(from: Date())).\(encoding.format.rawValue)"
        let directory = URL(fileURLWithPath: settings.saveDirectory)
        var destination = directory.appendingPathComponent(name)
        let askPath = settings.askPath
        if askPath {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [encoding.format.type]
            panel.nameFieldStringValue = name
            panel.directoryURL = directory
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            destination = chosen
        }
        if shouldCopy {
            copyTask?.cancel()
            copyTask = nil
            copyProgress?.close()
            copyProgress = nil
            copyGeneration = UUID()
        }
        let generation = copyGeneration
        let request = shouldCopy ? board?.beginWrite() : nil
        Task {
            do {
                let saved = try await ScreenshotExporter.shared.save(output, to: destination, overwrite: askPath,
                                                                   effects: effects, encoding: encoding, copy: shouldCopy)
                if sound { ScreenshotOutput.playSound() }
                if let openApp {
                    do { _ = try await NSWorkspace.shared.open([destination], withApplicationAt: openApp, configuration: .init()) }
                    catch { HUD.show("截图已保存，打开失败：\(error.localizedDescription)") }
                }
                if let request, copyGeneration == generation {
                    guard let png = saved.png else { HUD.show("截图已保存，复制失败"); return }
                    if board?.write(png: png, source: id, request: request, shadowInset: saved.shadowInset) != true {
                        HUD.show("截图已保存，未覆盖剪贴板新内容")
                    }
                }
            } catch {
                HUD.show("截图保存失败：\(error.localizedDescription)")
            }
        }
    }
}
