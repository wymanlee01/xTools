import AppKit

/// 贴图内容视图：显示图片（圆角 + 四周光晕，选中时蓝色）+ 鼠标移入时显示的控件
/// 控件布局取自 iShot（视图原点在左下，h 为高度）：
/// - 左上关闭按钮 20×20，右上帮助按钮 20×20
/// - 顶部居中透明度滑块 100×20，宽 ≥ 160 且高 ≥ 60 时才显示；下方一行“透明度”
/// - 底部居中缩放百分比，缩放时短暂显示
final class PinView: NSView {
    /// 事件交给 PinController 处理
    weak var controller: PinController?

    private let shadowLayer = CALayer()
    private let imageLayer = CALayer()
    private let pixelScale: CGFloat
    private var imageWidth: CGFloat
    private var radius: CGFloat = 0
    private let closeButton = PinControlButton(kind: .close)
    private let helpButton = PinControlButton(kind: .help)
    private let opacitySlider = NSSlider(value: 100, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let opacityLabel = PinView.makeLabel()
    private let scaleLabel = PinView.makeLabel()
    private var hintTimer: Timer?
    private var hoverArea: NSTrackingArea?
    private var mouseInside = false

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
        helpButton.target = self
        helpButton.action = #selector(helpClicked)
        opacitySlider.controlSize = .small
        opacitySlider.target = self
        opacitySlider.action = #selector(sliderChanged)
        for view in [closeButton, helpButton, opacitySlider, opacityLabel, scaleLabel] as [NSView] {
            view.isHidden = true
            addSubview(view)
        }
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
        opacitySlider.doubleValue = Double(value * 100)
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

        let w = bounds.width, h = bounds.height
        let margin = PinRules.shadowInset + 6
        closeButton.frame = CGRect(x: margin, y: h - margin - 20, width: 20, height: 20)
        helpButton.frame = CGRect(x: w - margin - 20, y: h - margin - 20, width: 20, height: 20)
        opacitySlider.frame = CGRect(x: w / 2 - 50, y: h - margin - 20, width: 100, height: 20)
        opacityLabel.stringValue = "透明度"
        opacityLabel.sizeToFit()
        opacityLabel.frame.origin = CGPoint(x: w / 2 - opacityLabel.frame.width / 2, y: h - margin - 40)
        scaleLabel.frame.origin = CGPoint(x: w / 2 - scaleLabel.frame.width / 2, y: margin)
        refreshControls()
    }

    // MARK: - 鼠标

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
        if let window, window.isVisible {
            mouseInside = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
            refreshControls()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        mouseInside = true
        refreshControls()
    }

    override func mouseExited(with event: NSEvent) {
        mouseInside = false
        refreshControls()
    }

    /// 鼠标在贴图里才显示控件；滑块只在贴图够大时显示
    private func refreshControls() {
        let show = mouseInside && (controller?.showsControls ?? true)
        closeButton.isHidden = !show
        helpButton.isHidden = !show
        let roomy = imageLayer.bounds.width >= 160 && imageLayer.bounds.height >= 60
        opacitySlider.isHidden = !(show && roomy)
        opacityLabel.isHidden = !(show && roomy)
    }

    override func mouseDown(with event: NSEvent) {
        mouseInside = true
        refreshControls()
        if event.clickCount == 2, controller?.doubleClickCloses == true { controller?.close() }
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
    @objc private func helpClicked() { controller?.showHelp() }

    @objc private func sliderChanged() {
        controller?.setOpacity(CGFloat(opacitySlider.doubleValue) / 100)
    }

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
private final class PinControlButton: NSButton {
    enum Kind { case close, help }
    private let kind: Kind
    private var hovering = false
    private var hoverArea: NSTrackingArea?

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        let label = kind == .close ? "关闭" : "帮助"
        toolTip = label
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { fatalError() }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
        let top = NSColor(srgbRed: 0.91, green: 0.93, blue: 0.94, alpha: 1)
        let bottom = NSColor(srgbRed: 0.65, green: 0.69, blue: 0.71, alpha: 1)
        if cell?.isHighlighted == true {
            NSColor(srgbRed: 0.60, green: 0.64, blue: 0.66, alpha: 1).setFill()
            circle.fill()
        } else {
            NSGradient(starting: hovering ? .white : top, ending: bottom)?.draw(in: circle, angle: -90)
        }
        NSColor.black.withAlphaComponent(0.18).setStroke()
        circle.lineWidth = 0.5
        circle.stroke()

        let ink = NSColor(srgbRed: 0.16, green: 0.18, blue: 0.19, alpha: 1)
        switch kind {
        case .close:
            let path = NSBezierPath()
            let c = CGPoint(x: bounds.midX, y: bounds.midY)
            path.move(to: CGPoint(x: c.x - 4.5, y: c.y - 4.5))
            path.line(to: CGPoint(x: c.x + 4.5, y: c.y + 4.5))
            path.move(to: CGPoint(x: c.x - 4.5, y: c.y + 4.5))
            path.line(to: CGPoint(x: c.x + 4.5, y: c.y - 4.5))
            path.lineWidth = 1.15
            path.lineCapStyle = .round
            ink.setStroke()
            path.stroke()
        case .help:
            let text = "?" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: ink]
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2 + 0.5), withAttributes: attributes)
        }
    }
}
