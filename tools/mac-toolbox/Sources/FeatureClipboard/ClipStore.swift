import Foundation

/// 粘贴板历史的存储：items.json 记列表，图片和富文本单独存文件
/// 目录默认 ~/Library/Application Support/xTools/clipboard/
public final class ClipStore {
    public private(set) var items: [ClipItem] = []
    private let directory: URL
    private let writes = DispatchQueue(label: "xTools.clipboard.storage", qos: .utility)
    private let asynchronousWrites: Bool
    public var onWriteError: ((Error) -> Void)?

    public init(directory: URL, asynchronousWrites: Bool = false) {
        self.directory = directory
        self.asynchronousWrites = asynchronousWrites
        try? FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: rtfDirectory, withIntermediateDirectories: true)
        load()
    }

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("xTools/clipboard", isDirectory: true)
    }

    struct Directories: Sendable {
        let images: URL
        let rtf: URL

        init(root: URL) {
            images = root.appendingPathComponent("images", isDirectory: true)
            rtf = root.appendingPathComponent("rtf", isDirectory: true)
        }
    }
    var directories: Directories { Directories(root: directory) }

    var imagesDirectory: URL { directories.images }
    var rtfDirectory: URL { directories.rtf }
    private var indexURL: URL { directory.appendingPathComponent("items.json") }

    public func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesDirectory.appendingPathComponent($0) }
    }

    public func rtfURL(for item: ClipItem) -> URL? {
        item.rtfFile.map { rtfDirectory.appendingPathComponent($0) }
    }

    // MARK: - 增删改

    /// 新增一条；内容相同的已有记录移到最前面（保留收藏状态），再按数量和天数清理
    public func add(_ item: ClipItem, limit: Int, keepDays: Int?) {
        var item = item
        if let index = items.firstIndex(where: { $0.fingerprint == item.fingerprint }) {
            let old = items.remove(at: index)
            item.pinned = old.pinned
            // 内容指纹只包含纯文字；格式可能已改变，必须保留本次复制的附件。
            var obsolete = old
            if old.imageFile == item.imageFile { obsolete.imageFile = nil }
            if old.rtfFile == item.rtfFile { obsolete.rtfFile = nil }
            removeFiles(of: obsolete)
        }
        items.insert(item, at: 0)
        trim(limit: limit, keepDays: keepDays, persist: false)
        save()
    }

    /// 移到最前面（从历史里粘贴后）
    public func moveToTop(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: index)
        item.date = Date()
        items.insert(item, at: 0)
        save()
    }

    public func togglePin(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinned.toggle()
        save()
    }

    public func delete(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        removeFiles(of: items.remove(at: index))
        save()
    }

    /// 清空历史（收藏的保留）
    public func clearUnpinned() {
        for item in items where !item.pinned { removeFiles(of: item) }
        items.removeAll { !$0.pinned }
        save()
    }

    /// 按数量、天数清理；收藏的不清理
    public func trim(limit: Int, keepDays: Int?, persist: Bool = true) {
        var kept: [ClipItem] = []
        var unpinnedCount = 0
        let cutoff = keepDays.map { Date().addingTimeInterval(-Double($0) * 86_400) }
        for item in items {
            let tooOld = cutoff.map { item.date < $0 } ?? false
            if item.pinned || (!tooOld && unpinnedCount < limit) {
                kept.append(item)
                if !item.pinned { unpinnedCount += 1 }
            } else {
                removeFiles(of: item)
            }
        }
        if items != kept {
            items = kept
            if persist { save() }
        }
    }

    /// 按分类和搜索词筛选
    public func filtered(_ filter: ClipFilter, query: String) -> [ClipItem] {
        Self.search(items, filter: filter, query: query) ?? []
    }

    static func search(_ snapshot: [ClipItem], filter: ClipFilter, query: String,
                       cancelled: () -> Bool = { false }) -> [ClipItem]? {
        let term = query.trimmingCharacters(in: .whitespaces)
        if term.isEmpty && filter == .all { return snapshot }
        var matches: [ClipItem] = []
        for item in snapshot {
            if cancelled() { return nil }
            if filter.includes(item) && item.matches(trimmed: term) { matches.append(item) }
        }
        return matches
    }

    // MARK: - 读写磁盘

    private func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        items = (try? decoder.decode([ClipItem].self, from: data)) ?? []
    }

    public func save() {
        let snapshot = items
        let url = indexURL
        performWrite {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(snapshot).write(to: url, options: .atomic)
        }
    }

    /// 退出前等待已经提交的索引与附件清理完成。
    public func flush() { writes.sync {} }

    private func performWrite(_ operation: @escaping () throws -> Void) {
        let onError = onWriteError
        let work = {
            do { try operation() }
            catch { DispatchQueue.main.async { onError?(error) } }
        }
        if asynchronousWrites { writes.async(execute: work) } else { work() }
    }

    private func removeFiles(of item: ClipItem) {
        // 其他记录还在用的附件不删
        if let file = item.imageFile, !items.contains(where: { $0.imageFile == file && $0.id != item.id }) {
            let url = imagesDirectory.appendingPathComponent(file)
            performWrite { if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) } }
        }
        if let file = item.rtfFile, !items.contains(where: { $0.rtfFile == file && $0.id != item.id }) {
            let url = rtfDirectory.appendingPathComponent(file)
            performWrite { if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) } }
        }
    }
}
