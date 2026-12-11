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
            let appearance = page.section("外观与操作")
            appearance.slider("默认透明度", value: Double(settings.defaultOpacity * 100), range: 10...100, unit: "%") { store.set($0, for: "defaultOpacity") }
            appearance.slider("圆角", value: Double(settings.cornerRadius), range: 0...30, unit: "pt") { store.set($0, for: "cornerRadius") }
            appearance.toggle("显示窗口按钮", value: settings.showsControls) { store.set($0, for: "showsControls") }
            appearance.toggle("双击关闭贴图", value: settings.doubleClickClose) { store.set($0, for: "doubleClickClose") }
            return page
        }
    }
}
