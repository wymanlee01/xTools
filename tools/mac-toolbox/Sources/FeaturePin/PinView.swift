import AppKit

/// 贴图内容视图：显示图片（圆角 + 四周光晕，选中时蓝色）+ 鼠标移入时显示的控件
/// - 左上角外侧的关闭按钮单独放在子面板里，不改变贴图和光晕的位置
/// - 底部居中缩放百分比，缩放时短暂显示
final class PinView: NSView {
    /// 事件交给 PinController 处理
    weak var controller: PinController?

    private let shadowLayer = CALayer()
    private let imageLayer = CALayer()
    private let pixelScale: CGFloat
    private var imageWidth: CGFloat
    private var radius: CGFloat = 0
    private let closeButton = PinCloseButton(frame: .zero)
    private var closePanel: NSPanel?
    private var hideTask: Task<Void, Never>?
    private let scaleLabel = PinView.makeLabel()
    private var hintTimer: Timer?
    private var overImage = false
    private var overButton = false

    /// 用独立图层绘制阴影，切换焦点时不用重新生成位图。
    init(frame: CGRect, image: CGImage, pixelScale: CGFloat) {
        self.pixelScale = pixelScale
        imageWidth = CGFloat(image.width)
        super.init(frame: frame)
        wantsLayer = true
        imageLayer.contents = image
        imageLayer.contentsGravity = .resize
        imageLayer.masksToBounds = true
        shadowLayer.shadowOffset = .zero
        shadowLayer.shadowRadius = PinRules.shadowRadius
        shadowLayer.addSublayer(imageLayer)
        layer?.addSublayer(shadowLayer)

        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.onHover = { [weak self] inside in
            self?.overButton = inside
            self?.updateHover()
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        scaleLabel.isHidden = true
        addSubview(scaleLabel)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// 拖动贴图任意位置都能移动窗口
    override var mouseDownCanMoveWindow: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func setImage(_ image: CGImage) {
        imageWidth = CGFloat(image.width)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = image
        CATransaction.commit()
        needsLayout = true
    }

    func setDecoration(radius: CGFloat, shadow: CGColor?) {
        self.radius = radius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadowLayer.shadowColor = shadow
        shadowLayer.shadowOpacity = shadow == nil ? 0 : 1
        CATransaction.commit()
        needsLayout = true
    }

    func setOpacity(_ value: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shadowLayer.opacity = Float(value)
        CATransaction.commit()
    }

    /// 缩放或调透明度时，在底部短暂显示提示（如“120%”“透明度 80%”）
    func showHint(_ text: String) {
        scaleLabel.stringValue = text
        scaleLabel.sizeToFit()
        needsLayout = true
        scaleLabel.isHidden = false
        hintTimer?.invalidate()
        hintTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.scaleLabel.isHidden = true }
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if imageWidth > 0 {
            let inset = PinRules.shadowInset
            shadowLayer.frame = bounds.insetBy(dx: inset, dy: inset)
            imageLayer.frame = shadowLayer.bounds
            let zoom = imageLayer.bounds.width / (imageWidth / pixelScale)
            let r = min(radius * zoom, min(imageLayer.bounds.width, imageLayer.bounds.height) / 2)
            imageLayer.cornerRadius = r
            let spread = PinRules.shadowSpread
            let shadowBounds = shadowLayer.bounds.insetBy(dx: -spread, dy: -spread)
            let shadowCorner = r > 0 ? r + spread : 0
            shadowLayer.shadowPath = CGPath(roundedRect: shadowBounds, cornerWidth: shadowCorner,
                                             cornerHeight: shadowCorner, transform: nil)
        }
        CATransaction.commit()

        let margin = PinRules.shadowInset + 6
        scaleLabel.frame.origin = CGPoint(x: bounds.midX - scaleLabel.frame.width / 2, y: margin)
        refreshControls()
    }

    // MARK: - 鼠标

    override func mouseEntered(with event: NSEvent) {
        overImage = true
        updateHover()
    }

    override func mouseExited(with event: NSEvent) {
        overImage = false
        updateHover()
    }

    // 父窗口与按钮的移入、移出没有固定顺序，不能让一个窗口的移出覆盖另一个窗口的移入。
    private func updateHover() {
        hideTask?.cancel()
        hideTask = nil
        if overImage || overButton {
            refreshControls()
        } else if closePanel != nil {
            hideTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                guard let self, !self.overImage, !self.overButton else { return }
                self.hideTask = nil
                let point = NSEvent.mouseLocation
                guard self.window?.frame.contains(point) != true,
                      self.closePanel?.frame.contains(point) != true else { return }
                self.hideControls()
            }
        }
    }

    func hideControls() {
        hideTask?.cancel()
        hideTask = nil
        overImage = false
        dismissPanel()
    }

    private func dismissPanel() {
        guard let panel = closePanel else { return }
        overButton = false
        closePanel = nil
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    func refreshControls() {
        guard overImage || overButton || closePanel != nil,
              let window, window.isVisible,
              let screen = window.screen,
              let frame = PinRules.closeButtonFrame(for: window.frame.insetBy(dx: PinRules.shadowInset, dy: PinRules.shadowInset),
                                                    visibleFrame: screen.visibleFrame) else {
            dismissPanel()
            return
        }
        if let panel = closePanel {
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            return
        }
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = window.level
        panel.collectionBehavior = window.collectionBehavior
        panel.animationBehavior = .none
        panel.contentView = closeButton
        closePanel = panel
        window.addChildWindow(panel, ordered: .above)
    }

    override func mouseDown(with event: NSEvent) {
        overImage = true
        updateHover()
        if event.clickCount == 2 { controller?.close() }
    }

    override func scrollWheel(with event: NSEvent) {
        // 用像素级滚动量判断速度，和 iShot 一样分档
        let delta = Int(event.cgEvent?.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) ?? Double(event.scrollingDeltaY))
        guard event.scrollingDeltaY != 0 else { return }
        let direction = event.scrollingDeltaY > 0 ? 1 : -1
        if event.modifierFlags.contains(.option) {
            controller?.adjustOpacity(byPercent: direction * PinRules.opacityStep(forDelta: delta))
        } else {
            controller?.zoom(byPercent: direction * PinRules.zoomStep(forDelta: delta), anchor: convert(event.locationInWindow, from: nil))
        }
    }

    override func magnify(with event: NSEvent) {
        controller?.zoom(byPercent: Int(event.magnification * 100), anchor: convert(event.locationInWindow, from: nil))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        controller?.contextMenu()
    }

    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) != true { super.keyDown(with: event) }
    }

    // MARK: - 控件事件

    @objc private func closeClicked() { controller?.close() }

    /// 白字黑底小标签（iShot 用 12pt 字号，透明度 0.8）
    private static func makeLabel() -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.font = .systemFont(ofSize: 12)
        label.textColor = .white
        label.drawsBackground = true
        label.backgroundColor = NSColor.black.withAlphaComponent(0.6)
        label.alphaValue = 0.8
        return label
    }
}

/// 浅灰圆形底、深色符号；原生按钮负责完整的点击跟踪。
private final class PinCloseButton: NSButton {
    var onHover: ((Bool) -> Void)?
    private var hovering = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        toolTip = "关闭"
        setAccessibilityLabel("关闭")
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true; onHover?(true) }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true; onHover?(false) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hovering = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
        let top = NSColor(srgbRed: 0.91, green: 0.93, blue: 0.94, alpha: 1)
        let bottom = NSColor(srgbRed: 0.65, green: 0.69, blue: 0.71, alpha: 1)
        let active = hovering || cell?.isHighlighted == true
        if active {
            NSColor.systemRed.setFill()
            circle.fill()
        } else {
            NSGradient(starting: top, ending: bottom)?.draw(in: circle, angle: -90)
        }
        NSColor.black.withAlphaComponent(0.18).setStroke()
        circle.lineWidth = 0.5
        circle.stroke()

        let ink = active ? NSColor.white : NSColor(srgbRed: 0.16, green: 0.18, blue: 0.19, alpha: 1)
        let path = NSBezierPath()
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        path.move(to: CGPoint(x: c.x - 3, y: c.y - 3))
        path.line(to: CGPoint(x: c.x + 3, y: c.y + 3))
        path.move(to: CGPoint(x: c.x - 3, y: c.y + 3))
        path.line(to: CGPoint(x: c.x + 3, y: c.y - 3))
        path.lineWidth = 1.4
        path.lineCapStyle = .round
        ink.setStroke()
        path.stroke()
    }
}
