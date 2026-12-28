import AppKit

/// 屏幕中央短暂显示的提示
@MainActor
public enum HUD {
    public static func progress(_ message: String) -> Progress { Progress(message) }

    @MainActor
    public final class Progress {
        private let panel: NSPanel
        private let label = NSTextField(labelWithString: "")
        private let spinner = NSProgressIndicator()

        fileprivate init(_ message: String) {
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
            let size = CGSize(width: 360, height: 48)
            panel = NSPanel(contentRect: CGRect(x: screen.midX - size.width / 2, y: screen.midY - 24, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .statusBar
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let background = GlassSurfaceView(frame: CGRect(origin: .zero, size: size),
                                              cornerRadius: DesignTokens.hudRadius,
                                              material: .hudWindow,
                                              blendingMode: .behindWindow)
            label.stringValue = message
            label.font = .systemFont(ofSize: 13.5, weight: .medium)
            label.textColor = .labelColor
            label.frame = CGRect(x: 46, y: 14, width: 300, height: 20)
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.frame = CGRect(x: 16, y: 15, width: 18, height: 18)
            spinner.isDisplayedWhenStopped = false
            background.contentView.addSubview(spinner)
            background.contentView.addSubview(label)
            panel.contentView = background
            panel.orderFrontRegardless()
            Motion.presentPanel(panel)
            spinner.startAnimation(nil)
        }

        public func finish(_ message: String) {
            spinner.stopAnimation(nil)
            label.stringValue = message
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.close() }
        }

        public func close() {
            spinner.stopAnimation(nil)
            panel.orderOut(nil)
        }
    }

    public static func show(_ message: String, actionTitle: String? = nil, duration: TimeInterval = 1.8,
                            action: (() -> Void)? = nil) {
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .labelColor
        label.sizeToFit()
        let buttonWidth = actionTitle.map { ($0 as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium)]).width + 28 } ?? 0
        let size = CGSize(width: label.frame.width + 44 + buttonWidth, height: 44)
        let screen = NSScreen.main?.frame ?? .zero
        let panel = NSPanel(contentRect: CGRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2,
                                                width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let background = GlassSurfaceView(frame: CGRect(origin: .zero, size: size),
                                          cornerRadius: DesignTokens.hudRadius,
                                          material: .hudWindow,
                                          blendingMode: .behindWindow)
        label.frame.origin = CGPoint(x: 22, y: (size.height - label.frame.height) / 2)
        background.contentView.addSubview(label)
        var target: HUDAction?
        if let actionTitle, let action {
            let button = NSButton(title: actionTitle, target: nil, action: #selector(HUDAction.run))
            button.bezelStyle = .rounded
            button.frame = CGRect(x: size.width - buttonWidth - 10, y: 8, width: buttonWidth, height: 28)
            target = HUDAction { panel.orderOut(nil); action() }
            button.target = target
            background.contentView.addSubview(button)
        }
        panel.contentView = background
        panel.orderFrontRegardless()
        Motion.presentPanel(panel)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            Motion.animate(duration: DesignTokens.quickDuration, {
                panel.animator().alphaValue = 0
            }, completion: {
                withExtendedLifetime(target) { panel.orderOut(nil) }
            })
        }
    }
}

@MainActor
private final class HUDAction: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}
