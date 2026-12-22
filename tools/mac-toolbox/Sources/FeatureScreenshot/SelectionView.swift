import AppKit
import ToolboxCore

/// 截图遮罩上的交互视图：压暗、框选、窗口识别、调整手柄、放大镜取色
/// 冻结画面由父视图的图层显示，这里只画遮罩和标记，鼠标移动时不用重画整张截图
/// 操作：拖拽框选；单击选中光标下的区域或窗口；拖动选区内部可移动；拖动手柄调整大小
///      方向键移动选区 1 点（⇧ 加速到 10 点）；C 复制颜色 HEX，⇧C 复制 RGB
///      回车/双击 = 复制，⌘S = 保存，Esc/右键 = 取消
final class SelectionView: NSView {
    private let frozen: FrozenScreen
    /// 本屏内可识别的窗口（已转成本视图坐标，从前到后）
    private let windowRects: [CGRect]
    private weak var session: CaptureSession?

    private(set) var selection: CGRect?
    private(set) var regionTask: Task<Void, Never>?
    private var regions: [CGRect] = []
    private var targets: [CGRect] = []
    private var level = 0
    private var scrollDistance: CGFloat = 0
    var highlight: CGRect? { targets.isEmpty ? nil : targets[level] }
    /// 当前光标位置，放大镜跟着它画
    private var cursor: CGPoint?
    private let magnifier: MagnifierView

    // 拖拽状态：新建选区 / 移动选区 / 拖动手柄，同时只有一种
    private var dragStart: CGPoint?
    private var moveOffset: CGPoint?
    private var activeHandle: ResizeHandle?
    private var rectBeforeResize: CGRect = .zero

    /// 截图界面的单键快捷键（可在工具栏悬浮提示框里修改）
    private let shortcuts: ToolShortcuts
    /// 截图设置（十字线、右键退出、双击动作等）
    private let settings: ScreenshotSettings
    /// 上一次按下“双击修饰键”的时间，用来判断双击
    private var lastModifierTap: Date?
    /// 只框选模式（OCR、录屏）：不显示标注工具栏，改用确认条
    private let purpose: CapturePurpose?
    private lazy var confirmBar: SelectionConfirmBar = {
        let bar = SelectionConfirmBar(purpose: purpose ?? .ocr)
        bar.onConfirm = { [weak self] in self?.session?.finish(.confirm) }
        bar.onCancel = { [weak self] in self?.session?.finish(.cancel) }
        addSubview(bar)
        return bar
    }()

    /// 所在显示器
    var displayID: CGDirectDisplayID { frozen.screen.displayID }
    var screen: NSScreen { frozen.screen }
    /// 选区定下后显示的工具栏
    private let toolbar: AnnotationToolbar
    /// 选了标注工具后才创建；创建后选区锁定，不能再移动和调整
    private var canvas: AnnotationCanvas?

    private var isDragging: Bool { dragStart != nil || moveOffset != nil || activeHandle != nil }

    init(frozen: FrozenScreen, windowRects: [CGRect], shortcuts: ToolShortcuts, settings: ScreenshotSettings,
         purpose: CapturePurpose?, session: CaptureSession) {
        self.frozen = frozen
        magnifier = MagnifierView(frozen: frozen)
        self.purpose = purpose
        self.shortcuts = shortcuts
        self.settings = settings
        toolbar = AnnotationToolbar(shortcuts: shortcuts, tipDelay: settings.tipDelay)
        self.windowRects = windowRects
        self.session = session
        super.init(frame: CGRect(origin: .zero, size: frozen.screen.frame.size))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
        toolbar.isHidden = true
        toolbar.onAction = { [weak self] action in self?.handleToolbar(action) }
        addSubview(magnifier)
        addSubview(toolbar)

        if purpose == nil {
            let image = frozen.image, scale = frozen.scale
            regionTask = Task.detached(priority: .userInitiated) { [weak self] in
                let regions = SmartRegionDetector.detect(in: image, scale: scale)
                guard !Task.isCancelled else { return }
                await self?.applyRegions(regions)
            }
        }
    }

    deinit { regionTask?.cancel() }

    private func applyRegions(_ regions: [CGRect]) {
        self.regions = regions
        // 结果晚于鼠标按下时，不改变用户已经看见并按下的选区。
        if selection == nil, !isDragging, let cursor { updateHover(at: cursor) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    /// 清空本屏选区（其他屏开始框选时调用）
    func clearSelection() {
        selection = nil
        resetTargets()
        cursor = nil
        magnifier.isHidden = true
        toolbar.isHidden = true
        needsDisplay = true
    }

    /// 选区在全局屏幕坐标里的位置（贴图要放在原位）
    var selectionOnScreen: CGRect? {
        guard let selection, let window else { return nil }
        return window.convertToScreen(convert(selection, to: nil))
    }

    /// 截图像素 / 点
    var pixelScale: CGFloat { frozen.scale }

    /// 导出时只快照标注，关闭遮罩之前不做全尺寸渲染。
    func exportSnapshot() -> AnnotationRenderSnapshot? {
        if let canvas { return canvas.exportSnapshot() }
        guard let image = baseImage(), let selection else { return nil }
        return AnnotationRenderSnapshot(baseImage: image, canvasSize: selection.size, items: [])
    }

    /// 选区内的原始截图
    private func baseImage() -> CGImage? {
        guard let selection else { return nil }
        let rect = SelectionGeometry.pixelRect(for: selection, viewHeight: bounds.height, scale: frozen.scale,
                                               imageSize: CGSize(width: frozen.image.width, height: frozen.image.height))
        return rect.isEmpty ? nil : frozen.image.cropping(to: rect)
    }

    // MARK: - 鼠标

    override func mouseMoved(with event: NSEvent) {
        // 鼠标移到这块屏幕时，键盘焦点跟过来（Esc、回车才有效）
        if window?.isKeyWindow == false {
            window?.makeKeyAndOrderFront(nil)
            window?.makeFirstResponder(self)
        }
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    /// 遮罩刚显示时用当前鼠标位置（全局屏幕坐标）初始化高亮窗口
    func hover(atScreenPoint point: CGPoint) {
        guard let window else { return }
        updateHover(at: convert(window.convertPoint(fromScreen: point), from: nil))
    }

    private func resetTargets() {
        targets = []
        level = 0
        scrollDistance = 0
    }

    // 只吸附最前方窗口内部的区域。按从小到大的顺序保留嵌套的外框。
    private func updateTargets(at point: CGPoint) {
        let front = windowRects.first { $0.contains(point) }
        let limit = front ?? bounds
        var matches: [CGRect] = []
        for rect in regions where rect.contains(point) && limit.contains(rect) {
            guard !rect.insetBy(dx: -6, dy: -6).contains(limit),
                  matches.last.map({ rect.contains($0) }) ?? true else { continue }
            matches.append(rect)
        }
        if front != nil || !matches.isEmpty { matches.append(limit) }
        if matches != targets {
            targets = matches
            level = 0
            scrollDistance = 0
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard selection == nil, !isDragging, targets.count > 1, event.momentumPhase.isEmpty else { return }
        let delta = event.scrollingDeltaY
        guard delta != 0 else { return }
        if event.hasPreciseScrollingDeltas {
            if event.phase == .began || scrollDistance * delta < 0 { scrollDistance = 0 }
            scrollDistance += delta
            guard abs(scrollDistance) >= 24 else { return }
            scrollDistance = 0
        }
        level = min(max(0, level + (delta > 0 ? 1 : -1)), targets.count - 1)
        needsDisplay = true
    }

    /// 记下光标位置；还没有选区时，高亮光标下的区域或窗口
    private func updateHover(at point: CGPoint) {
        let previous = cursor
        let previousHighlight = highlight
        cursor = point
        if selection == nil, !isDragging { updateTargets(at: point) }
        updateCursor(at: point)
        // 选区定下后鼠标移动不改变画面（放大镜、十字线、窗口高亮都只在框选前出现），
        // 不再每动一下就重画整屏遮罩，否则在工具栏上移动、点击会卡
        guard selection == nil else { return }
        magnifier.show(at: point, in: bounds)
        guard previousHighlight == highlight, let previous else { needsDisplay = true; return }
        guard settings.crosshair else { return }
        for location in [previous, point] {
            setNeedsDisplay(CGRect(x: 0, y: location.y - 2, width: bounds.width, height: 4))
            setNeedsDisplay(CGRect(x: location.x - 2, y: 0, width: 4, height: bounds.height))
        }
    }

    override func mouseDown(with event: NSEvent) {
        // 标注中选区已锁定，选区外的点击不处理
        guard canvas == nil else { return }
        let point = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2, selection?.contains(point) == true {
            purpose == nil ? performDoubleClick() : session?.finish(.confirm)
            return
        }
        if selection == nil { updateTargets(at: point) }
        session?.willBeginSelection(in: self)
        if let selection, let handle = SelectionGeometry.handle(at: point, in: selection) {
            // 按在手柄上：准备调整大小
            activeHandle = handle
            rectBeforeResize = selection
        } else if let selection, selection.contains(point) {
            // 在已有选区内按下：准备移动
            moveOffset = CGPoint(x: point.x - selection.minX, y: point.y - selection.minY)
        } else {
            dragStart = point
        }
    }

    override func mouseDragged(with event: NSEvent) {
        // 工具栏子控件可能转发拖动事件；只有选区自身开始的手势才能改变选区或隐藏工具栏。
        guard isDragging else { return }
        let point = SelectionGeometry.clamp(convert(event.locationInWindow, from: nil), in: bounds)
        cursor = point
        if moveOffset == nil { magnifier.show(at: point, in: bounds) }
        if let handle = activeHandle {
            selection = SelectionGeometry.resize(rectBeforeResize, handle: handle, to: point)
        } else if let offset = moveOffset, let rect = selection {
            let moved = CGRect(origin: CGPoint(x: point.x - offset.x, y: point.y - offset.y), size: rect.size)
            selection = SelectionGeometry.clamp(moved, in: bounds)
        } else if let start = dragStart {
            let rect = SelectionGeometry.rect(from: start, to: point)
            // 单击时手抖动一两个点也会触发拖动；拖出一定距离才算框选，否则保留识别到的窗口，松手时选中它
            guard rect.width > 3 || rect.height > 3 else { return }
            selection = rect
            resetTargets()
        }
        toolbar.isHidden = true
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let wasCreating = dragStart != nil
        defer {
            dragStart = nil
            moveOffset = nil
            activeHandle = nil
            magnifier.isHidden = true
            updateCursor(at: convert(event.locationInWindow, from: nil))
            layoutToolbar()
            needsDisplay = true
        }
        guard wasCreating else { return }
        // 拖动距离很小视为单击：选中当前高亮的区域或窗口，没有候选就选整屏
        if let rect = selection, rect.width > 3, rect.height > 3 { return }
        selection = highlight ?? bounds
    }

    // MARK: - 工具栏和标注

    /// 工具栏放在选区下方右对齐；下方放不下放上方，再放不下放选区内底部
    private func layoutToolbar() {
        guard let selection, !isDragging else {
            toolbar.isHidden = true
            if purpose != nil { confirmBar.isHidden = true }
            return
        }
        // 只框选模式：选区下方放确认条
        if purpose != nil {
            let size = SelectionConfirmBar.size
            var origin = CGPoint(x: selection.maxX - size.width, y: selection.minY - size.height - 6)
            if origin.y < bounds.minY + 4 { origin.y = selection.maxY + 6 }
            if origin.y + size.height > bounds.maxY - 4 { origin.y = selection.minY + 6 }
            origin.x = min(max(origin.x, bounds.minX + 4), bounds.maxX - size.width - 4)
            confirmBar.frame = CGRect(origin: origin, size: size)
            confirmBar.isHidden = false
            return
        }
        // 先定主工具栏的位置（按带样式栏的总高度预留空间），选工具后多出的样式栏往远离选区的方向长，
        // 主工具栏不会因为选了工具而跳走，连续点同一个位置不会点空
        let mainHeight = AnnotationToolbar.mainSize.height
        let fullHeight = mainHeight + AnnotationToolbar.arrowHeight + AnnotationToolbar.styleSize.height
        var mainY = selection.minY - mainHeight - 6
        var styleBelow = true
        if mainY - (fullHeight - mainHeight) < bounds.minY + 4 {
            // 选区下方放不下：放上方，再放不下放选区内底部，样式栏都在主工具栏上面
            styleBelow = false
            mainY = selection.maxY + 6
            if mainY + fullHeight > bounds.maxY - 4 { mainY = selection.minY + 6 }
        }
        let size = toolbar.preferredSize
        var origin = CGPoint(x: selection.maxX - size.width, y: styleBelow ? mainY - (size.height - mainHeight) : mainY)
        origin.x = min(max(origin.x, bounds.minX + 4), bounds.maxX - size.width - 4)
        toolbar.styleBelow = styleBelow
        toolbar.frame = CGRect(origin: origin, size: size)
        toolbar.isHidden = false
    }

    private func handleToolbar(_ action: ToolbarAction) {
        switch action {
        case .selectTool(let tool): select(tool)
        case .styleChanged(let style): canvas?.style = style
        case .undo: canvas?.undo()
        case .save: session?.finish(.save)
        case .pin: session?.finish(.pin)
        case .ocr: session?.finish(.ocr)
        case .scroll: beginScrollingCapture()
        case .cancel: session?.finish(.cancel)
        case .copy: session?.finish(.copy)
        }
        // 点完按钮把键盘焦点拿回来，快捷键才继续有效
        if window?.firstResponder is NSButton { window?.makeFirstResponder(self) }
    }

    /// 选工具：第一次选时创建画布并锁定选区
    private func select(_ tool: AnnotationTool) {
        guard let selection else { return }
        if canvas == nil {
            guard let base = baseImage() else { return }
            let canvas = AnnotationCanvas(frame: selection, baseImage: base)
            canvas.onChange = { [weak self] in self?.refreshUndoState() }
            // 选中已有元素：工具栏回显它的样式，之后改样式就作用到它
            canvas.onSelectionChange = { [weak self, weak canvas] style in
                guard let style else { return }
                self?.toolbar.show(style: style)
                canvas?.style = style
            }
            addSubview(canvas, positioned: .below, relativeTo: toolbar)
            self.canvas = canvas
            refreshUndoState()
        }
        canvas?.tool = tool
        toolbar.select(tool: tool)
        canvas?.style = toolbar.style
        layoutToolbar()
        needsDisplay = true
    }

    private func refreshUndoState() {
        toolbar.setUndoState(canUndo: canvas?.document.canUndo ?? false)
    }

    /// 右键：默认退出截图；关掉“右键点击退出截图”后只取消当前选区
    override func rightMouseDown(with event: NSEvent) {
        if settings.rightClickExit {
            session?.finish(.cancel)
        } else if canvas == nil, selection != nil {
            clearSelection()
        }
    }

    /// 双击选区：按设置里的“双击鼠标左键触发”执行
    private func performDoubleClick() {
        switch settings.doubleClickAction {
        case .none: break
        case .ocr: session?.finish(.ocr)
        case .pin: session?.finish(.pin)
        case .save: session?.finish(.save)
        case .copy: session?.finish(.copy)
        case .saveAndCopy: session?.finish(.saveAndCopy)
        }
    }

    /// 连按两次设置里的修饰键（默认 Option）：保存截图并用指定 App 打开
    override func flagsChanged(with event: NSEvent) {
        let keys: [NSEvent.ModifierFlags] = [.option, .command, .control]
        let target = keys[min(settings.doubleTapModifier, keys.count - 1)]
        let pressed = event.modifierFlags.intersection([.option, .command, .control, .shift])
        guard pressed == target, selection != nil else { return }
        if let last = lastModifierTap, Date().timeIntervalSince(last) < 0.4 {
            lastModifierTap = nil
            session?.finish(.saveAndOpen)
        } else {
            lastModifierTap = Date()
        }
    }

    /// 按位置切换光标样式：手柄上显示调整箭头，选区内显示手形
    private func updateCursor(at point: CGPoint) {
        // 鼠标在工具栏、确认条等浮层上：用普通箭头（画布及其文字输入框除外）
        if !isDragging, let superview, let hit = hitTest(convert(point, to: superview)), hit !== self,
           !(canvas.map { hit.isDescendant(of: $0) } ?? false) {
            NSCursor.arrow.set()
            return
        }
        if let canvas {
            (canvas.tool == .text && canvas.frame.contains(point) ? NSCursor.iBeam : NSCursor.crosshair).set()
            return
        }
        guard let selection, dragStart == nil else { NSCursor.crosshair.set(); return }
        switch SelectionGeometry.handle(at: point, in: selection) {
        case .left, .right: NSCursor.resizeLeftRight.set()
        case .top, .bottom: NSCursor.resizeUpDown.set()
        case .some: NSCursor.crosshair.set()
        case .none: (selection.contains(point) ? NSCursor.openHand : NSCursor.crosshair).set()
        }
    }

    // MARK: - 键盘

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags
        let command = flags.contains(.command)
        // 只框选模式：回车确认、Esc 取消、方向键移动，其他键不处理
        if purpose != nil {
            switch event.keyCode {
            case 36, 76: if selection != nil { session?.finish(.confirm) }
            case 53: session?.finish(.cancel)
            case 123...126: nudge(keyCode: event.keyCode, step: flags.contains(.shift) ? 10 : 1)
            default: break
            }
            return
        }
        // 有选区时先查自定义单键快捷键（默认同 iShot：1~9 工具、空格保存、回车复制）
        if !command, selection != nil,
           let key = ToolShortcuts.key(characters: event.charactersIgnoringModifiers, keyCode: event.keyCode),
           let action = shortcuts.action(forKey: key) {
            perform(action)
            return
        }
        switch (event.keyCode, command) {
        case (53, _): session?.finish(.cancel)                // Esc
        case (36, _), (76, _): session?.finish(.copy)         // 回车（还没有选区时也能用）
        case (8, true): session?.finish(.copy)                // ⌘C
        case (8, false) where selection == nil:
            copyColor(asRGB: flags.contains(.shift))          // 框选前 C / ⇧C 复制颜色
        case (1, true): session?.finish(.save)                // ⌘S
        case (6, true): flags.contains(.shift) ? canvas?.redo() : canvas?.undo()  // ⌘Z / ⇧⌘Z
        case (51, false), (117, false): canvas?.deleteSelection()                  // Delete
        case (123...126, false) where canvas == nil:
            nudge(keyCode: event.keyCode, step: flags.contains(.shift) ? 10 : 1)
        default: super.keyDown(with: event)
        }
    }

    private func perform(_ action: ShortcutAction) {
        if let tool = action.tool { select(tool); return }
        switch action {
        case .save: session?.finish(.save)
        case .copy: session?.finish(.copy)
        case .pin: session?.finish(.pin)
        case .ocr: session?.finish(.ocr)
        case .scroll: beginScrollingCapture()
        default: break
        }
    }

    private func beginScrollingCapture() {
        guard purpose == nil, !isDragging, selection != nil else { return }
        if let canvas, !canvas.exportSnapshot().items.isEmpty {
            HUD.show("请先撤销标注，再开始长截图")
            return
        }
        session?.beginScrolling(in: self)
    }

    /// 方向键移动选区
    private func nudge(keyCode: UInt16, step: CGFloat) {
        guard var rect = selection else { return }
        switch keyCode {
        case 123: rect.origin.x -= step  // ←
        case 124: rect.origin.x += step  // →
        case 125: rect.origin.y -= step  // ↓
        default: rect.origin.y += step   // ↑
        }
        selection = SelectionGeometry.clamp(rect, in: bounds)
        layoutToolbar()
        needsDisplay = true
    }

    /// 复制光标处的颜色并结束截图
    private func copyColor(asRGB: Bool) {
        guard let cursor else { return }
        let size = CGSize(width: frozen.image.width, height: frozen.image.height)
        let pixel = Magnifier.pixel(at: cursor, viewHeight: bounds.height, scale: frozen.scale, imageSize: size)
        guard let color = PixelColor.read(from: frozen.image, x: pixel.x, y: pixel.y) else { return }
        session?.finish(.copyColor(asRGB ? color.rgb : color.hex))
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        // 先清除透明遮罩上的旧十字线和选框，再叠加半透明颜色。
        NSGraphicsContext.current?.cgContext.clear(dirtyRect)
        // 选区以外压暗
        let highlight = selection ?? self.highlight
        let mask = NSBezierPath(rect: bounds)
        if let highlight { mask.append(NSBezierPath(rect: highlight).reversed) }
        NSColor.black.withAlphaComponent(0.35).setFill()
        mask.fill()

        if let highlight {
            NSColor.systemBlue.setStroke()
            let border = NSBezierPath(rect: highlight.insetBy(dx: -1, dy: -1))
            border.lineWidth = selection == nil ? 3 : 1.5
            border.stroke()
        }
        if let selection {
            if dragStart == nil, canvas == nil { drawHandles(for: selection) }
            drawSizeLabel(for: selection)
        }
        // 截图光标辅助十字线：框选前横竖两条线穿过光标
        if settings.crosshair, selection == nil, let cursor {
            NSColor.systemBlue.withAlphaComponent(0.6).setFill()
            CGRect(x: 0, y: cursor.y.rounded() - 0.5, width: bounds.width, height: 1).fill()
            CGRect(x: cursor.x.rounded() - 0.5, y: 0, width: 1, height: bounds.height).fill()
        }
    }

    /// 8 个白底蓝边的小方块
    private func drawHandles(for rect: CGRect) {
        let side: CGFloat = 7
        for handle in ResizeHandle.allCases {
            let center = handle.center(in: rect)
            let square = NSBezierPath(rect: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side))
            NSColor.white.setFill()
            square.fill()
            NSColor.systemBlue.setStroke()
            square.stroke()
        }
    }

    /// 选区左上方显示像素尺寸
    private func drawSizeLabel(for rect: CGRect) {
        let text = "\(Int(rect.width * frozen.scale)) × \(Int(rect.height * frozen.scale))" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                                                    .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attrs)
        var origin = CGPoint(x: rect.minX, y: rect.maxY + 6)
        if origin.y + size.height + 4 > bounds.maxY { origin.y = rect.maxY - size.height - 10 }
        let background = CGRect(x: origin.x, y: origin.y, width: size.width + 12, height: size.height + 4)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: background, xRadius: 4, yRadius: 4).fill()
        text.draw(at: CGPoint(x: origin.x + 6, y: origin.y + 2), withAttributes: attrs)
    }
}
