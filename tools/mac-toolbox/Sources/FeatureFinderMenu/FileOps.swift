import Foundation

/// 新建、复制、移动文件的规则；不碰界面，方便测试
enum FileOps {
    /// 目标目录里不重名的位置：「名称」已存在时依次用「名称 2」「名称 3」…（和访达选“保留两者”一致）
    /// keepExtension 为 false 时（文件夹）整个名字当主名，不拆后缀
    static func uniqueURL(for name: String, in directory: URL, keepExtension: Bool = true,
                          exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        let first = directory.appendingPathComponent(name)
        guard exists(first) else { return first }
        let ext = keepExtension ? (name as NSString).pathExtension : ""
        let base = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        var number = 2
        while true {
            let candidate = directory.appendingPathComponent(ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
            if !exists(candidate) { return candidate }
            number += 1
        }
    }

    /// folder 是 other 本身或它的上级目录
    static func contains(_ folder: URL, _ other: URL) -> Bool {
        let folderPath = folder.standardizedFileURL.path, otherPath = other.standardizedFileURL.path
        return otherPath == folderPath || otherPath.hasPrefix(folderPath + "/")
    }

    /// 用 App 打开时打开哪个目录：选中文件夹就是它；选中文件就是它所在的目录；没选中就是当前目录
    static func directoryToOpen(selected: [URL], current: URL?, isDirectory: (URL) -> Bool) -> URL? {
        guard let first = selected.first else { return current }
        return isDirectory(first) ? first : first.deletingLastPathComponent()
    }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// 复制 / 移动的结果
    struct Result {
        /// 放到目标目录后的新位置
        var done: [URL] = []
        /// 本来就在目标目录、不用移动的项数
        var skipped = 0
        var errors: [String] = []
    }

    /// 把 items 复制或移动到 directory；重名自动改名，不覆盖
    /// 移动到原来的目录直接跳过；文件夹不能放进它自己或它的子目录
    static func transfer(_ items: [URL], to directory: URL, move: Bool) -> Result {
        var result = Result()
        let manager = FileManager.default
        for item in items {
            let name = item.lastPathComponent
            if move && item.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path {
                result.skipped += 1
                continue
            }
            if contains(item, directory) {
                result.errors.append("「\(name)」不能放进它自己里面")
                continue
            }
            let target = uniqueURL(for: name, in: directory, keepExtension: !isDirectory(item))
            do {
                if move {
                    try manager.moveItem(at: item, to: target)
                } else {
                    try manager.copyItem(at: item, to: target)
                }
                result.done.append(target)
            } catch {
                result.errors.append("「\(name)」\(error.localizedDescription)")
            }
        }
        return result
    }
}
