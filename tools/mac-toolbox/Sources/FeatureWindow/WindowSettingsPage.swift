import AppKit
import ToolboxCore

@MainActor
enum WindowSettingsPage {
    static func make(settings: WindowSettings, permissions: PermissionCenter,
                     onHotkeyChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "分屏", symbol: "rectangle.split.2x1") {
            build(settings: settings, permissions: permissions, onHotkeyChange: onHotkeyChange)
        }
    }
    private static func build(settings: WindowSettings, permissions: PermissionCenter,
                              onHotkeyChange: @escaping () -> Void) -> NSView {
        let page = SettingsForm(title: "窗口分屏")
        let options = page.section("布局")
        options.slider("窗口间距", value: Double(settings.gap), range: 0...20, unit: "pt") { settings.store.set($0, for: "gap") }
        options.button("忽略的应用（\(settings.ignoredApps.count)）", actionTitle: "管理…") { [weak page] in
            guard let ids = SettingsForm.editIgnoredApps(settings.ignoredApps) else { return }
            settings.set(ignoredApps: ids)
            page?.replace(with: build(settings: settings, permissions: permissions, onHotkeyChange: onHotkeyChange))
        }
        if !permissions.isGranted(.accessibility) {
            options.button("辅助功能未授权", actionTitle: "前往授权") { permissions.request(.accessibility) }
        }
        let keys = page.disclosure("自定义分屏快捷键")
        for action in WindowAction.allCases {
            keys.hotkey(action.title, value: settings.hotkey(for: action)) {
                settings.store.set($0, for: WindowSettings.hotkeyKey(action)); onHotkeyChange()
            }
        }
        return page
    }
}
