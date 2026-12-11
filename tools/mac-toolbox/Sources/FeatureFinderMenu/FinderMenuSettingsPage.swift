import AppKit
import ToolboxCore
import UniformTypeIdentifiers

/// “右键菜单”设置页：访达扩展的开启状态；新建文件的模板
@MainActor
enum FinderMenuSettingsPage {
    static func make(settings: FinderMenuSettings, onChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "右键菜单", symbol: "contextualmenu.and.cursorarrow") {
            build(settings: settings, onChange: onChange)
        }
    }

    private static func build(settings: FinderMenuSettings, onChange: @escaping () -> Void) -> NSView {
        let page = SettingsPageView()
        let rebuild = { replace(page) { build(settings: settings, onChange: onChange) } }

        // 访达扩展：已开启只显示状态；未开启才显示去开启、命令开启（详细说明放在悬停提示里）
        page.addTitle("访达扩展", at: CGRect(x: 70, y: 643, width: 390, height: 19))
        let enabled = FinderExtensionStatus.isEnabled
        let statusHeight: CGFloat = enabled ? 56 : 92
        let status = page.addGroup(at: CGRect(x: 40, y: 633 - statusHeight, width: 620, height: statusHeight))
        let rowY = statusHeight - 36
        page.addLabel("状态:", at: CGRect(x: 20, y: rowY, width: 110, height: 17), alignment: .right, in: status)
        let state = page.addLabel(enabled ? "● 已开启" : "● 未开启", at: CGRect(x: 138, y: rowY, width: 300, height: 17),
                                  color: enabled ? .systemGreen : .systemRed, in: status)
        state.toolTip = "在「系统设置 → 通用 → 登录项与扩展 → 访达」里勾选 xTools\niCloud、OneDrive 等云盘目录里系统不显示扩展菜单"
        page.addButton("刷新", at: CGRect(x: 540, y: rowY - 7, width: 64, height: 30), in: status, onClick: rebuild)
        if !enabled {
            page.addButton("去开启", at: CGRect(x: 470, y: rowY - 7, width: 70, height: 30), in: status) {
                FinderExtensionStatus.openManagement()
            }
            // 系统设置里找不到开关时的兜底：拷贝命令到终端运行
            let copy = page.addButton("拷贝开启命令", at: CGRect(x: 132, y: 13, width: 120, height: 30), in: status) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(FinderExtensionStatus.enableCommand, forType: .string)
                HUD.show("已拷贝，粘贴到终端回车即可")
            }
            copy.toolTip = FinderExtensionStatus.enableCommand
            page.addNote("找不到开关时用", at: CGRect(x: 258, y: 21, width: 200, height: 14), in: status)
        }

        // 新建文件：内置模板开关、自定义模板、新建后自动打开
        let templatesTop = 633 - statusHeight - 40
        page.addTitle("新建文件", at: CGRect(x: 70, y: templatesTop, width: 390, height: 19))
        let templates = page.addGroup(at: CGRect(x: 40, y: templatesTop - 160, width: 620, height: 150))
        page.addLabel("内置模板:", at: CGRect(x: 20, y: 118, width: 110, height: 17), alignment: .right, in: templates)
        let disabled = settings.disabledTemplates
        for (index, template) in FinderTemplates.builtins.enumerated() {
            let x = 138 + CGFloat(index % 3) * 150, y = 116 - CGFloat(index / 3) * 26
            page.addCheckbox("\(template.title) .\(template.ext)", at: CGRect(x: x, y: y, width: 145, height: 20),
                             isOn: !disabled.contains(template.id), in: templates) { isOn in
                var current = settings.disabledTemplates
                if isOn { current.remove(template.id) } else { current.insert(template.id) }
                settings.set(disabledTemplates: current)
                onChange()
            }
        }

        let custom = FinderTemplates.custom()
        // 自定义模板：名字 + 两个按钮放一行；模板目录里的文件都会出现在「新建文件 ▸」里
        page.addLabel("自定义模板:", at: CGRect(x: 20, y: 52, width: 110, height: 17), alignment: .right, in: templates)
        let customLabel = page.addLabel(custom.isEmpty ? "无" : custom.map(\.fileName).joined(separator: "、"),
                                        at: CGRect(x: 138, y: 52, width: 250, height: 17),
                                        color: custom.isEmpty ? .secondaryLabelColor : .labelColor, in: templates)
        customLabel.lineBreakMode = .byTruncatingTail
        customLabel.toolTip = "模板目录里的文件都会出现在「新建文件 ▸」里"
        page.addButton("添加…", at: CGRect(x: 404, y: 45, width: 90, height: 30), in: templates) {
            addTemplates()
            onChange()
            rebuild()
        }
        page.addButton("打开目录", at: CGRect(x: 500, y: 45, width: 104, height: 30), in: templates) {
            NSWorkspace.shared.open(FinderTemplates.folder)
        }
        page.addCheckbox("新建后自动打开", at: CGRect(x: 136, y: 14, width: 200, height: 20),
                         isOn: settings.autoOpenNewFile, in: templates) { settings.set(autoOpenNewFile: $0) }
        return page
    }

    /// 选择文件拷进模板目录
    private static func addTemplates() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.prompt = "添加为模板"
        guard panel.runModal() == .OK else { return }
        let folder = FinderTemplates.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in panel.urls {
            try? FileManager.default.copyItem(at: file, to: FileOps.uniqueURL(for: file.lastPathComponent, in: folder))
        }
    }

    /// 重新生成整页（刷新显示）
    static func replace(_ page: NSView, with build: () -> NSView) {
        guard let container = page.superview else { return }
        page.removeFromSuperview()
        container.addSubview(build())
    }
}

/// “右键菜单 · App 与目录”设置页：「用 App 打开 ▸」显示哪些 App；常用目录
@MainActor
enum FinderAppsSettingsPage {
    static func make(settings: FinderMenuSettings, onChange: @escaping () -> Void) -> SettingsPageInfo {
        SettingsPageInfo(title: "右键菜单 · App 与目录", symbol: "folder.badge.gearshape") {
            build(settings: settings, onChange: onChange)
        }
    }

    private static func build(settings: FinderMenuSettings, onChange: @escaping () -> Void) -> NSView {
        let page = SettingsPageView()
        let rebuild = { FinderMenuSettingsPage.replace(page) { build(settings: settings, onChange: onChange) } }

        // 用 App 打开：本机装了的内置 App + 用户添加的，三列勾选
        page.addTitle("用 App 打开", at: CGRect(x: 70, y: 643, width: 390, height: 19))
        let appsGroup = page.addGroup(at: CGRect(x: 40, y: 400, width: 620, height: 233))
        let apps = OpenWithApps.available(custom: settings.customApps)
        let disabled = settings.disabledApps
        for (index, app) in apps.prefix(18).enumerated() {
            let x = 20 + CGFloat(index % 3) * 196, y = 196 - CGFloat(index / 3) * 26
            page.addCheckbox(app.name, at: CGRect(x: x, y: y, width: 190, height: 20), isOn: !disabled.contains(app.id),
                             in: appsGroup) { isOn in
                var current = settings.disabledApps
                if isOn { current.remove(app.id) } else { current.insert(app.id) }
                settings.set(disabledApps: current)
                onChange()
            }
        }
        page.addButton("添加 App…", at: CGRect(x: 14, y: 8, width: 110, height: 30), in: appsGroup) {
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
            panel.allowsMultipleSelection = true
            panel.prompt = "添加"
            guard panel.runModal() == .OK else { return }
            let added = panel.urls.map(\.path).filter { !settings.customApps.contains($0) }
            settings.set(customApps: settings.customApps + added)
            onChange()
            rebuild()
        }
        page.addNote("*只列出本机装了的；取消勾选就不在菜单里显示", at: CGRect(x: 134, y: 16, width: 400, height: 14), in: appsGroup)

        // 常用目录：每行一个，可移除；右键单个文件夹选「添加到常用目录」也能加
        page.addTitle("常用目录", at: CGRect(x: 70, y: 360, width: 390, height: 19))
        let favoritesGroup = page.addGroup(at: CGRect(x: 40, y: 50, width: 620, height: 300))
        let favorites = settings.favorites
        if favorites.isEmpty {
            page.addLabel("无", at: CGRect(x: 20, y: 262, width: 400, height: 17), color: .secondaryLabelColor, in: favoritesGroup)
        }
        for (index, path) in favorites.prefix(8).enumerated() {
            let y = 262 - CGFloat(index) * 28
            page.addLabel(FileManager.default.displayName(atPath: path), at: CGRect(x: 20, y: y, width: 120, height: 17),
                          in: favoritesGroup)
            page.addLabel(path, at: CGRect(x: 146, y: y, width: 380, height: 17), color: .secondaryLabelColor, in: favoritesGroup)
            page.addButton("移除", at: CGRect(x: 530, y: y - 7, width: 70, height: 30), in: favoritesGroup) {
                settings.set(favorites: settings.favorites.filter { $0 != path })
                onChange()
                rebuild()
            }
        }
        page.addButton("添加文件夹…", at: CGRect(x: 14, y: 8, width: 120, height: 30), in: favoritesGroup) {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = true
            panel.prompt = "添加"
            guard panel.runModal() == .OK else { return }
            let added = panel.urls.map(\.path).filter { !settings.favorites.contains($0) }
            settings.set(favorites: settings.favorites + added)
            onChange()
            rebuild()
        }
        page.addNote("*出现在「复制到 ▸」「移动到 ▸」里；右键单个文件夹选「添加到常用目录」也能加",
                     at: CGRect(x: 144, y: 16, width: 460, height: 14), in: favoritesGroup)
        return page
    }
}
