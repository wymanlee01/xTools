import AppKit
import AppUpdater
import ToolboxCore

/// 启动和打开通用设置时静默检查，只有点击「立即更新」才询问是否安装。
@MainActor
final class UpdateController {
    static let autoCheckKey = "general.autoCheckUpdates"
    private static let lastCheckKey = "general.lastUpdateCheck"
    private static let skippedKey = "general.skippedUpdateVersion"

    private let settings: SettingsStore
    private let repo: String?
    let currentVersion: Version
    private(set) var state: UpdateStatus = .unchecked {
        didSet { onChange?(state) }
    }
    var onChange: ((UpdateStatus) -> Void)? {
        didSet { onChange?(state) }
    }

    init(settings: SettingsStore, bundle: Bundle = .main) {
        self.settings = settings
        repo = bundle.object(forInfoDictionaryKey: "XToolsUpdateRepo") as? String
        currentVersion = Version(bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") ?? Version("0")!
    }

    func checkOnLaunch() {
        let last = settings.double(Self.lastCheckKey, default: 0)
        guard Date().timeIntervalSince1970 - last > 24 * 3600 else { return }
        checkIfEnabled()
    }

    func checkIfEnabled() {
        guard settings.bool(Self.autoCheckKey, default: true) else { return }
        check(automatic: true)
    }

    @objc func performAction() {
        guard !state.isBusy else { return }
        guard case .available(let version, let release) = state else {
            check(automatic: false)
            return
        }
        guard askToInstall(release, version: version) else { return }
        state = .installing(version)
        Task {
            await install(release, version: version)
            state = .available(version, release)
        }
    }

    private func check(automatic: Bool) {
        guard !state.isBusy else { return }
        guard let repo, !repo.isEmpty else {
            state = .failed("未配置 GitHub 更新地址。")
            return
        }
        state = .checking
        Task {
            do {
                let release = try await UpdateChecker.latestRelease(repo: repo)
                let skipped = automatic ? settings.string(Self.skippedKey, default: "") : nil
                let result = UpdateStatus.compare(release, to: currentVersion, skipped: skipped)
                if case .failed = result {
                    state = result
                    return
                }
                settings.set(Date().timeIntervalSince1970, for: Self.lastCheckKey)
                state = result
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// 发现新版本的弹窗，返回是否要安装
    private func askToInstall(_ release: GitHubRelease, version: Version) -> Bool {
        let alert = NSAlert()
        alert.messageText = "发现新版本 xTools \(version)"
        let notes = (release.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        alert.informativeText = "当前版本 \(currentVersion)" + (notes.isEmpty ? "" : "\n\n" + String(notes.prefix(800)))
        alert.addButton(withTitle: "安装并重启")
        alert.addButton(withTitle: "以后再说")
        alert.addButton(withTitle: "跳过这个版本")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertThirdButtonReturn:
            settings.set(version.description, for: Self.skippedKey)
            state = .skipped(version)
            return false
        default: return false
        }
    }

    /// 下载 → 解压 → 校验签名 → 替换当前 app → 退出并重新打开
    private func install(_ release: GitHubRelease, version: Version) async {
        do {
            guard let asset = release.appArchive else { throw UpdateError.noArchive }
            // 先确认当前 app 能用来校验，再下载
            let requirement = try UpdateInstaller.currentRequirement()
            HUD.show("正在下载 xTools \(version)…")
            let zip = try await UpdateInstaller.download(asset)
            let newApp = try UpdateInstaller.extractApp(from: zip)
            try UpdateInstaller.verify(newApp, bundleID: Bundle.main.bundleIdentifier ?? "", requirement: requirement)
            let current = Bundle.main.bundleURL
            try UpdateInstaller.replace(current, with: newApp)
            try UpdateInstaller.relaunchAfterExit(current)
            NSApp.terminate(nil)
        } catch {
            let alert = NSAlert()
            alert.messageText = "安装更新失败"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "打开下载页")
            alert.addButton(withTitle: "关闭")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(release.pageURL) }
        }
    }
}
