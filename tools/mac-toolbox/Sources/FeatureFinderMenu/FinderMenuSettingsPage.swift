import AppKit
import ToolboxCore

@MainActor
enum FinderMenuSettingsPage {
    static func make(settings: FinderMenuSettings, onChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "访达菜单", symbol: "contextualmenu.and.cursorarrow") { build(settings: settings, onChange: onChange) }
    }
    private static func build(settings: FinderMenuSettings, onChange: @escaping () -> Void) -> NSView {
        let page = SettingsForm(title: "访达菜单")
        let rebuild = { [weak page] in page?.replace(with: build(settings: settings, onChange: onChange)) }
        let status = page.section("扩展")
        let enabled = FinderExtensionStatus.isEnabled
        let controls = status.actions([(enabled ? "管理扩展…" : "前往开启…", { FinderExtensionStatus.openManagement() }), ("刷新", { rebuild() })])
        status.row(enabled ? "访达扩展已开启" : "访达扩展未开启", control: controls, width: 220)

        let templates = page.section("新建文件")
        let builtins = FinderTemplates.builtins
        templates.checks("内置模板", options: builtins.map(\.title), values: builtins.map { !settings.disabledTemplates.contains($0.id) }) { index, isOn in
            var disabled = settings.disabledTemplates
            if isOn { disabled.remove(builtins[index].id) } else { disabled.insert(builtins[index].id) }
            settings.set(disabledTemplates: disabled); onChange()
        }
        let templateControls = templates.actions([("添加…", {
            addTemplates(); onChange(); rebuild()
        }), ("打开文件夹", { NSWorkspace.shared.open(FinderTemplates.folder) })])
        templates.row("自定义模板（\(FinderTemplates.custom().count)）", control: templateControls)
        templates.toggle("新建后自动打开", value: settings.autoOpenNewFile) { settings.set(autoOpenNewFile: $0); onChange() }

        let menus = page.section("菜单内容")
        menus.button("打开方式", actionTitle: "管理应用…") {
            var pending = settings.customApps
            let available = OpenWithApps.available(custom: pending)
            let choices = available.map { SettingsChoice(id: $0.id, title: $0.name) }
            let selected = Set(available.map(\.id)).subtracting(settings.disabledApps)
            guard let result = SettingsForm.chooseItems(title: "在访达菜单中显示的应用", choices: choices, selected: selected, add: {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.application]
                panel.directoryURL = URL(fileURLWithPath: "/Applications")
                panel.allowsMultipleSelection = true
                guard panel.runModal() == .OK else { return [] }
                for path in panel.urls.map(\.path) where !pending.contains(path) { pending.append(path) }
                return OpenWithApps.available(custom: pending).map { SettingsChoice(id: $0.id, title: $0.name) }
                    .filter { choice in !choices.contains(where: { $0.id == choice.id }) }
            }) else { return }
            settings.set(customApps: pending)
            let all = Set(OpenWithApps.available(custom: pending).map(\.id))
            // 未安装应用的旧偏好也保留，重新安装后仍遵循原设置。
            settings.set(disabledApps: settings.disabledApps.subtracting(all).union(all.subtracting(result)))
            onChange(); rebuild()
        }
        menus.button("常用目录（\(settings.favorites.count)）", actionTitle: "管理目录…") {
            var paths = settings.favorites
            func choice(_ path: String) -> SettingsChoice {
                SettingsChoice(id: path, title: (path as NSString).abbreviatingWithTildeInPath)
            }
            guard let selected = SettingsForm.chooseItems(title: "复制与移动的常用目录", choices: paths.map(choice), selected: Set(paths), add: {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false
                panel.canChooseDirectories = true
                panel.allowsMultipleSelection = true
                guard panel.runModal() == .OK else { return [] }
                let added = panel.urls.map(\.path)
                for path in added where !paths.contains(path) { paths.append(path) }
                return added.map(choice)
            }) else { return }
            settings.set(favorites: paths.filter { selected.contains($0) })
            onChange(); rebuild()
        }
        return page
    }
    private static func addTemplates() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "添加为模板"
        guard panel.runModal() == .OK else { return }
        let folder = FinderTemplates.folder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for file in panel.urls {
                try FileManager.default.copyItem(at: file, to: FileOps.uniqueURL(for: file.lastPathComponent, in: folder))
            }
        } catch { HUD.show("添加模板失败：\(error.localizedDescription)") }
    }
}
