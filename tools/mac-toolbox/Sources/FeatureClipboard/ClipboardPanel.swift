import AppKit

/// 粘贴板面板，样式参考 PasteNow 官网截图：在鼠标旁弹出、上下玻璃栏；
/// 顶栏（固定按钮、搜索框、设置齿轮）+ 胶囊分类标签 + 卡片列表 + 底栏条数
/// 不抢焦点（粘贴时目标应用仍在前台）
/// 操作：输入即搜索；↑↓ 选择；回车粘贴，⇧回车粘贴为纯文本；⌘1~9 直接粘贴第几条；
///      空格（搜索框为空时）预览；⌘P 收藏；⌘⌫ 删除；Esc 关闭；右键更多操作
@MainActor
final class ClipboardPanel: NSPanel, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    /// 默认大小（用户调过大小后按记住的来）
    static let defaultSize = CGSize(width: 320, height: 560)
    /// 离屏幕边缘、离鼠标的距离
    static let margin: CGFloat = 8

    // 事件交给模块处理
    var onPaste: ((ClipItem, _ plainText: Bool) -> Void)?
    var onCopy: ((ClipItem) -> Void)?
    var onTogglePin: ((ClipItem) -> Void)?
    var onDelete: ((ClipItem) -> Void)?
    var onPinToScreen: ((ClipItem) -> Void)?
    var onClearAll: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    /// 记住用户调整后的大小（存在设置里，字符串格式同 NSStringFromSize）
    var savedSize: (() -> String?)?
    var saveSize: ((String) -> Void)?

    private let store: ClipStore
    private var rows: [ClipItem] = []
    private var filter = ClipFilter.all
    private let search = NSSearchField()
    private let tabs = PillTabs(titles: ClipFilter.allCases.map(\.title))
    private let table = NSTableView()
    private static let headerHeight: CGFloat = 88
    private static let footerHeight: CGFloat = 32
    private let emptyLabel = NSTextField(labelWithString: "还没有记录")
    private let countLabel = NSTextField(labelWithString: "")
    private var pinButton: NSButton!
    /// 固定面板：点到别处也不收起
    private var keepOpen = false
    private var localMonitor: Any?
    private var outsideMonitor: Any?
    private let resizeGrip = ClipboardResizeGrip(frame: .zero)
    private var searchUpdate: Task<Void, Never>?
    private var pendingKeys: [(ClipboardPanel) -> Void] = []
    private lazy var preview = ClipPreviewPanel()

    init(store: ClipStore) {
        self.store = store
        super.init(contentRect: CGRect(origin: .zero, size: Self.defaultSize),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        // 按住顶栏或空白处可拖动，边缘可调大小
        isMovableByWindowBackground = true
        minSize = CGSize(width: 280, height: 360)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        delegate = self
        buildLayout()
    }

    override var canBecomeKey: Bool { true }

    // MARK: - 显示 / 隐藏

    /// 打开面板：在鼠标旁边弹出，大小按用户上次调整的来，淡入显示
    func show() {
        search.stringValue = ""
        reload(resetSelection: true)
        let mouse = NSEvent.mouseLocation
        let visible = Self.screen(containing: mouse)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var size = Self.defaultSize
        if let saved = savedSize?().map(NSSizeFromString), saved.width > 0, saved.height > 0 { size = saved }
        setFrame(Self.frame(near: mouse, size: size, in: visible), display: false)
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !isVisible { alphaValue = animate ? 0 : 1 }
        present()
        guard animate else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.11
            animator().alphaValue = 1
        }
    }

    private func present() {
        makeKeyAndOrderFront(nil)
        makeFirstResponder(search)
        startMonitoring()
    }

    /// 鼠标所在的屏幕
    private static func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
    }

    /// 面板放在鼠标右下方（左上角挨着鼠标）；
    /// 右边放不下就放到鼠标左边，下边放不下就放到鼠标上方，最后整个收进屏幕可用区域
    static func frame(near mouse: CGPoint, size: CGSize, in visible: CGRect) -> CGRect {
        let w = min(size.width, visible.width - margin * 2)
        let h = min(size.height, visible.height - margin * 2)
        var x = mouse.x + margin
        if x + w > visible.maxX - margin { x = mouse.x - margin - w }
        var y = mouse.y - margin - h
        if y < visible.minY + margin { y = mouse.y + margin }
        x = min(max(x, visible.minX + margin), visible.maxX - margin - w)
        y = min(max(y, visible.minY + margin), visible.maxY - margin - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// 用户调整大小后记住，下次按这个大小弹出
    func windowDidEndLiveResize(_ notification: Notification) {
        saveSize?(NSStringFromSize(frame.size))
    }

    func hide() {
        searchUpdate?.cancel()
        searchUpdate = nil
        pendingKeys.removeAll()
        preview.orderOut(nil)
        stopMonitoring()
        orderOut(nil)
    }

    // 非激活面板在调整边界时可能暂时失去键盘焦点。只响应实际的外部点击。
    func dismissIfOutside(_ point: CGPoint) {
        guard !keepOpen, !inLiveResize, !resizeGrip.isDragging,
              !frame.insetBy(dx: -6, dy: -6).contains(point),
              !(preview.isVisible && preview.frame.contains(point)) else { return }
        hide()
    }

    /// 历史变化后刷新列表，尽量保持选中项
    func reload(resetSelection: Bool = false) {
        searchUpdate?.cancel()
        searchUpdate = nil
        if resetSelection { pendingKeys.removeAll() }
        let query = search.stringValue
        let snapshot = store.items
        let category = filter
        if query.isEmpty {
            apply(store.filtered(category, query: ""), resetSelection: resetSelection)
            return
        }
        // 脱离主线程扫描值快照，取消时连同正在扫描的任务一起终止。
        searchUpdate = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
            let worker = Task.detached(priority: .userInitiated) {
                ClipStore.search(snapshot, filter: category, query: query, cancelled: { Task.isCancelled })
            }
            let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, let self, let result else { return }
            self.searchUpdate = nil
            self.apply(result, resetSelection: resetSelection)
        }
    }

    private func apply(_ result: [ClipItem], resetSelection: Bool) {
        let selectedID = resetSelection ? nil : selectedItem?.id
        rows = result
        table.reloadData()
        let index = selectedID.flatMap { id in rows.firstIndex { $0.id == id } } ?? 0
        if !rows.isEmpty { select(index) } else { preview.orderOut(nil) }
        emptyLabel.isHidden = !rows.isEmpty
        emptyLabel.stringValue = store.items.isEmpty ? "还没有记录，复制点东西试试" : "没有匹配的记录"
        countLabel.stringValue = "\(rows.count) 条"
        let keys = pendingKeys
        pendingKeys.removeAll()
        for key in keys {
            guard isVisible, searchUpdate == nil else { break }
            key(self)
        }
    }

    private func whenReady(_ action: @escaping (ClipboardPanel) -> Void) {
        if searchUpdate != nil { pendingKeys.append(action) } else { action(self) }
    }

    private func select(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        if table.selectedRow != index {
            table.selectRowIndexes([index], byExtendingSelection: false)
        } else if preview.isVisible {
            preview.show(rows[index], store: store, beside: self)
        }
        table.scrollRowToVisible(index)
    }

    private var selectedItem: ClipItem? {
        rows.indices.contains(table.selectedRow) ? rows[table.selectedRow] : nil
    }

    // MARK: - 布局

    private func buildLayout() {
        let w = Self.defaultSize.width, h = Self.defaultSize.height
        let root = ClipboardBackground(frame: CGRect(x: 0, y: 0, width: w, height: h))
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.cornerRadius = 14
        root.layer?.masksToBounds = true
        contentView = root

        // 卡片列表
        let scroll = OverlayScrollView(frame: root.bounds)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        // 让卡片在两条玻璃栏下面滚动，同时给首尾行和滚动条留出空间。
        scroll.automaticallyAdjustsContentInsets = false
        let insets = NSEdgeInsets(top: Self.headerHeight + 4, left: 0, bottom: Self.footerHeight + 4, right: 0)
        scroll.contentInsets = insets
        scroll.scrollerInsets = .init()
        scroll.autoresizingMask = [.width, .height]
        let column = NSTableColumn(identifier: .init("item"))
        column.resizingMask = .autoresizingMask
        column.width = w
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .plain
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .regular
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.menu = NSMenu()
        table.menu?.delegate = self
        scroll.documentView = table
        root.addSubview(scroll)

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.frame = CGRect(x: 0, y: h / 2 - 10, width: w, height: 20)
        emptyLabel.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        root.addSubview(emptyLabel)

        let header = addGlassBar(to: root, height: Self.headerHeight, atTop: true)
        // 顶栏：固定按钮 | 搜索框 | 设置齿轮
        pinButton = iconButton("pin", tip: "固定面板（点别处不收起）", action: #selector(togglePinPanel))
        pinButton.frame = CGRect(x: 10, y: Self.headerHeight - 40, width: 26, height: 26)
        pinButton.autoresizingMask = [.minYMargin]
        header.addSubview(pinButton)
        let gear = iconButton("gearshape", tip: "粘贴板设置", action: #selector(openSettings))
        gear.frame = CGRect(x: w - 36, y: Self.headerHeight - 40, width: 26, height: 26)
        gear.autoresizingMask = [.minXMargin, .minYMargin]
        header.addSubview(gear)
        search.frame = CGRect(x: 40, y: Self.headerHeight - 40, width: w - 80, height: 26)
        search.placeholderString = "输入以搜索…"
        search.delegate = self
        search.focusRingType = .none
        search.autoresizingMask = [.width, .minYMargin]
        header.addSubview(search)

        // 胶囊分类标签
        tabs.frame.origin = CGPoint(x: 12, y: Self.headerHeight - 76)
        tabs.autoresizingMask = [.minYMargin]
        tabs.onSelect = { [weak self] index in
            self?.filter = ClipFilter(rawValue: index) ?? .all
            self?.reload(resetSelection: true)
        }
        header.addSubview(tabs)

        let footer = addGlassBar(to: root, height: Self.footerHeight, atTop: false)
        countLabel.font = .systemFont(ofSize: 11)
        countLabel.textColor = .labelColor
        countLabel.alignment = .center
        countLabel.frame = CGRect(x: 0, y: (Self.footerHeight - 14) / 2, width: w, height: 14)
        countLabel.autoresizingMask = [.width]
        footer.addSubview(countLabel)

        resizeGrip.frame = CGRect(x: w - 32, y: 0, width: 32, height: Self.footerHeight)
        resizeGrip.autoresizingMask = [.minXMargin, .maxYMargin]
        resizeGrip.toolTip = "拖动调整窗口大小"
        resizeGrip.onFinish = { [weak self] size in self?.saveSize?(NSStringFromSize(size)) }
        root.addSubview(resizeGrip)
    }

    private func addGlassBar(to root: NSView, height: CGFloat, atTop: Bool) -> NSView {
        let frame = CGRect(x: 0, y: atTop ? root.bounds.height - height : 0,
                           width: root.bounds.width, height: height)
        let controls = ClipboardBarContent(frame: CGRect(origin: .zero, size: frame.size))
        controls.autoresizingMask = [.width, .height]
        let bar: NSView
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: frame)
            glass.cornerRadius = 0
            glass.style = .regular
            glass.contentView = controls
            bar = glass
        } else {
            bar = blurBar(frame: frame, controls: controls)
        }
        #else
        bar = blurBar(frame: frame, controls: controls)
        #endif
        bar.autoresizingMask = [.width, atTop ? .minYMargin : .maxYMargin]
        root.addSubview(bar)
        return controls
    }

    private func blurBar(frame: CGRect, controls: NSView) -> NSView {
        let effect = NSVisualEffectView(frame: frame)
        effect.blendingMode = .withinWindow
        effect.material = .headerView
        effect.state = .active
        effect.addSubview(controls)
        return effect
    }

    private func iconButton(_ symbol: String, tip: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        let button = NSButton(image: image ?? NSImage(), target: self, action: action)
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = tip
        return button
    }

    @objc private func togglePinPanel() {
        keepOpen.toggle()
        pinButton.image = NSImage(systemSymbolName: keepOpen ? "pin.fill" : "pin", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        pinButton.contentTintColor = keepOpen ? .controlAccentColor : .secondaryLabelColor
    }

    @objc private func openSettings() {
        hide()
        onOpenSettings?()
    }

    @objc private func doubleClicked() {
        if searchUpdate == nil, let item = selectedItem { onPaste?(item, false) }
    }

    func controlTextDidChange(_ obj: Notification) {
        reload(resetSelection: true)
    }

    // MARK: - 键盘

    /// 搜索框里的方向键、回车、Esc
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)):
            whenReady { $0.select(max(0, $0.table.selectedRow - 1)) }
        case #selector(NSResponder.moveDown(_:)):
            whenReady { $0.select(min($0.rows.count - 1, $0.table.selectedRow + 1)) }
        case #selector(NSResponder.insertNewline(_:)):
            let plain = NSEvent.modifierFlags.contains(.shift)
            whenReady { panel in
                if let item = panel.selectedItem { panel.onPaste?(item, plain) }
            }
        case #selector(NSResponder.cancelOperation(_:)): hide()
        default: return false
        }
        return true
    }

    private func startMonitoring() {
        stopMonitoring()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] event in
            self?.dismissIfOutside(event.locationInWindow)
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard let self else { return event }
            if event.type != .keyDown {
                if let window = event.window, window !== self, window !== self.preview {
                    self.dismissIfOutside(window.convertPoint(toScreen: event.locationInWindow))
                }
                return event
            }
            guard self.isKeyWindow || self.preview.isKeyWindow else { return event }
            return self.handleShortcut(event) ? nil : event
        }
    }

    private func stopMonitoring() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        localMonitor = nil
        outsideMonitor = nil
    }

    private func handleShortcut(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let char = event.charactersIgnoringModifiers ?? ""
        if flags == .command, let digit = Int(char), (1...9).contains(digit) {
            whenReady { panel in
                if panel.rows.indices.contains(digit - 1) { panel.onPaste?(panel.rows[digit - 1], false) }
            }
            return true
        }
        if searchUpdate != nil {
            if flags == .command && (char.lowercased() == "p" || event.keyCode == 51 ||
                (char.lowercased() == "c" && search.currentEditor()?.selectedRange.length ?? 0 == 0)) {
                whenReady { _ = $0.handleShortcut(event) }
                return true
            }
            return false
        }
        guard let item = selectedItem else { return false }
        switch (flags, char.lowercased(), event.keyCode) {
        case ([.command], "p", _): onTogglePin?(item); return true
        case ([.command], _, 51): onDelete?(item); return true
        case ([.command], "c", _) where search.currentEditor()?.selectedRange.length ?? 0 == 0:
            onCopy?(item); return true
        case ([], " ", _) where search.stringValue.isEmpty:
            preview.isVisible ? preview.orderOut(nil) : preview.show(item, store: store, beside: self)
            return true
        case ([], _, 53) where preview.isVisible:
            preview.orderOut(nil); return true
        default: return false
        }
    }

    // MARK: - 列表

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        ClipCardView.rowHeight
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: ClipCardView.reuseID, owner: self) as? ClipCardView
            ?? ClipCardView(width: tableColumn?.width ?? Self.defaultSize.width)
        cell.configure(rows[row], store: store)
        cell.isSelected = row == tableView.selectedRow
        return cell
    }

    /// 不画系统选中底色，选中由卡片描边表示
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        ClipRowView()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        refreshSelectionBorders()
        if preview.isVisible, let item = selectedItem { preview.show(item, store: store, beside: self) }
    }

    /// 新出现的行也要按选中状态描边
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        (rowView.view(atColumn: 0) as? ClipCardView)?.isSelected = rowView.isSelected
    }

    /// 选中的卡片强调色描边，其余去掉
    private func refreshSelectionBorders() {
        table.enumerateAvailableRowViews { rowView, _ in
            (rowView.view(atColumn: 0) as? ClipCardView)?.isSelected = rowView.isSelected
        }
    }
}

// MARK: - 右键菜单

extension ClipboardPanel: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = table.clickedRow
        guard searchUpdate == nil, rows.indices.contains(row) else { return }
        let item = rows[row]
        func add(_ title: String, enabled: Bool = true, _ action: @escaping () -> Void) {
            let menuItem = ClipMenuItem(title: title, handler: action)
            menuItem.isEnabled = enabled
            menu.addItem(menuItem)
        }
        add("粘贴") { [weak self] in self?.onPaste?(item, false) }
        add("粘贴为纯文本", enabled: item.kind == .text) { [weak self] in self?.onPaste?(item, true) }
        add("拷贝") { [weak self] in self?.onCopy?(item) }
        add(item.pinned ? "取消收藏" : "收藏") { [weak self] in self?.onTogglePin?(item) }
        add("贴到屏幕", enabled: item.kind == .image) { [weak self] in self?.onPinToScreen?(item) }
        if item.kind == .files {
            add("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting(item.filePaths.map { URL(fileURLWithPath: $0) }) }
        }
        menu.addItem(.separator())
        add("删除") { [weak self] in self?.onDelete?(item) }
        add("清空历史（保留收藏）…") { [weak self] in self?.onClearAll?() }
    }
}

/// 菜单项事件转闭包
final class ClipMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}

// MARK: - 预览

/// 空格预览：在面板旁边显示完整文字或大图
@MainActor
final class ClipPreviewPanel: NSPanel {
    private let textView = NSTextView()
    private let imageView = NSImageView()
    private var previewID: UUID?
    private let richTextQueue = DispatchQueue(label: "xTools.clipboard.preview", qos: .userInitiated)
    private let scroll = NSScrollView()

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 460, height: 560),
                   styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel, .utilityWindow], backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        level = .floating
        let root = NSVisualEffectView(frame: CGRect(x: 0, y: 0, width: 460, height: 560))
        root.material = .popover
        root.autoresizingMask = [.width, .height]
        root.wantsLayer = true
        root.layer?.cornerRadius = 14
        root.layer?.masksToBounds = true
        contentView = root
        scroll.frame = root.bounds.insetBy(dx: 12, dy: 12)
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        textView.isEditable = false
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 13)
        textView.frame = CGRect(origin: .zero, size: scroll.contentSize)
        textView.autoresizingMask = [.width]
        scroll.documentView = textView
        root.addSubview(scroll)
        imageView.frame = root.bounds.insetBy(dx: 12, dy: 12)
        imageView.autoresizingMask = [.width, .height]
        imageView.imageScaling = .scaleProportionallyUpOrDown
        root.addSubview(imageView)
    }

    func show(_ item: ClipItem, store: ClipStore, beside panel: NSWindow) {
        previewID = item.id
        imageView.identifier = nil
        let isImage = item.kind == .image
        scroll.isHidden = isImage
        imageView.isHidden = !isImage
        if isImage {
            imageView.image = nil
            if let url = store.imageURL(for: item) { ClipThumbnailLoader.shared.load(url, into: imageView, maxPixels: 1400) }
        } else {
            textView.string = item.kind == .files ? item.filePaths.joined(separator: "\n") : item.text
            if let url = store.rtfURL(for: item) {
                richTextQueue.async { [weak self, id = item.id] in
                    guard let data = try? Data(contentsOf: url),
                          let rich = NSAttributedString(rtf: data, documentAttributes: nil) else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.isVisible, self.previewID == id else { return }
                        self.textView.textStorage?.setAttributedString(rich)
                    }
                }
            }
        }
        // 放在面板右侧，放不下就放左侧
        let screen = panel.screen?.visibleFrame ?? .zero
        var x = panel.frame.maxX + 8
        if x + frame.width > screen.maxX { x = panel.frame.minX - frame.width - 8 }
        let width = min(frame.width, screen.width - 16), height = min(frame.height, screen.height - 16)
        x = min(max(x, screen.minX + 8), screen.maxX - width - 8)
        let y = min(max(panel.frame.maxY - height, screen.minY + 8), screen.maxY - height - 8)
        setFrame(CGRect(x: x, y: y, width: width, height: height), display: true)
        orderFront(nil)
    }
}

private final class ClipboardBarContent: NSView {
    override var mouseDownCanMoveWindow: Bool { true }
}

/// 使用稳定的列表底色，避免桌面背景与两层玻璃叠加后降低文字对比度。
private final class ClipboardBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
    override var mouseDownCanMoveWindow: Bool { true }
}

/// 始终用浮动滚动条的列表：系统设成“始终显示滚动条”或接了鼠标时，
/// 普通滚动条会占掉右边一条，卡片右边距就比左边宽；浮动滚动条叠在卡片右侧空位上，不占宽度
final class OverlayScrollView: NSScrollView {
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }
}
