import AppKit
import OSLog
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
    private(set) var progress: HUD.Progress?
    private var cancellation: RecognitionCancellation?
    private var recognitionID = UUID()
    private(set) var recognition: Task<Void, Never>?
    private var timeout: Task<Void, Never>?

    typealias Recognizer = @Sendable (CGImage, RecognitionCancellation) throws -> TextRecognizer.Result
    private let recognizer: Recognizer

    public convenience init() {
        self.init { try TextRecognizer.recognize($0, cancellation: $1) }
    }

    init(recognizer: @escaping Recognizer) {
        self.recognizer = recognizer
    }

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

    private func startOCR() {
        guard let capture = context?.services.resolve(CaptureService.self) else { return }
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
        let showWindow = !settings.copyWithoutWindow
        let request = settings.alwaysCopy || !showWindow ? board.beginWrite() : nil
        if showWindow, window == nil {
            window = OCRWindowController(pasteboard: board)
            window?.onCancel = { [weak self] in self?.cancelRecognition(); self?.window?.showStatus("已取消识别") }
            window?.onClose = { [weak self] in self?.cancelRecognition() }
        }
        recognition = Task.detached(priority: .userInitiated) { [weak self, recognizer] in
            let result = Result {
                try autoreleasepool { try recognizer(image, cancellation) }
            }
            guard !Task.isCancelled, !cancellation.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.recognitionID == token else { return }
                self.finishRecognition()
                switch result {
                case .success(let value):
                    self.deliver(value.text, showWindow: showWindow, request: request)
                case .failure(let error):
                    let failure = error as NSError
                    TextRecognizer.log.error("OCR 失败 \(failure.domain, privacy: .public) \(failure.code)")
                    self.showFailure("文字识别引擎出错，请重试", showWindow: showWindow)
                }
            }
        }
        // 每次只根据实际等待时间显示进度，快速完成的请求不闪窗。
        let deadline = ContinuousClock.now.advanced(by: .seconds(90))
        timeout = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(200))
                guard self?.recognitionID == token else { return }
                if showWindow { self?.window?.showLoading() }
                else { self?.progress = HUD.progress("正在识别文字…可从菜单栏取消") }
                try await Task.sleep(until: deadline, clock: .continuous)
            } catch { return }
            guard let self, self.recognitionID == token else { return }
            self.cancelRecognition()
            self.showFailure("文字识别超时，请重试", showWindow: showWindow)
        }
    }

    private func showFailure(_ message: String, showWindow: Bool) {
        if showWindow { window?.showFailure(message) }
        else { HUD.show(message) }
    }

    private func cancelRecognition() {
        cancellation?.cancel()
        recognition?.cancel()
        window?.finishLoading()
        finishRecognition()
    }

    private func finishRecognition() {
        recognitionID = UUID()
        cancellation = nil
        recognition = nil
        timeout?.cancel()
        timeout = nil
        progress?.close()
        progress = nil
    }

    private func deliver(_ text: String, showWindow: Bool, request: PasteboardService.WriteRequest?) {
        guard let settings else { return }
        let output = settings.joinLines ? TextRecognizer.joinLines(text) : text
        var copied = false
        if !output.isEmpty, let request, let board = context?.pasteboard, board.isCurrent(request) {
            board.write(string: output, source: id)
            copied = true
        }
        if showWindow {
            window?.show(output)
        } else if text.isEmpty {
            HUD.show("没有识别到文字")
        } else if !copied {
            HUD.show("剪贴板已有新内容", actionTitle: "复制识别结果") { [weak self] in
                self?.context?.pasteboard.write(string: output, source: "ocr")
            }
        }
    }
}
