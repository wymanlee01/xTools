import AppKit
import ToolboxCore

/// 只框选模式（OCR、录屏）下选区旁边的确认条：统一玻璃浮层，突出唯一主操作
final class SelectionConfirmBar: NSView {
    static let size = CGSize(width: 196, height: 42)

    var onConfirm: (() -> Void)?
    var onCancel: (() -> Void)?
    private let surface: GlassSurfaceView

    init(purpose: CapturePurpose) {
        surface = GlassSurfaceView(frame: CGRect(origin: .zero, size: Self.size),
                                   cornerRadius: DesignTokens.barRadius,
                                   material: .hudWindow,
                                   blendingMode: .behindWindow,
                                   forcedDark: true)
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        appearance = NSAppearance(named: .darkAqua)
        surface.autoresizingMask = [.width, .height]
        addSubview(surface)
        let (title, symbol) = purpose == .ocr ? ("识别文字", "text.viewfinder") : ("开始录制", "record.circle")
        let confirm = NSButton(title: title, image: NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(),
                               target: self, action: #selector(confirmClicked))
        confirm.bezelStyle = .rounded
        confirm.bezelColor = .controlAccentColor
        confirm.keyEquivalent = "\r"
        confirm.frame = CGRect(x: 8, y: 7, width: 122, height: 28)
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelClicked))
        cancel.bezelStyle = .rounded
        cancel.frame = CGRect(x: 136, y: 7, width: 52, height: 28)
        surface.contentView.addSubview(confirm)
        surface.contentView.addSubview(cancel)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 点在空白处不往下传，避免被当成重新框选
    override func mouseDown(with event: NSEvent) {}

    @objc private func confirmClicked() { onConfirm?() }
    @objc private func cancelClicked() { onCancel?() }
}
