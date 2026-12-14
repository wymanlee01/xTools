import AppKit
import Carbon.HIToolbox
import Testing
@testable import ToolboxCore

@MainActor
struct ShortcutRegressionTests {
    @Test func 功能键菜单与设置名称一致() {
        for (number, code) in [(1, kVK_F1), (4, kVK_F4), (5, kVK_F5), (6, kVK_F6), (7, kVK_F7),
                               (8, kVK_F8), (9, kVK_F9), (12, kVK_F12), (13, kVK_F13), (19, kVK_F19), (20, kVK_F20)] {
            let hotkey = Hotkey(keyCode: code, modifiers: [.shift])
            let item = NSMenuItem(title: "测试", action: nil, keyEquivalent: "")
            item.setHotkey(hotkey)
            #expect(hotkey.displayName == "⇧F\(number)")
            #expect(item.title == "测试")
            #expect(item.keyEquivalent.unicodeScalars.first?.value == UInt32(NSF1FunctionKey + number - 1))
            #expect(item.keyEquivalentModifierMask == .shift)
        }
    }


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
