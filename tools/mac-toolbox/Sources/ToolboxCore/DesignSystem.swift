import AppKit

/// xTools 统一视觉与动效 Token（遵循 Apple HIG / Liquid Glass 两层原则）
/// 仅用于浮动功能层（工具栏、HUD、确认条、倒计时、面板上下栏），不堆叠到内容层卡片上。
public enum DesignTokens {
    // 圆角档位
    public static let panelRadius: CGFloat = 14
    public static let cardRadius: CGFloat = 12
    public static let barRadius: CGFloat = 12
    public static let hudRadius: CGFloat = 14
    public static let countdownRadius: CGFloat = 20
    public static let controlRadius: CGFloat = 8
    public static let swatchRadius: CGFloat = 4

    // 间距档位
    public static let spacingXS: CGFloat = 4
    public static let spacingSM: CGFloat = 8
    public static let spacingMD: CGFloat = 12
    public static let spacingLG: CGFloat = 16
    public static let spacingXL: CGFloat = 24

    // 动画参数（尊重系统“减弱动态效果”）
    public static let quickDuration: TimeInterval = 0.14
    public static let standardDuration: TimeInterval = 0.22
    public static let springStiffness: CGFloat = 260
    public static let springDamping: CGFloat = 24
    public static let springInitialVelocity: CGFloat = 0

    @MainActor public static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    @MainActor public static var reduceTransparency: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    @MainActor public static var increaseContrast: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }
}

/// 统一的浮动玻璃容器：
/// - macOS 26+ 使用原生 `NSGlassEffectView`（`.regular`）
/// - macOS 14–15 回退 `NSVisualEffectView`
/// - 开启“降低透明度”或“增强对比度”时自动切换为清晰的不透明底色与细描边
@MainActor
public final class GlassSurfaceView: NSView {
    public let contentView = NSView()
    private let cornerRadius: CGFloat
    private let forcedDark: Bool
    private var effectView: NSView?

    public init(frame: CGRect = .zero, cornerRadius: CGFloat = DesignTokens.barRadius,
                material: NSVisualEffectView.Material = .hudWindow,
                blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
                forcedDark: Bool = false) {
        self.cornerRadius = cornerRadius
        self.forcedDark = forcedDark
        super.init(frame: frame)
        if forcedDark { appearance = NSAppearance(named: .darkAqua) }
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        installSurface(material: material, blendingMode: blendingMode)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func installSurface(material: NSVisualEffectView.Material,
                                blendingMode: NSVisualEffectView.BlendingMode) {
        let host: NSView
        if DesignTokens.reduceTransparency {
            let opaque = NSView(frame: bounds)
            opaque.wantsLayer = true
            opaque.layer?.cornerRadius = cornerRadius
            opaque.layer?.cornerCurve = .continuous
            host = opaque
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectView(frame: bounds)
                glass.cornerRadius = cornerRadius
                glass.style = .regular
                glass.contentView = contentView
                contentView.frame = glass.bounds
                contentView.autoresizingMask = [.width, .height]
                host = glass
            } else {
                host = makeVisualEffect(material: material, blendingMode: blendingMode)
            }
            #else
            host = makeVisualEffect(material: material, blendingMode: blendingMode)
            #endif
        }

        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        effectView = host

        if contentView.superview == nil {
            contentView.frame = bounds
            contentView.autoresizingMask = [.width, .height]
            addSubview(contentView)
        }
        refreshFallbackAppearance()
    }

    private func makeVisualEffect(material: NSVisualEffectView.Material,
                                  blendingMode: NSVisualEffectView.BlendingMode) -> NSView {
        let effect = NSVisualEffectView(frame: bounds)
        effect.material = material
        effect.blendingMode = blendingMode
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = cornerRadius
        effect.layer?.cornerCurve = .continuous
        return effect
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshFallbackAppearance()
    }

    private func refreshFallbackAppearance() {
        guard let host = effectView else { return }
        if DesignTokens.reduceTransparency {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let bg: NSColor = forcedDark
                    ? NSColor(white: 0.14, alpha: 0.98)
                    : NSColor.windowBackgroundColor.withAlphaComponent(0.98)
                host.layer?.backgroundColor = bg.cgColor
                host.layer?.borderWidth = DesignTokens.increaseContrast ? 1.5 : 0.75
                host.layer?.borderColor = NSColor.separatorColor.cgColor
            }
        } else if DesignTokens.increaseContrast {
            layer?.borderWidth = 1
            layer?.borderColor = (forcedDark ? NSColor.white : NSColor.separatorColor)
                .withAlphaComponent(0.45).cgColor
        } else if cornerRadius > 0 {
            layer?.borderWidth = 0.5
            layer?.borderColor = (forcedDark ? NSColor.white : NSColor.separatorColor)
                .withAlphaComponent(forcedDark ? 0.22 : 0.35).cgColor
        } else {
            layer?.borderWidth = 0
            layer?.borderColor = nil
        }
    }
}

/// 尊重“减弱动态效果”的轻量动画辅助
@MainActor
public enum Motion {
    public static func animate(duration: TimeInterval = DesignTokens.standardDuration,
                               _ changes: () -> Void,
                               completion: (@MainActor () -> Void)? = nil) {
        guard !DesignTokens.reduceMotion else {
            changes()
            completion?()
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            changes()
        }, completionHandler: completion.map { done in
            { Task { @MainActor in done() } }
        })
    }

    /// 面板弹出时的轻量淡入（不修改 contentView.layer.anchorPoint，避免 AppKit 坐标偏移裁剪）
    public static func presentPanel(_ panel: NSPanel) {
        guard !DesignTokens.reduceMotion else {
            panel.alphaValue = 1
            return
        }
        panel.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = DesignTokens.quickDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }
}
