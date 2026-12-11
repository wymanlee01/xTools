import AppKit
import ToolboxCore

@MainActor
enum OCRSettingsPage {
    static func make(settings: OCRSettings, onHotkeyChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "OCR", symbol: "text.viewfinder") {
            let page = SettingsForm(title: "文字识别")
            let store = settings.store
            page.section("快捷键").hotkey("框选识别", value: settings.hotkey) { store.set($0, for: "hotkey"); onHotkeyChange() }
            let result = page.section("识别结果")
            result.toggle("合并换行", value: settings.joinLines) { store.set($0, for: "joinLines") }
            // 原来的两个复制开关合并为三种互斥模式，仍沿用原设置键。
            let mode = settings.copyWithoutWindow ? 2 : (settings.alwaysCopy ? 1 : 0)
            result.popup("完成后", options: ["显示结果窗口", "显示窗口并复制", "直接复制，不显示窗口"], selected: mode) {
                store.set($0 == 1, for: "alwaysCopy")
                store.set($0 == 2, for: "copyWithoutWindow")
            }
            return page
        }
    }
}
