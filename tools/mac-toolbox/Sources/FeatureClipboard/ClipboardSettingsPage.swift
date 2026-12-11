import AppKit
import ToolboxCore

@MainActor
enum ClipboardSettingsPage {
    static func make(settings: ClipboardSettings, onHotkeyChange: @escaping () -> Void,
                     onClear: @escaping () -> Void, onRetentionChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "粘贴板", symbol: "doc.on.clipboard") {
            build(settings: settings, onHotkeyChange: onHotkeyChange, onClear: onClear, onRetentionChange: onRetentionChange)
        }
    }
    private static func build(settings: ClipboardSettings, onHotkeyChange: @escaping () -> Void,
                              onClear: @escaping () -> Void, onRetentionChange: @escaping () -> Void) -> NSView {
        let page = SettingsForm(title: "粘贴板")
        let store = settings.store
        let paste = page.section("操作")
        paste.hotkey("打开历史记录", value: settings.hotkey) { store.set($0, for: "hotkey"); onHotkeyChange() }
        paste.toggle("选中后自动粘贴", value: settings.autoPaste) { store.set($0, for: "autoPaste") }
        paste.toggle("默认粘贴纯文本", value: settings.plainTextByDefault) { store.set($0, for: "plainText") }
        let history = page.section("历史记录")
        let limits = ClipboardSettings.limits, days = ClipboardSettings.keepDaysOptions
        history.popup("最多保存", options: limits.map { "\($0) 条" }, selected: limits.firstIndex(of: settings.limit) ?? 1) {
            store.set(limits[$0], for: "limit"); onRetentionChange()
        }
        history.popup("保留时间", options: days.map { $0 == 0 ? "永久" : "\($0) 天" }, selected: days.firstIndex(of: settings.keepDays) ?? 2) {
            store.set(days[$0], for: "keepDays"); onRetentionChange()
        }
        history.toggle("记录图片", value: settings.recordImages) { store.set($0, for: "recordImages") }
        history.toggle("记录文件", value: settings.recordFiles) { store.set($0, for: "recordFiles") }
        let privacy = page.section("隐私与清理")
        privacy.button("忽略的应用（\(settings.ignoredApps.count)）", actionTitle: "管理…") { [weak page] in
            guard let ids = SettingsForm.editIgnoredApps(settings.ignoredApps) else { return }
            settings.set(ignoredApps: ids)
            page?.replace(with: build(settings: settings, onHotkeyChange: onHotkeyChange, onClear: onClear, onRetentionChange: onRetentionChange))
        }
        privacy.button("清空历史，保留收藏", actionTitle: "清空…", action: onClear)
        return page
    }
}
