import AppKit
import ToolboxCore

@MainActor
enum RecordSettingsPage {
    static func make(settings: RecordSettings, onHotkeyChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "录屏", symbol: "record.circle") {
            let page = SettingsForm(title: "录屏")
            let store = settings.store
            let keys = page.section("快捷键")
            keys.hotkey("开始或停止", value: settings.toggleHotkey) { store.set($0, for: "hotkey.toggle"); onHotkeyChange() }
            keys.hotkey("暂停或继续", value: settings.pauseHotkey) { store.set($0, for: "hotkey.pause"); onHotkeyChange() }
            let video = page.section("录制")
            video.popup("视频格式", options: RecordSettings.formats.map { $0.uppercased() }, selected: RecordSettings.formats.firstIndex(of: settings.format) ?? 0) {
                store.set(RecordSettings.formats[$0], for: "format")
            }
            let rates = RecordSettings.frameRates.map { fps in
                switch fps {
                case 15: return "15 FPS（节省空间）"
                case 30: return "30 FPS（推荐）"
                case 60: return "60 FPS（流畅）"
                default: return "\(fps) FPS"
                }
            }
            video.popup("帧率", options: rates, selected: RecordSettings.frameRates.firstIndex(of: settings.frameRate) ?? 1) {
                store.set(RecordSettings.frameRates[$0], for: "frameRate")
            }
            video.popup("倒计时", options: RecordSettings.countdowns.map { $0 == 0 ? "关闭" : "\($0) 秒" }, selected: RecordSettings.countdowns.firstIndex(of: settings.countdown) ?? 1) {
                store.set(RecordSettings.countdowns[$0], for: "countdown")
            }
            video.toggle("录制系统声音", value: settings.systemAudio) { store.set($0, for: "systemAudio") }
            if #available(macOS 15.0, *) {
                video.toggle("录制麦克风", value: settings.microphone) { store.set($0, for: "microphone") }
            }
            let save = page.section("保存")
            save.folder("保存位置", path: settings.saveDirectory, askEachTime: settings.askPath) { path, ask in
                if let path { store.set(path, for: "saveDirectory") }
                store.set(ask, for: "askPath")
            }
            save.popup("保存方式", options: ["本地文件", "剪贴板", "本地文件与剪贴板"], selected: settings.saveMethod) { store.set($0, for: "saveMethod") }
            save.popup("完成后", options: ["仅提示", "播放视频", "在访达中显示"], selected: settings.finishAction) { store.set($0, for: "finishAction") }
            return page
        }
    }
}
