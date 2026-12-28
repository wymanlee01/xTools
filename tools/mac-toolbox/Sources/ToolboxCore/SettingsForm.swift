import AppKit

/// 所有设置页共用的紧凑表单。内容从顶部排列，长列表自然滚动。
@MainActor
public final class SettingsForm: NSView {
    public static let size = CGSize(width: 644, height: 640)
    private let scroll = NSScrollView()
    private let document = FlippedSettingsDocument()
    private let stack = NSStackView()
    private var targets: [FormAction] = []

    public init(title: String) {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        autoresizingMask = [.width, .height]
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = document
        addSubview(scroll)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = DesignTokens.spacingLG + 2
        stack.detachesHiddenViews = true
        document.addSubview(stack)
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 24, weight: .semibold)
        heading.textColor = .labelColor
        append(heading)
    }

    required init?(coder: NSCoder) { fatalError() }

    public override func layout() {
        super.layout()
        scroll.frame = bounds
        let width = max(300, scroll.contentSize.width - 56)
        stack.setFrameSize(CGSize(width: width, height: stack.frame.height))
        stack.layoutSubtreeIfNeeded()
        let height = stack.fittingSize.height
        document.frame = CGRect(x: 0, y: 0, width: scroll.contentSize.width, height: max(scroll.contentSize.height, height + 48))
        stack.frame = CGRect(x: 28, y: 24, width: width, height: height)
    }

    private func append(_ view: NSView) {
        stack.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    public func section(_ title: String) -> SettingsSection {
        let wrapper = NSStackView()
        wrapper.orientation = .vertical
        wrapper.alignment = .leading
        wrapper.spacing = 8
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .secondaryLabelColor
        wrapper.addArrangedSubview(label)
        let section = SettingsSection()
        wrapper.addArrangedSubview(section)
        section.widthAnchor.constraint(equalTo: wrapper.widthAnchor).isActive = true
        append(wrapper)
        return section
    }

    public func disclosure(_ title: String) -> SettingsSection {
        let wrapper = NSStackView()
        wrapper.orientation = .vertical
        wrapper.alignment = .leading
        wrapper.spacing = 8
        wrapper.detachesHiddenViews = true
        let button = NSButton(title: title, target: nil, action: nil)
        button.isBordered = false
        button.alignment = .left
        button.font = .systemFont(ofSize: 12, weight: .semibold)
        button.imagePosition = .imageLeading
        button.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
        wrapper.addArrangedSubview(button)
        let section = SettingsSection()
        section.isHidden = true
        wrapper.addArrangedSubview(section)
        section.widthAnchor.constraint(equalTo: wrapper.widthAnchor).isActive = true
        bind(button) { [weak self, weak section, weak button] _ in
            guard let section else { return }
            section.isHidden.toggle()
            button?.image = NSImage(systemSymbolName: section.isHidden ? "chevron.right" : "chevron.down", accessibilityDescription: nil)
            self?.needsLayout = true
        }
        append(wrapper)
        return section
    }

    public func replace(with view: NSView) {
        guard let parent = superview else { return }
        view.frame = frame
        view.autoresizingMask = autoresizingMask
        removeFromSuperview()
        parent.addSubview(view)
    }

    private func bind(_ control: NSControl, _ action: @escaping (NSControl) -> Void) {
        let target = FormAction(action)
        control.target = target
        control.action = #selector(FormAction.invoke(_:))
        targets.append(target)
    }
}

@MainActor
public final class SettingsSection: NSStackView {
    private var targets: [FormAction] = []
    private var rowCount = 0

    public init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 0
        edgeInsets = NSEdgeInsets(top: 4, left: 16, bottom: 4, right: 16)
        wantsLayer = true
        layer?.cornerRadius = DesignTokens.cardRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        refreshColors()
    }
    required init?(coder: NSCoder) { fatalError() }
    public override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColors() }
    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            layer?.backgroundColor = (isDark
                ? NSColor.white.withAlphaComponent(0.05)
                : NSColor.controlBackgroundColor.withAlphaComponent(0.75)).cgColor
            layer?.borderColor = NSColor.separatorColor.withAlphaComponent(DesignTokens.increaseContrast ? 0.85 : 0.45).cgColor
        }
    }

    public func row(_ title: String, control: NSView, width: CGFloat = 220, height: CGFloat = 42,
                    subtitle: NSTextField? = nil) {
        if rowCount > 0 {
            let separator = NSBox()
            separator.boxType = .separator
            addArrangedSubview(separator)
            separator.widthAnchor.constraint(equalTo: widthAnchor, constant: -32).isActive = true
            separator.heightAnchor.constraint(equalToConstant: 1).isActive = true
        }
        rowCount += 1
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let caption: NSView
        if let subtitle {
            subtitle.font = .systemFont(ofSize: 11)
            subtitle.lineBreakMode = .byTruncatingTail
            subtitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let labels = NSStackView(views: [label, subtitle])
            labels.orientation = .vertical
            labels.alignment = .leading
            labels.spacing = 3
            caption = labels
        } else {
            caption = label
        }
        let spacer = NSView()
        let row = NSStackView(views: [caption, spacer, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: widthAnchor, constant: -32).isActive = true
        row.heightAnchor.constraint(equalToConstant: height).isActive = true
        control.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    @discardableResult
    public func toggle(_ title: String, value: Bool, onChange: @escaping (Bool) -> Void) -> NSSwitch {
        let control = NSSwitch()
        control.state = value ? .on : .off
        control.controlSize = .small
        control.setAccessibilityLabel(title)
        bind(control) { onChange(($0 as? NSSwitch)?.state == .on) }
        row(title, control: control, width: 36)
        return control
    }

    public func hotkey(_ title: String, value: Hotkey?, onChange: @escaping (Hotkey?) -> Void) {
        let field = HotkeyRecorderField(frame: CGRect(x: 0, y: 0, width: 150, height: 24), hotkey: value)
        field.onChange = onChange
        field.setAccessibilityLabel(title)
        field.heightAnchor.constraint(equalToConstant: 24).isActive = true
        row(title, control: field, width: 150)
    }

    public func popup(_ title: String, options: [String], selected: Int, onChange: @escaping (Int) -> Void) {
        let control = NSPopUpButton()
        control.addItems(withTitles: options)
        control.autoenablesItems = false
        control.selectItem(at: max(0, min(selected, options.count - 1)))
        control.setAccessibilityLabel(title)
        bind(control) { onChange(($0 as? NSPopUpButton)?.indexOfSelectedItem ?? 0) }
        row(title, control: control)
    }

    public func slider(_ title: String, value: Double, range: ClosedRange<Double>, unit: String,
                       enabled: Bool? = nil, onToggle: ((Bool) -> Void)? = nil, onChange: @escaping (Double) -> Void) {
        let valueLabel = NSTextField(labelWithString: "\(Int(value)) \(unit)")
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let slider = NSSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound, target: nil, action: nil)
        slider.controlSize = .small
        slider.isContinuous = true
        slider.setAccessibilityLabel(title)
        slider.isEnabled = enabled ?? true
        bind(slider) { sender in
            let value = (sender as? NSSlider)?.doubleValue.rounded() ?? 0
            valueLabel.stringValue = "\(Int(value)) \(unit)"
            onChange(value)
        }
        var views: [NSView] = [slider, valueLabel]
        if let enabled {
            let toggle = NSSwitch()
            toggle.controlSize = .small
            toggle.state = enabled ? .on : .off
            toggle.setAccessibilityLabel("启用\(title)")
            toggle.widthAnchor.constraint(equalToConstant: 32).isActive = true
            bind(toggle) { control in
                let isOn = (control as? NSSwitch)?.state == .on
                slider.isEnabled = isOn
                onToggle?(isOn)
            }
            views.insert(toggle, at: 0)
        }
        let group = NSStackView(views: views)
        group.orientation = .horizontal
        group.spacing = 8
        group.alignment = .centerY
        row(title, control: group)
    }

    public func button(_ title: String, actionTitle: String, action: @escaping () -> Void) {
        row(title, control: actions([(actionTitle, action)]), width: 120)
    }

    public func actions(_ items: [(String, () -> Void)]) -> NSStackView {
        let buttons: [NSView] = items.map { title, action in
            let button = NSButton(title: title, target: nil, action: nil)
            button.bezelStyle = .rounded
            bind(button) { _ in action() }
            return button
        }
        let group = NSStackView(views: buttons)
        group.orientation = .horizontal
        group.alignment = .centerY
        group.distribution = .fillEqually
        group.spacing = 6
        return group
    }

    public func text(_ title: String, value: String, color: NSColor = .secondaryLabelColor) {
        let label = NSTextField(labelWithString: value)
        label.textColor = color
        label.alignment = .right
        label.lineBreakMode = .byTruncatingMiddle
        label.toolTip = value
        row(title, control: label)
    }

    public func folder(_ title: String, path: String, askEachTime: Bool, onChange: @escaping (String?, Bool) -> Void) {
        let popup = NSPopUpButton()
        popup.addItems(withTitles: [FileManager.default.displayName(atPath: path), "保存时询问", "选择文件夹…"])
        popup.selectItem(at: askEachTime ? 1 : 0)
        popup.toolTip = path
        popup.setAccessibilityLabel(title)
        var previousIndex = askEachTime ? 1 : 0
        var currentPath = path
        bind(popup) { _ in
            let index = popup.indexOfSelectedItem
            guard index == 2 else { previousIndex = index; onChange(nil, index == 1); return }
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.directoryURL = URL(fileURLWithPath: currentPath)
            guard panel.runModal() == .OK, let url = panel.url else { popup.selectItem(at: previousIndex); return }
            currentPath = url.path
            previousIndex = 0
            popup.item(at: 0)?.title = FileManager.default.displayName(atPath: url.path)
            popup.toolTip = url.path
            popup.selectItem(at: 0)
            onChange(url.path, false)
        }
        row(title, control: popup)
    }

    public func checks(_ title: String, options: [String], values: [Bool], onChange: @escaping (Int, Bool) -> Void) {
        var rows: [[NSView]] = []
        for (index, name) in options.enumerated() {
            let button = NSButton(checkboxWithTitle: name, target: nil, action: nil)
            button.state = values.indices.contains(index) && values[index] ? .on : .off
            button.font = .systemFont(ofSize: 12)
            bind(button) { onChange(index, ($0 as? NSButton)?.state == .on) }
            if index % 3 == 0 { rows.append([]) }
            rows[rows.count - 1].append(button)
        }
        for index in rows.indices {
            while rows[index].count < 3 { rows[index].append(NSGridCell.emptyContentView) }
        }
        let grid = NSGridView(views: rows)
        grid.columnSpacing = 12
        grid.rowSpacing = 8
        row(title, control: grid, width: 340, height: CGFloat(max(1, rows.count)) * 25 + 12)
    }

    private func bind(_ control: NSControl, _ action: @escaping (NSControl) -> Void) {
        let target = FormAction(action)
        control.target = target
        control.action = #selector(FormAction.invoke(_:))
        targets.append(target)
    }
}

private final class FlippedSettingsDocument: NSView { override var isFlipped: Bool { true } }
private final class FormAction: NSObject {
    let action: (NSControl) -> Void
    init(_ action: @escaping (NSControl) -> Void) { self.action = action }
    @objc func invoke(_ sender: NSControl) { action(sender) }
}

public struct SettingsChoice {
    public let id: String
    public let title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}

extension SettingsForm {
    /// 低频列表放在独立管理窗口中；取消不会写回设置。
    public static func chooseItems(title: String, choices: [SettingsChoice], selected: Set<String>,
                                   add: (() -> [SettingsChoice])? = nil) -> Set<String>? {
        var choices = choices
        var selected = selected
        while true {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = title
            alert.addButton(withTitle: "完成")
            alert.addButton(withTitle: "取消")
            if add != nil { alert.addButton(withTitle: "添加…") }
            let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 440, height: 240))
            scroll.hasVerticalScroller = true
            let document = FlippedSettingsDocument(frame: CGRect(x: 0, y: 0, width: 420, height: CGFloat(max(1, choices.count)) * 28))
            var buttons: [NSButton] = []
            for (index, choice) in choices.enumerated() {
                let button = NSButton(checkboxWithTitle: choice.title, target: nil, action: nil)
                button.frame = CGRect(x: 4, y: CGFloat(index) * 28, width: 412, height: 24)
                button.lineBreakMode = .byTruncatingMiddle
                button.toolTip = choice.title
                button.state = selected.contains(choice.id) ? .on : .off
                document.addSubview(button)
                buttons.append(button)
            }
            if choices.isEmpty {
                let label = NSTextField(labelWithString: "暂无项目")
                label.textColor = .secondaryLabelColor
                label.frame = CGRect(x: 4, y: 4, width: 400, height: 22)
                document.addSubview(label)
            }
            scroll.documentView = document
            alert.accessoryView = scroll
            let result = alert.runModal()
            if result == .alertSecondButtonReturn { return nil }
            selected = Set(choices.enumerated().filter { buttons[$0.offset].state == .on }.map { $0.element.id })
            if result == .alertFirstButtonReturn { return selected }
            if let added = add?() {
                for choice in added {
                    if !choices.contains(where: { $0.id == choice.id }) { choices.append(choice) }
                    selected.insert(choice.id)
                }
            }
        }
    }

    public static func editIgnoredApps(_ current: [String]) -> [String]? {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier)
        let ids = Array(Set(current + running)).sorted()
        let commonNames = ["com.1password.1password": "1Password", "com.agilebits.onepassword7": "1Password 7",
                           "com.bitwarden.desktop": "Bitwarden", "com.lastpass.LastPass": "LastPass"]
        let choices = ids.map { id -> SettingsChoice in
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
                .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? commonNames[id] ?? id
            return SettingsChoice(id: id, title: name)
        }
        return chooseItems(title: "忽略的应用", choices: choices, selected: Set(current)) {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowsMultipleSelection = true
            guard panel.runModal() == .OK else { return [] }
            return panel.urls.compactMap { url in
                guard let id = Bundle(url: url)?.bundleIdentifier else { return nil }
                return SettingsChoice(id: id, title: FileManager.default.displayName(atPath: url.path))
            }
        }?.sorted()
    }
}
