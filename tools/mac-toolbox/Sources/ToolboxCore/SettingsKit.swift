import AppKit

/// 设置窗口左侧菜单里的一页
public struct SettingsPageInfo {
    public let title: String
    /// 左侧菜单图标（SF Symbols）
    public let symbol: String
    /// 生成设置内容视图
    public let makeView: @MainActor () -> NSView

    public init(title: String, symbol: String, makeView: @escaping @MainActor () -> NSView) {
        self.title = title
        self.symbol = symbol
        self.makeView = makeView
    }
}

/// 快捷键录制框（对应 iShot 的 SRRecorderControl，130×20）
/// 点击后按下组合键即可设置；Esc 取消；⌫ 清除
@MainActor
public final class HotkeyRecorderField: NSView {
    public var onChange: ((Hotkey?) -> Void)?
    private var hotkey: Hotkey?
    private var recording = false { didSet { needsDisplay = true } }
    private var monitor: Any?
    private static weak var activeRecorder: HotkeyRecorderField?

    public init(frame: CGRect, hotkey: Hotkey?) {
        self.hotkey = hotkey
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("快捷键")
        setAccessibilityValue(hotkey?.displayName ?? "未设置")
        toolTip = "点击录入快捷键；Esc 取消，Delete 清除。冲突时保留原设置。"
    }

    required init?(coder: NSCoder) { fatalError() }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, recording { stopRecording() }
        super.viewWillMove(toWindow: newWindow)
    }

    public override func mouseDown(with event: NSEvent) {
        recording ? stopRecording() : startRecording()
    }

    public override func accessibilityPerformPress() -> Bool {
        recording ? stopRecording() : startRecording()
        return true
    }

    private func startRecording() {
        Self.activeRecorder?.stopRecording()
        Self.activeRecorder = self
        recording = true
        HotkeyCenter.isRecordingShortcut = true
        setAccessibilityValue("请按快捷键…")
        HotkeyCenter.recordRegisteredHotkey = { [weak self] in self?.accept($0) }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording else { return event }
            switch Int(event.keyCode) {
            case 53:  // Esc：取消
                self.stopRecording()
            case 51, 117:  // ⌫ / ⌦：清除
                self.hotkey = nil
                self.onChange?(nil)
                self.stopRecording()
            default:
                let hotkey = Hotkey(keyCode: Int(event.keyCode), modifiers: event.modifierFlags)
                self.accept(hotkey)
            }
            return nil
        }
    }

    private func accept(_ hotkey: Hotkey) {
        guard recording else { return }
        do {
            try HotkeyCenter.validate(hotkey, replacing: self.hotkey)
            self.hotkey = hotkey
            onChange?(hotkey)
            stopRecording()
        } catch {
            stopRecording()
            let alert = NSAlert()
            alert.messageText = "快捷键未更改"
            alert.informativeText = error.localizedDescription
            if let window { alert.beginSheetModal(for: window) }
            else { alert.runModal() }
        }
    }

    private func stopRecording() {
        recording = false
        if Self.activeRecorder === self { Self.activeRecorder = nil }
        HotkeyCenter.isRecordingShortcut = false
        HotkeyCenter.recordRegisteredHotkey = nil
        HotkeyCenter.recordingFinishedAt = Date()
        setAccessibilityValue(hotkey?.displayName ?? "未设置")
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    public override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2,
                                yRadius: bounds.height / 2)
        (recording ? NSColor.controlAccentColor.withAlphaComponent(0.15) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.stroke()

        let text = recording ? "请按快捷键…" : (hotkey?.displayName ?? "点击设置快捷键")
        let color: NSColor = recording || hotkey == nil ? .secondaryLabelColor : .labelColor
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
                                withAttributes: attributes)
    }
}
