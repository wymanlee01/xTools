import AppKit
import ToolboxCore

/// OCR 模块：全局快捷键框选识别、截图工具栏的 OCR 按钮（实现 OCRService）
@MainActor
public final class OCRModule: ToolModule, OCRService {
    public let id = "ocr"
    public let title = "OCR"
    public let requiredPermissions: [Permission] = [.screenRecording]

    private var context: ToolContext?
    private var settings: OCRSettings?
    private var window: OCRWindowController?
    /// 上一次识别的区域（固定区域模式下直接再截这里）
    private var lastFrame: CGRect?
    private var recognitionID = UUID()
    private var recognition: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private var cancellation: RecognitionCancellation?

    public init() {}

    public func menuItems() -> [NSMenuItem] {
        let item = NSMenuItem(title: recognition == nil ? "识别文字" : "取消文字识别", action: #selector(menuAction), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: nil)
        if recognition == nil { item.setHotkey(settings?.hotkey) }
        return [item]
    }

    @objc private func menuAction() {
        if recognition != nil { cancelRecognition(); window?.showStatus("已取消识别") }
        else { startOCR() }
    }

    public func start(context: ToolContext) {
        self.context = context
        settings = OCRSettings(store: context.settings.scoped(id))
        context.services.register(OCRService.self, self)
        registerHotkey()
    }

    public func stop() {
        cancelRecognition()
        window?.close()
        context?.hotkeys.unregisterAll(owner: id)
    }

    public func reloadSettings() {
        registerHotkey()
    }

    public func settingsPages() -> [SettingsPageInfo] {
        guard let settings else { return [] }
        return [OCRSettingsPage.make(settings: settings) { [weak self] in self?.registerHotkey() }]
    }

    private func registerHotkey() {
        guard let context else { return }
        context.hotkeys.unregisterAll(owner: id)
        guard let hotkey = settings?.hotkey else { return }
        do {
            try context.hotkeys.register(hotkey, owner: id) { [weak self] in self?.startOCR() }
        } catch {
            NSLog("[ocr] 快捷键注册失败：\(error)")
                HUD.show("快捷键 \(hotkey.displayName) 未启用：\(error.localizedDescription)")
        }
    }

    /// 全局快捷键：框选后识别；固定区域模式下直接识别上次的区域
    private func startOCR() {
        guard let capture = context?.services.resolve(CaptureService.self) else { return }
        if settings?.fixedRegion == true, let lastFrame {
            capture.captureRegion(lastFrame) { [weak self] result in
                guard let result else { return }
                self?.recognize(image: result.image, frame: result.frame)
            }
            return
        }
        capture.selectRegion(purpose: .ocr) { [weak self] result in
            guard let result else { return }
            self?.recognize(image: result.image, frame: result.frame)
        }
    }

    // MARK: - OCRService

    public func recognize(image: CGImage, frame: CGRect?) {
        guard let settings, let board = context?.pasteboard else { return }
        cancelRecognition()
        let token = recognitionID
        let cancellation = RecognitionCancellation()
        self.cancellation = cancellation
        if let frame { lastFrame = frame }
        let showWindow = !settings.copyWithoutWindow
        let request = settings.alwaysCopy || !showWindow ? board.beginWrite() : nil
        if showWindow {
            if window == nil, let pasteboard = context?.pasteboard {
                window = OCRWindowController(settings: settings, pasteboard: pasteboard)
                window?.onCancel = { [weak self] in self?.cancelRecognition(); self?.window?.showStatus("已取消识别") }
                window?.onClose = { [weak self] in self?.cancelRecognition() }
            }
            window?.showLoading()
        }
        if !showWindow { HUD.show("正在识别文字…可从菜单栏取消") }
        recognition = Task.detached(priority: .userInitiated) { [weak self] in
            let text = autoreleasepool { TextRecognizer.recognize(image, cancellation: cancellation).text }
            guard !Task.isCancelled, !cancellation.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.recognitionID == token else { return }
                self.timeout?.cancel()
                self.timeout = nil
                self.recognition = nil
                self.cancellation = nil
                self.deliver(text, showWindow: showWindow, request: request)
            }
        }
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled, let self, self.recognitionID == token else { return }
            self.cancelRecognition()
            if showWindow { self.window?.showStatus("识别超时，请缩小区域后重试") }
            else { HUD.show("识别超时，请缩小区域后重试") }
        }
    }

    private func cancelRecognition() {
        recognitionID = UUID()
        cancellation?.cancel()
        cancellation = nil
        recognition?.cancel()
        recognition = nil
        timeout?.cancel()
        timeout = nil
    }

    private func deliver(_ text: String, showWindow: Bool, request: PasteboardService.WriteRequest?) {
        guard let settings else { return }
        var output = settings.joinLines ? TextRecognizer.joinLines(text) : text
        if settings.englishSymbols { output = TextRecognizer.englishSymbols(output) }
        var copied = false
        if !output.isEmpty, let request, let board = context?.pasteboard, board.isCurrent(request) {
            board.write(string: output, source: id)
            copied = true
        }
        if showWindow {
            window?.show(text)
        } else if text.isEmpty {
            HUD.show("没有识别到文字")
        } else if copied {
            HUD.show("识别结果已复制到剪贴板")
        } else {
            HUD.show("剪贴板已有新内容", actionTitle: "复制识别结果") { [weak self] in
                self?.context?.pasteboard.write(string: output, source: "ocr")
            }
        }
    }
}
