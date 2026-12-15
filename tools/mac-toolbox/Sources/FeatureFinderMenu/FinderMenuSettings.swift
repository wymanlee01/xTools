import Foundation
import ToolboxCore

/// 右键菜单设置，键名都在 “finder.” 下；列表用换行分隔（路径里可能有逗号）
struct FinderMenuSettings {
    let store: SettingsStore

    /// 首次启动时扩展已开启也记为已检查，避免用户主动关闭后再次弹窗。
    @MainActor
    func shouldShowExtensionGuide(enabled: Bool) -> Bool {
        let key = "extensionGuideChecked"
        guard !store.bool(key, default: false) else { return false }
        store.set(true, for: key)
        return !enabled
    }

    /// 常用目录（「复制到 ▸」「移动到 ▸」），默认：下载、桌面、文稿
    var favorites: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let defaults = ["Downloads", "Desktop", "Documents"].map { "\(home)/\($0)" }
        return list("favorites", default: defaults)
    }

    func set(favorites: [String]) { setList(favorites, for: "favorites") }

    /// 关掉的内置模板（模板 id）
    var disabledTemplates: Set<String> { Set(list("disabledTemplates", default: [])) }

    func set(disabledTemplates: Set<String>) { setList(disabledTemplates.sorted(), for: "disabledTemplates") }

    /// 新建文件后自动打开
    var autoOpenNewFile: Bool { store.bool("autoOpenNewFile", default: false) }

    func set(autoOpenNewFile: Bool) { store.set(autoOpenNewFile, for: "autoOpenNewFile") }

    /// 不在「用 App 打开 ▸」里显示的 App（App 的 id）
    var disabledApps: Set<String> { Set(list("disabledApps", default: [])) }

    func set(disabledApps: Set<String>) { setList(disabledApps.sorted(), for: "disabledApps") }

    /// 用户添加的 App（.app 路径）
    var customApps: [String] { list("customApps", default: []) }

    func set(customApps: [String]) { setList(customApps, for: "customApps") }

    private func list(_ key: String, default value: [String]) -> [String] {
        store.string(key, default: value.joined(separator: "\n")).split(separator: "\n").map(String.init)
    }

    private func setList(_ value: [String], for key: String) {
        store.set(value.joined(separator: "\n"), for: key)
    }
}
