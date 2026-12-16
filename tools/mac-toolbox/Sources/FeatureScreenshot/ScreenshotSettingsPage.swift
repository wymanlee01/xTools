import AppKit
import ToolboxCore

@MainActor
enum ScreenshotSettingsPage {
    static func make(store: SettingsStore, onHotkeyChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "截图", symbol: "camera.viewfinder") {
            let page = SettingsForm(title: "截图")
            let settings = ScreenshotSettings(store: store)
            let selection = page.section("框选")
            selection.hotkey("区域截图", value: settings.captureHotkey) {
                store.set($0, for: "hotkey.capture"); onHotkeyChange()
            }
            selection.toggle("智能吸附（滚轮切换区域和窗口）", value: settings.smartSelection) {
                store.set($0, for: "smartSelection")
            }
            let appearance = page.section("外观")
            appearance.slider("阴影", value: settings.shadowSize, range: 0...50, unit: "pt", enabled: settings.addShadow,
                              onToggle: { store.set($0, for: "addShadow") }) { store.set($0, for: "shadowSize") }
            appearance.slider("圆角", value: settings.cornerSize, range: 0...50, unit: "pt", enabled: settings.addCorner,
                              onToggle: { store.set($0, for: "addCorner") }) { store.set($0, for: "cornerSize") }
            let save = page.section("保存")
            let formats = ImageFormat.allCases.filter(\.isSupported)
            save.popup("图片格式", options: formats.map { $0.rawValue.uppercased() }, selected: formats.firstIndex(of: settings.format) ?? 1) {
                store.set(formats[$0].rawValue, for: "format")
            }
            save.folder("保存位置", path: settings.saveDirectory, askEachTime: settings.askPath) { path, ask in
                if let path { store.set(path, for: "saveDirectory") }
                store.set(ask, for: "askPath")
            }
            save.toggle("保存时同时复制", value: settings.alsoCopy) { store.set($0, for: "alsoCopy") }
            save.toggle("截图提示音", value: settings.playSound) { store.set($0, for: "playSound") }
            return page
        }
    }
}
