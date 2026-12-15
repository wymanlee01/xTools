import AppKit
import ToolboxCore
import Testing
@testable import FeatureFinderMenu
import FinderMenuShared

struct FinderMenuTests {
    @Test func 选中文件时每项路径占一行() {
        let text = FinderPaths.copyText(selected: [URL(fileURLWithPath: "/tmp/a.txt"), URL(fileURLWithPath: "/tmp/b c")],
                                        target: URL(fileURLWithPath: "/tmp"))
        #expect(text == "/tmp/a.txt\n/tmp/b c")
    }

    @Test func 空白处右键拷贝当前目录() {
        #expect(FinderPaths.copyText(selected: [], target: URL(fileURLWithPath: "/Users/me/Desktop")) == "/Users/me/Desktop")
        #expect(FinderPaths.copyText(selected: [], target: nil) == nil)
    }

    @Test func 报到和配置能编解码() throws {
        let config = FinderConfig(version: "0.1.4", running: true)
        let json = try #require(String(data: JSONEncoder().encode(config), encoding: .utf8))
        let note = Notification(name: FinderChannel.config, object: json)
        #expect(FinderChannel.decode(FinderConfig.self, from: note) == config)
        // 内容不对时解不出来，不会崩
        #expect(FinderChannel.decode(FinderHello.self, from: Notification(name: FinderChannel.hello, object: "坏数据")) == nil)
        #expect(FinderChannel.decode(FinderHello.self, from: Notification(name: FinderChannel.hello, object: nil)) == nil)
    }

    @Test func 扩展版本不一致且没重启过才重启() {
        #expect(FinderExtensionStatus.needsRestart(extensionVersion: "0.1.3", appVersion: "0.1.4", restartedAlready: false))
        #expect(!FinderExtensionStatus.needsRestart(extensionVersion: "0.1.3", appVersion: "0.1.4", restartedAlready: true))
        #expect(!FinderExtensionStatus.needsRestart(extensionVersion: "0.1.4", appVersion: "0.1.4", restartedAlready: false))
    }
}

/// 文件操作：用临时目录真实地建、复制、移动
struct FileOpsTests {
    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("finder-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func make(_ path: String, folder: Bool = false) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: folder ? url : url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !folder { try Data("x".utf8).write(to: url) }
        return url
    }

    @Test func 重名时依次加序号() {
        let taken: Set<String> = ["/d/未命名.txt", "/d/未命名 2.txt", "/d/文件夹.v1"]
        let exists: (URL) -> Bool = { taken.contains($0.path) }
        let dir = URL(fileURLWithPath: "/d")
        #expect(FileOps.uniqueURL(for: "新.txt", in: dir, exists: exists).lastPathComponent == "新.txt")
        #expect(FileOps.uniqueURL(for: "未命名.txt", in: dir, exists: exists).lastPathComponent == "未命名 3.txt")
        // 文件夹名里的点不当后缀
        #expect(FileOps.uniqueURL(for: "文件夹.v1", in: dir, keepExtension: false, exists: exists).lastPathComponent == "文件夹.v1 2")
    }

    @Test func 移动到别的目录且重名时保留两者() throws {
        let a = try make("src/a.txt")
        _ = try make("dst/a.txt")
        let result = FileOps.transfer([a], to: root.appendingPathComponent("dst"), move: true)
        #expect(result.done.map(\.lastPathComponent) == ["a 2.txt"])
        #expect(!FileManager.default.fileExists(atPath: a.path))
    }

    @Test func 复制保留原文件() throws {
        let a = try make("src/a.txt")
        let result = FileOps.transfer([a], to: root.appendingPathComponent("src"), move: false)
        #expect(result.done.map(\.lastPathComponent) == ["a 2.txt"])
        #expect(FileManager.default.fileExists(atPath: a.path))
    }

    @Test func 移动到原目录跳过() throws {
        let a = try make("src/a.txt")
        let result = FileOps.transfer([a], to: root.appendingPathComponent("src"), move: true)
        #expect(result.skipped == 1 && result.done.isEmpty && result.errors.isEmpty)
    }

    @Test func 文件夹不能放进自己的子目录() throws {
        let folder = try make("src", folder: true)
        let child = try make("src/child", folder: true)
        #expect(FileOps.transfer([folder], to: child, move: true).errors.count == 1)
        #expect(FileOps.transfer([folder], to: folder, move: false).errors.count == 1)
        #expect(FileManager.default.fileExists(atPath: child.path))
    }

    @Test func 用App打开的目录() throws {
        let folder = try make("proj", folder: true)
        let file = try make("proj/main.swift")
        let current = root
        #expect(FileOps.directoryToOpen(selected: [folder], current: current, isDirectory: FileOps.isDirectory) == folder)
        #expect(FileOps.directoryToOpen(selected: [file], current: current, isDirectory: FileOps.isDirectory)?.path == folder.path)
        #expect(FileOps.directoryToOpen(selected: [], current: current, isDirectory: FileOps.isDirectory) == current)
    }

    @Test func 内置模板都能生成() throws {
        for template in FinderTemplates.builtins {
            let file = try FinderTemplates.create(template, in: root)
            #expect(file.lastPathComponent == template.fileName)
        }
        // 再建一次重名加序号
        #expect(try FinderTemplates.create(FinderTemplates.builtins[0], in: root).lastPathComponent == "未命名 2.txt")
        // docx、xlsx 是 zip 包（PK 开头），rtf 以 {\rtf 开头
        for ext in ["docx", "xlsx"] {
            let data = try Data(contentsOf: root.appendingPathComponent("未命名.\(ext)"))
            #expect(data.prefix(2) == Data("PK".utf8))
        }
        let rtf = try String(contentsOf: root.appendingPathComponent("未命名.rtf"), encoding: .utf8)
        #expect(rtf.hasPrefix("{\\rtf"))
    }

    @Test func 自定义模板按文件名生成() throws {
        let folder = try make("templates", folder: true)
        _ = try make("templates/周报.xlsx")
        _ = try make("templates/.DS_Store")
        let custom = FinderTemplates.custom(in: folder)
        #expect(custom.map(\.fileName) == ["周报.xlsx"])
        #expect(custom.first?.title == "周报")
        let created = try FinderTemplates.create(try #require(custom.first), in: root)
        #expect(created.lastPathComponent == "周报.xlsx")
    }

    @Test func 剪切在剪贴板变化或文件不在后失效() {
        let a = URL(fileURLWithPath: "/a"), b = URL(fileURLWithPath: "/b")
        #expect(CutBoard.pending(items: [a, b], cutChangeCount: 5, currentChangeCount: 5) { _ in true } == [a, b])
        #expect(CutBoard.pending(items: [a, b], cutChangeCount: 5, currentChangeCount: 6) { _ in true }.isEmpty)
        #expect(CutBoard.pending(items: [a, b], cutChangeCount: 5, currentChangeCount: 5) { $0 == b } == [b])
        #expect(CutBoard.pending(items: [a], cutChangeCount: nil, currentChangeCount: 5) { _ in true }.isEmpty)
    }

    @Test func 命令能编解码() throws {
        let command = FinderCommand(action: .copyTo, items: ["/a b/c.txt"], directory: "/a b", arg: nil)
        let json = try #require(String(data: JSONEncoder().encode(command), encoding: .utf8))
        #expect(FinderChannel.decode(FinderCommand.self, from: Notification(name: FinderChannel.command, object: json)) == command)
    }
}

@MainActor
struct FinderGuideTests {
    @Test(arguments: [true, false])
    func 仅首次启动且未开启扩展时引导(enabled: Bool) throws {
        let suite = "xtools.finder.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func settings() -> FinderMenuSettings {
            FinderMenuSettings(store: SettingsStore(defaults: defaults).scoped("finder"))
        }
        #expect(settings().shouldShowExtensionGuide(enabled: enabled) == !enabled)
        #expect(!settings().shouldShowExtensionGuide(enabled: false))
    }

    @Test func 扩展状态变化后更新引导() throws {
        _ = NSApplication.shared
        let row = FinderExtensionRow()
        let action = try #require(row.arrangedSubviews.compactMap { $0 as? NSButton }.first)
        let labels = try #require(row.arrangedSubviews.compactMap { $0 as? NSStackView }.first)
        row.update(enabled: false)
        let hint = try #require(labels.arrangedSubviews.last)
        #expect(!hint.isHidden && action.title == "前往开启…")
        row.update(enabled: true)
        #expect(hint.isHidden && action.title == "管理扩展…")
        NotificationCenter.default.post(name: FinderExtensionStatus.didConnect, object: nil)
        let enabled = FinderExtensionStatus.isEnabled
        #expect(hint.isHidden == enabled)
        let module = FinderMenuModule()
        #expect(module.menuItems().map(\.title) == (enabled ? [] : ["开启访达右键功能…"]))
    }
}
