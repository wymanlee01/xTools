import Foundation

/// 右键菜单里和路径有关的规则
public enum FinderPaths {
    /// 拷贝路径的文字：选中了文件就拷贝它们的路径（每项一行），在空白处右键就拷贝当前目录
    public static func copyText(selected: [URL], target: URL?) -> String? {
        let urls = selected.isEmpty ? [target].compactMap { $0 } : selected
        guard !urls.isEmpty else { return nil }
        return urls.map(\.path).joined(separator: "\n")
    }
}
