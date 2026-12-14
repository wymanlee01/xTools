import AppKit
import ImageIO
import UniformTypeIdentifiers

/// 统一写剪贴板，并打上来源标记
/// 以后粘贴板模块据此识别“来自截图”的内容，避免重复记录
@MainActor
public final class PasteboardService {
    /// 自定义类型：记录是哪个模块写入的
    nonisolated public static let sourceType = NSPasteboard.PasteboardType("io.github.wymanlee01.xtools.source")

    /// 只标记 xTools 导出时额外添加的像素，其他应用仍读完整 PNG。
    nonisolated public static let shadowInsetType = NSPasteboard.PasteboardType("io.github.wymanlee01.xtools.shadow-inset")

    nonisolated public static func pinContent(_ image: CGImage, shadowInset: Int?) -> CGImage {
        guard let pad = shadowInset, pad > 0, pad <= (image.width - 1) / 2,
              pad <= (image.height - 1) / 2 else { return image }
        return image.cropping(to: CGRect(x: pad, y: pad, width: image.width - 2 * pad,
                                         height: image.height - 2 * pad)) ?? image
    }

    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    /// 写入图片（PNG），source 一般传模块 id
    @discardableResult
    public func write(image: CGImage, source: String, pixelScale: CGFloat = 1) -> Bool {
        guard let png = Self.encodePNG(image, pixelScale: pixelScale) else { return false }
        return write(png: png, source: source)
    }

    /// 图片编码可以在后台执行；剪贴板本身仍只在主线程访问。
    nonisolated public static func encodePNG(_ image: CGImage, pixelScale: CGFloat = 1) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        // PNG 的物理尺寸用于还原显示大小：Retina 的 400 像素应显示为 200 点。
        let scale = pixelScale.isFinite && pixelScale > 0 ? pixelScale : 1
        let properties = [kCGImagePropertyDPIWidth: 72 * scale,
                          kCGImagePropertyDPIHeight: 72 * scale] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    public var changeCount: Int { pasteboard.changeCount }

    /// 同一次系统剪贴板修订期间，只有最后发起的异步复制可以提交。
    public struct WriteRequest: Sendable {
        fileprivate let id: UUID
        fileprivate let revision: Int
    }
    private var latestRequest = UUID()

    public func beginWrite() -> WriteRequest {
        latestRequest = UUID()
        return WriteRequest(id: latestRequest, revision: changeCount)
    }

    public func isCurrent(_ request: WriteRequest) -> Bool {
        request.id == latestRequest && request.revision == changeCount
    }

    public func write(png: Data, source: String, request: WriteRequest, shadowInset: Int = 0) -> Bool {
        guard isCurrent(request) else { return false }
        return write(png: png, source: source, shadowInset: shadowInset)
    }

    /// 后台编码期间用户复制过别的内容时，放弃旧截图，避免覆盖新内容。
    @discardableResult
    public func write(png: Data, source: String, ifUnchangedSince revision: Int? = nil, shadowInset: Int = 0) -> Bool {
        if let revision, pasteboard.changeCount != revision { return false }
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if shadowInset > 0 { item.setString(String(shadowInset), forType: Self.shadowInsetType) }
        item.setString(source, forType: Self.sourceType)
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    /// 写入纯文本，如取色得到的 "#1E90FF"
    public func write(string: String, source: String) {
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
        pasteboard.setString(source, forType: Self.sourceType)
    }

    /// 读出当前内容的来源模块；不是本应用写入的返回 nil
    public func currentSource() -> String? {
        pasteboard.string(forType: Self.sourceType)
    }

    /// 写入任意内容（粘贴板历史回写时用），并打上来源标记
    @discardableResult
    public func write(_ items: [NSPasteboardItem], source: String) -> Bool {
        pasteboard.clearContents()
        items.first?.setString(source, forType: Self.sourceType)
        return pasteboard.writeObjects(items)
    }

    // MARK: - 变化监听

    /// 系统没有“剪贴板变了”的通知，只能定时比较 changeCount；由底座统一轮询，避免多个模块各自轮询
    private var monitorTimer: Timer?
    private var lastChangeCount = 0
    private var handlers: [(NSPasteboard) -> Void] = []

    /// 注册监听：剪贴板内容变化时回调（每 0.5 秒检查一次）
    public func onChange(_ handler: @escaping (NSPasteboard) -> Void) {
        handlers.append(handler)
        guard monitorTimer == nil else { return }
        lastChangeCount = pasteboard.changeCount
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkChange() }
        }
    }

    private func checkChange() {
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount
        handlers.forEach { $0(pasteboard) }
    }
}

