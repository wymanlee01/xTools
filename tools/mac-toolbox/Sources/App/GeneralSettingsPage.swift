import AppKit
import ServiceManagement
import ToolboxCore

@MainActor
enum GeneralSettingsPage {
    static let hideMenuBarIconKey = "general.hideMenuBarIcon"

    static func make(settings: SettingsStore, updater: UpdateController, onMenuBarIconChange: @escaping (Bool) -> Void,
                     onResetAll: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "通用", symbol: "gearshape") {
            let page = SettingsForm(title: "通用")
            let launch = page.section("启动与显示")
            let login = launch.toggle("登录时启动 xTools", value: SMAppService.mainApp.status == .enabled) { enabled in
                setLaunchAtLogin(enabled)
            }
            login.toolTip = "将 xTools 放在应用程序文件夹中使用"
            launch.toggle("显示菜单栏图标", value: !settings.bool(hideMenuBarIconKey, default: false)) {
                settings.set(!$0, for: hideMenuBarIconKey); onMenuBarIconChange(!$0)
            }
            let updates = page.section("更新")
            updates.toggle("自动检查更新", value: settings.bool(UpdateController.autoCheckKey, default: true)) {
                settings.set($0, for: UpdateController.autoCheckKey)
                if $0 { updater.checkIfEnabled() }
            }
            let subtitle = NSTextField(labelWithString: "")
            let button = NSButton(title: "检查更新", target: updater, action: #selector(UpdateController.performAction))
            button.bezelStyle = .rounded
            updates.row("当前版本 \(updater.currentVersion)", control: button, width: 120, height: 54, subtitle: subtitle)
            updater.onChange = { [weak subtitle, weak button] state in
                subtitle?.stringValue = state.subtitle
                subtitle?.textColor = state.hasUpdate ? .systemBlue : .secondaryLabelColor
                subtitle?.toolTip = state.detail
                button?.isEnabled = !state.isBusy
                if state.hasUpdate {
                    button?.attributedTitle = NSAttributedString(string: state.buttonTitle, attributes: [
                        .foregroundColor: NSColor.systemBlue, .font: NSFont.systemFont(ofSize: 13, weight: .medium)
                    ])
                } else {
                    button?.title = state.buttonTitle
                }
            }
            updater.checkIfEnabled()
            let permissions = page.section("权限")
            let center = PermissionCenter()
            for permission in Permission.allCases {
                if center.isGranted(permission) {
                    permissions.text(permission.displayName, value: "已授权", color: .systemGreen)
                } else {
                    permissions.button(permission.displayName, actionTitle: "前往授权") { center.request(permission) }
                }
            }
            page.section("维护").button("恢复全部默认设置", actionTitle: "恢复默认…") {
                let alert = NSAlert()
                alert.messageText = "恢复全部默认设置？"
                alert.informativeText = "偏好设置和快捷键将恢复默认值，剪贴板历史不会清空。"
                alert.addButton(withTitle: "恢复默认")
                alert.addButton(withTitle: "取消")
                if alert.runModal() == .alertFirstButtonReturn { onResetAll() }
            }
            return page
        }
    }

    private static func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法更改登录启动设置"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
