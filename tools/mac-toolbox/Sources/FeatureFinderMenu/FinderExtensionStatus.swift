import AppKit
import FinderMenuShared
import FinderSync

/// 访达扩展的开启状态、登记和重启
enum FinderExtensionStatus {
    static let didConnect = Notification.Name("xTools.finder.didConnect")

    /// 打包时扩展放在 xTools.app/Contents/PlugIns/ 下的名字（见 scripts/bundle.sh）
    static let bundleName = "xToolsFinder.appex"

    /// 系统设置里没开启时，可以用这条命令开启
    static let enableCommand = "pluginkit -e use -i \(FinderChannel.extensionID)"

    /// 扩展是否已在系统设置里开启
    static var isEnabled: Bool { FIFinderSyncController.isExtensionEnabled }

    /// 打开系统设置里管理访达扩展的页面
    static func openManagement() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    /// 把本 app 里的扩展登记到系统：从 dist 目录直接运行时，系统不一定登记过
    static func register() {
        let appex = Bundle.main.bundleURL.appendingPathComponent("Contents/PlugIns/\(bundleName)")
        guard FileManager.default.fileExists(atPath: appex.path) else { return }
        pluginkit(["-a", appex.path])
    }

    /// 重启扩展进程（先停用再启用）：扩展进程被结束后访达不会自动重新拉起，升级后靠这个换成新版本
    static func restart() {
        pluginkit(["-e", "ignore", "-i", FinderChannel.extensionID])
        pluginkit(["-e", "use", "-i", FinderChannel.extensionID])
    }

    /// 扩展报到的版本和主程序不一致，并且这次运行还没重启过，才需要重启
    static func needsRestart(extensionVersion: String, appVersion: String, restartedAlready: Bool) -> Bool {
        extensionVersion != appVersion && !restartedAlready
    }

    private static func pluginkit(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = arguments
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            NSLog("[finder] pluginkit \(arguments) 失败：\(error)")
        }
    }
}
