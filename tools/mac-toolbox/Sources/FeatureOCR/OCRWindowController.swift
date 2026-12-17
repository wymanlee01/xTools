import AppKit
import ToolboxCore

private final class OCRWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        // 编辑器会先处理 Esc。输入法组字时仍交给编辑器取消候选。
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            performClose(nil)
            return
        }
        super.sendEvent(event)
    }
}

/// 可编辑的 OCR 结果窗口
@MainActor
final class OCRWindowController: NSWindowController, NSWindowDelegate {
    var onCancel: (() -> Void)?
    var onClose: (() -> Void)?
    private let status = NSTextField(labelWithString: "")
    private let cancelButton = NSButton(title: "取消识别", target: nil, action: nil)
    private var copyButtons: [NSButton] = []
    private var loadingTimer: Timer?
    private let pasteboard: PasteboardService

    private let textView = NSTextView()
    private let spinner = NSProgressIndicator()
    private var targets: [AnyObject] = []

    init(pasteboard: PasteboardService) {
        self.pasteboard = pasteboard
        let window = OCRWindow(contentRect: CGRect(x: 0, y: 0, width: 750, height: 550),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "OCR 识别结果"
        window.contentMinSize = CGSize(width: 440, height: 280)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
        buildLayout()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 开始识别：显示转圈
    func showLoading() {
        loadingTimer?.invalidate()
        let start = Date()
        textView.string = ""
        status.stringValue = "正在识别文字…"
        cancelButton.isHidden = false
        copyButtons.forEach { $0.isEnabled = false }
        spinner.startAnimation(nil)
        loadingTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard self?.loadingTimer != nil else { return }
                self?.status.stringValue = "正在识别文字… \(Int(Date().timeIntervalSince(start))) 秒" }
        }
        present()
    }

    func show(_ text: String) {
        finishLoading()
        status.stringValue = text.isEmpty ? "没有识别到文字，请重新框选" : ""
        textView.string = text
        copyButtons.forEach { $0.isEnabled = !text.isEmpty }
        present()
    }

    func showFailure(_ message: String) {
        textView.string = ""
        showStatus(message)
        present()
    }

    func windowWillClose(_ notification: Notification) {
        finishLoading()
        onClose?()
    }

    func showStatus(_ message: String) {
        finishLoading()
        status.stringValue = message
    }

    func finishLoading() {
        spinner.stopAnimation(nil)
        loadingTimer?.invalidate()
        loadingTimer = nil
        cancelButton.isHidden = true
        copyButtons.forEach { $0.isEnabled = !textView.string.isEmpty }
    }

    private func present() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func copyText() {
        pasteboard.write(string: textView.string, source: "ocr")
    }

    // MARK: - 布局

    private func buildLayout() {
        guard let root = window?.contentView else { return }
        status.frame = CGRect(x: 20, y: 509, width: 570, height: 20)
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.autoresizingMask = [.width, .minYMargin]
        root.addSubview(status)
        cancelButton.frame = CGRect(x: 610, y: 506, width: 120, height: 28)
        cancelButton.bezelStyle = .rounded
        cancelButton.autoresizingMask = [.minXMargin, .minYMargin]
        cancelButton.isHidden = true
        bind(cancelButton) { [weak self] _ in self?.onCancel?() }
        root.addSubview(cancelButton)

        let scroll = NSScrollView(frame: CGRect(x: 20, y: 64, width: 710, height: 430))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.autoresizingMask = [.width, .height]
        textView.frame = CGRect(origin: .zero, size: scroll.contentSize)
        textView.autoresizingMask = [.width]
        textView.font = .systemFont(ofSize: 14)
        textView.isRichText = false
        textView.textContainerInset = CGSize(width: 10, height: 10)
        scroll.documentView = textView
        root.addSubview(scroll)

        spinner.style = .spinning
        spinner.isDisplayedWhenStopped = false
        spinner.frame = CGRect(x: 359, y: 263, width: 32, height: 32)
        spinner.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        root.addSubview(spinner)

        func button(_ title: String, _ x: CGFloat, _ action: @escaping () -> Void) {
            let button = NSButton(title: title, target: nil, action: nil)
            button.bezelStyle = .rounded
            button.controlSize = .large
            button.frame = CGRect(x: x, y: 16, width: 124, height: 32)
            button.autoresizingMask = [.minXMargin]
            copyButtons.append(button)
            bind(button) { _ in action() }
            root.addSubview(button)
        }
        button("拷贝", 474) { [weak self] in self?.copyText() }
        button("拷贝后退出", 606) { [weak self] in
            self?.copyText()
            self?.close()
        }
    }

    private func bind(_ control: NSControl, _ handler: @escaping (NSControl) -> Void) {
        let target = OCRControlTarget(handler)
        control.target = target
        control.action = #selector(OCRControlTarget.fire(_:))
        targets.append(target)
    }
}

/// 控件事件转闭包
private final class OCRControlTarget: NSObject {
    private let handler: (NSControl) -> Void
    init(_ handler: @escaping (NSControl) -> Void) { self.handler = handler }
    @objc func fire(_ sender: NSControl) { handler(sender) }
}
