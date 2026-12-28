import AppKit
import ToolboxCore

/// 卡片的显示样式：按内容决定（同 PasteNow 官网截图里的效果）
public enum ClipCardStyle: Equatable {
    /// 普通文字、文件
    case plain
    /// 颜色值（#RRGGBB）：卡片直接铺成这个颜色
    case color(red: Double, green: Double, blue: Double)
    /// 代码：黑底等宽字体
    case code
    /// 图片：显示缩略图
    case image

    public static func detect(_ item: ClipItem) -> ClipCardStyle {
        switch item.kind {
        case .image: return .image
        case .files: return .plain
        case .text: break
        }
        let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // #RRGGBB 或 RRGGBB
        let hex = text.hasPrefix("#") ? String(text.dropFirst()) : text
        if hex.count == 6, let value = Int(hex, radix: 16) {
            return .color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                          blue: Double(value & 0xFF) / 255)
        }
        // 代码：常见的语法特征
        let markers = ["{", "}", "def ", "func ", "class ", "import ", "return ", "=>", "();", "SELECT ", "select ",
                       "const ", "let ", "var ", "public ", "#include", "</"]
        if markers.contains(where: text.contains) { return .code }
        return .plain
    }
}

/// 列表里的一张卡片：左边来源应用图标，中间内容，右上时间，右下收藏星标
/// 卡片之间留空，选中时强调色描边
@MainActor
final class ClipCardView: NSTableCellView {
    /// 所有卡片一样高（同 PasteNow）：卡片 80 + 间距 10
    static let rowHeight: CGFloat = 90
    static let spacing: CGFloat = 10
    /// 卡片左右边距一样宽；右边距正好放下浮动滚动条（宽 17），滚动条不压卡片（同 PasteNow）
    static let sideMargin: CGFloat = 17

    private let card = NSView()
    private var style: ClipCardStyle = .plain
    private let icon = NSImageView()
    private let thumb = NSImageView()
    private let text = NSTextField(wrappingLabelWithString: "")
    private let time = ClipCardView.label("", color: .secondaryLabelColor)
    private let badge = ClipCardView.label("★", color: .systemYellow, weight: .semibold)
    static let reuseID = NSUserInterfaceItemIdentifier("ClipCard")
    var isSelected = false { didSet { if oldValue != isSelected { updateBorder() } } }

    init(width: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: Self.rowHeight))
        identifier = Self.reuseID
        card.frame = bounds.insetBy(dx: Self.sideMargin, dy: Self.spacing / 2)
        card.autoresizingMask = [.width, .height]
        card.wantsLayer = true
        card.layer?.cornerRadius = DesignTokens.cardRadius
        card.layer?.cornerCurve = .continuous
        addSubview(card)
        let w = card.bounds.width, h = card.bounds.height
        icon.frame = CGRect(x: 14, y: (h - 26) / 2, width: 26, height: 26)
        icon.imageScaling = .scaleProportionallyUpOrDown
        thumb.imageScaling = .scaleProportionallyDown
        thumb.frame = CGRect(x: 50, y: 12, width: w - 100, height: h - 24)
        thumb.autoresizingMask = [.width]
        text.maximumNumberOfLines = 3
        text.lineBreakMode = .byTruncatingTail
        text.cell?.truncatesLastVisibleLine = true
        time.frame = CGRect(x: w - 90, y: h - 20, width: 80, height: 13)
        badge.frame = CGRect(x: w - 90, y: 7, width: 80, height: 13)
        for label in [time, badge] {
            label.alignment = .right
            label.autoresizingMask = [.minXMargin]
        }
        for child in [icon, thumb, text, time, badge] as [NSView] { card.addSubview(child) }
    }

    override func layout() {
        super.layout()
        guard !text.isHidden else { return }
        let width = max(1, card.bounds.width - 100)
        if text.preferredMaxLayoutWidth != width { text.preferredMaxLayoutWidth = width }
        let height = min(ceil(text.fittingSize.height), 52)
        let frame = CGRect(x: 50, y: (card.bounds.height - height) / 2, width: width, height: height)
        if text.frame != frame { text.frame = frame }
    }

    func configure(_ item: ClipItem, store: ClipStore) {
        style = ClipCardStyle.detect(item)
        card.layer?.backgroundColor = backgroundColor.cgColor
        icon.image = Self.icon(for: item)
        // 复用后旧缩略图的迟到回调必须失效。
        thumb.identifier = nil
        thumb.image = nil
        thumb.isHidden = style != .image
        text.isHidden = !thumb.isHidden
        if style == .image, let url = store.imageURL(for: item) {
            ClipThumbnailLoader.shared.load(url, into: thumb)
        }
        text.stringValue = text.isHidden ? "" : String(Self.display(item).prefix(512))
        text.font = style == .code ? .monospacedSystemFont(ofSize: 12, weight: .regular) : .systemFont(ofSize: 13)
        text.textColor = foregroundColor
        time.stringValue = Self.timeText(item.date)
        time.textColor = foregroundColor.withAlphaComponent(0.5)
        badge.isHidden = !item.pinned
        needsLayout = true
        toolTip = [item.sourceName, item.origin.map { ["screenshot": "来自截图", "pin": "来自贴图", "ocr": "来自 OCR"][$0] ?? $0 }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateBorder() {
        card.layer?.borderWidth = isSelected ? 1.5 : 0
        card.layer?.borderColor = NSColor.controlAccentColor.cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        card.layer?.backgroundColor = backgroundColor.cgColor
        time.textColor = foregroundColor.withAlphaComponent(0.5)
        updateBorder()
    }

    /// 普通卡片使用与列表底色区分的中性色。
    private var backgroundColor: NSColor {
        switch style {
        case .color(let r, let g, let b): return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
        case .code: return NSColor(white: 0.08, alpha: 1)
        default:
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return dark ? NSColor(white: 0.085, alpha: 1) : NSColor(white: 0.95, alpha: 1)
        }
    }

    /// 文字颜色：深底用白字，颜色卡按亮度选黑白
    private var foregroundColor: NSColor {
        switch style {
        case .color(let r, let g, let b): return 0.299 * r + 0.587 * g + 0.114 * b > 0.6 ? .black : .white
        case .code: return NSColor(white: 0.92, alpha: 1)
        default: return .labelColor
        }
    }

    private static func display(_ item: ClipItem) -> String {
        item.kind == .text ? item.text.trimmingCharacters(in: .whitespacesAndNewlines) : item.summary
    }

    private static func label(_ text: String, color: NSColor, weight: NSFont.Weight = .regular) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 10, weight: weight)
        label.textColor = color
        return label
    }

    /// 今天显示 “14:43”，更早显示 “2024/5/10”（同 PasteNow）
    private static func formatter(_ format: String) -> DateFormatter {
        let value = DateFormatter()
        value.dateFormat = format
        return value
    }
    private static let today = formatter("HH:mm")
    private static let earlier = formatter("yyyy/M/d")
    private static let icons = NSCache<NSString, NSImage>()

    static func timeText(_ date: Date) -> String {
        (Calendar.current.isDateInToday(date) ? today : earlier).string(from: date)
    }

    private static func icon(for item: ClipItem) -> NSImage {
        if let id = item.sourceBundleID {
            if let image = icons.object(forKey: id as NSString) { return image }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let image = NSWorkspace.shared.icon(forFile: url.path)
                icons.countLimit = 64
                icons.setObject(image, forKey: id as NSString)
                return image
            }
        }
        let symbol = ["text": "doc.text", "image": "photo", "files": "folder"][item.kind.rawValue] ?? "doc"
        return NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage()
    }
}

/// 行视图不画系统的选中底色，选中效果由卡片描边表示
final class ClipRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {}
    override func drawBackground(in dirtyRect: NSRect) {}
}

/// 顶部的胶囊标签（全部 / 文字 / 图片 / 文件 / 收藏），选中指示器带滑动过渡动画
final class PillTabs: NSView {
    var onSelect: ((Int) -> Void)?
    private var buttons: [NSButton] = []
    private let indicator = NSView()
    private(set) var selected = 0

    init(titles: [String]) {
        super.init(frame: .zero)
        indicator.wantsLayer = true
        indicator.layer?.cornerRadius = 11
        indicator.layer?.cornerCurve = .continuous
        addSubview(indicator)
        var x: CGFloat = 0
        for (index, title) in titles.enumerated() {
            let button = NSButton(title: title, target: self, action: #selector(clicked(_:)))
            button.tag = index
            button.isBordered = false
            button.font = .systemFont(ofSize: 12, weight: .medium)
            let width = (title as NSString).size(withAttributes: [.font: button.font!]).width + 22
            button.frame = CGRect(x: x, y: 0, width: width, height: 22)
            addSubview(button)
            buttons.append(button)
            x += width + 4
        }
        frame.size = CGSize(width: x, height: 22)
        refresh(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh(animated: false)
    }

    @objc private func clicked(_ sender: NSButton) {
        guard selected != sender.tag else { return }
        selected = sender.tag
        refresh(animated: true)
        onSelect?(selected)
    }

    private func refresh(animated: Bool) {
        indicator.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        if let active = buttons.first(where: { $0.tag == selected }) {
            if animated && !DesignTokens.reduceMotion {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = DesignTokens.standardDuration
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    indicator.animator().frame = active.frame
                }
            } else {
                indicator.frame = active.frame
            }
        }
        for button in buttons {
            let on = button.tag == selected
            button.contentTintColor = on ? .controlAccentColor : .secondaryLabelColor
            button.attributedTitle = NSAttributedString(string: button.title, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: on ? .semibold : .medium),
                .foregroundColor: on ? NSColor.controlAccentColor : NSColor.labelColor,
            ])
        }
    }
}
