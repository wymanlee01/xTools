import AppKit
import Carbon.HIToolbox
import Testing
@testable import ToolboxCore

@MainActor
struct ShortcutRegressionTests {
    @Test func 冲突预检保留已有注册且允许保留原按键() throws {
        let center = HotkeyCenter()
        let candidate = Hotkey(keyCode: kVK_F19, modifiers: [.command, .control, .shift])
        try center.register(candidate, owner: "first") {}
        defer { center.unregisterAll(owner: "first") }
        #expect(throws: HotkeyError.conflict(owner: "first")) {
            try HotkeyCenter.validate(candidate, replacing: nil)
        }
        try HotkeyCenter.validate(candidate, replacing: candidate)
        // 预检失败不能注销旧绑定。
        #expect(throws: HotkeyError.conflict(owner: "first")) {
            try center.register(candidate, owner: "second") {}
        }
    }
    @Test func 录键时已注册快捷键交给录入控件而不触发原功能() throws {
        let center = HotkeyCenter()
        let candidate = Hotkey(keyCode: kVK_F18, modifiers: [.command, .control, .shift])
        var fired = false
        var recorded: Hotkey?
        try center.register(candidate, owner: "test") { fired = true }
        defer {
            center.unregisterAll(owner: "test")
            HotkeyCenter.isRecordingShortcut = false
            HotkeyCenter.recordRegisteredHotkey = nil
        }
        HotkeyCenter.isRecordingShortcut = true
        HotkeyCenter.recordRegisteredHotkey = { recorded = $0 }
        center.fire(id: 1)
        #expect(recorded == candidate)
        #expect(!fired)
    }

    @Test func 离开页面会结束录键状态() {
        let field = HotkeyRecorderField(frame: .zero, hotkey: nil)
        #expect(field.accessibilityPerformPress())
        #expect(HotkeyCenter.isRecordingShortcut)
        field.viewWillMove(toWindow: nil)
        #expect(!HotkeyCenter.isRecordingShortcut)
    }
}
