import AppKit
import ToolboxCore

/// 「用 App 打开 ▸」里的一个 App
struct OpenWithApp: Equatable {
    /// 内置的用 bundle id，用户添加的用 .app 路径
    let id: String
    let name: String
    let url: URL
}

/// 能打开目录的终端和编辑器：内置一份常用列表（只显示本机装了的）+ 用户添加的
enum OpenWithApps {
    static let knownBundleIDs = [
        "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable",
        "com.microsoft.VSCode", "com.todesktop.230313mmzfwbr",  // Cursor
        "com.jetbrains.intellij", "com.jetbrains.intellij.ce", "com.jetbrains.pycharm", "com.jetbrains.pycharm.ce",
        "com.jetbrains.WebStorm", "com.jetbrains.goland", "com.jetbrains.datagrip",
        "com.sublimetext.4", "com.sublimetext.3", "abnerworks.Typora",
    ]

    /// 本机能用的 App：已安装的内置 App + 还在的用户添加的 App
    static func available(custom: [String]) -> [OpenWithApp] {
        let known = knownBundleIDs.compactMap { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { OpenWithApp(id: id, name: name(of: $0), url: $0) }
        }
        let added = custom.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .map { OpenWithApp(id: $0.path, name: name(of: $0), url: $0) }
        return known + added.filter { app in !known.contains { $0.url == app.url } }
    }

    /// 用 App 打开目录：终端会在这个目录开新窗口，编辑器会把它当项目打开
    static func open(_ directory: URL, with app: OpenWithApp) {
        NSWorkspace.shared.open([directory], withApplicationAt: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            Task { @MainActor in HUD.show("用 \(app.name) 打开失败：\(error.localizedDescription)") }
        }
    }

    /// 访达里显示的名字（如“终端”），去掉 .app
    static func name(of url: URL) -> String {
        FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}
