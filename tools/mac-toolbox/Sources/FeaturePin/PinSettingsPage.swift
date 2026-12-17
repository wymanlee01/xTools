import AppKit
import ToolboxCore

@MainActor
enum PinSettingsPage {
    static func make(settings: PinSettings, onHotkeyChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "贴图", symbol: "pin") {
            let page = SettingsForm(title: "贴图")
            let store = settings.store
            let keys = page.section("快捷键")
            keys.hotkey("贴出剪贴板内容", value: settings.pasteHotkey) { store.set($0, for: "hotkey.paste"); onHotkeyChange() }
            keys.hotkey("隐藏或显示全部", value: settings.toggleHotkey) { store.set($0, for: "hotkey.toggle"); onHotkeyChange() }
            page.section("外观").slider("圆角", value: Double(settings.cornerRadius), range: 0...30, unit: "pt") {
                store.set($0, for: "cornerRadius")
            }
            return page
        }
    }
}
