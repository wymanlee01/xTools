import Foundation
import Security
import Testing
@testable import AppUpdater

struct VersionTests {
    @Test func 按段比较数字() throws {
        #expect(try #require(Version("v0.2.0")) > #require(Version("0.1.9")))
        #expect(try #require(Version("1.10")) > #require(Version("1.9.9")))
        #expect(try #require(Version("1.2")) == #require(Version("1.2.0")))
        #expect(Version("0.1.0")?.description == "0.1.0")
    }

    @Test func 不是版本号返回nil() {
        #expect(Version("") == nil)
        #expect(Version("latest") == nil)
        #expect(Version("1.2-beta") == nil)
    }
}

struct GitHubReleaseTests {
    let json = """
    {"tag_name": "v0.2.0", "name": "xTools 0.2.0", "body": "- 新增检查更新",
     "html_url": "https://github.com/wymanlee01/xTools/releases/tag/v0.2.0",
     "assets": [
       {"name": "source.tar.gz", "size": 10, "browser_download_url": "https://example.com/source.tar.gz"},
       {"name": "xTools-win-Portable.zip", "size": 10, "browser_download_url": "https://example.com/xTools-win-Portable.zip"},
       {"name": "xTools-0.2.0-full.nupkg", "size": 10, "browser_download_url": "https://example.com/xTools-0.2.0-full.nupkg"},
       {"name": "xTools-0.2.0.zip", "size": 2048, "browser_download_url": "https://example.com/xTools-0.2.0.zip"}
     ]}
    """

    @Test func 只认Mac安装包不会选到Windows文件() throws {
        let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
        #expect(release.version?.description == "0.2.0")
        #expect(release.notes == "- 新增检查更新")
        #expect(release.appArchive?.name == "xTools-0.2.0.zip")
    }

    @Test func 同版本与本地领先分别显示且都不允许降级() throws {
        let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
        let same = UpdateStatus.compare(release, to: try #require(Version("0.2")))
        #expect(same.subtitle == "已是最新版本")
        #expect(!same.hasUpdate && same.buttonTitle == "检查更新")
        let ahead = UpdateStatus.compare(release, to: try #require(Version("0.2.1")))
        #expect(ahead.subtitle == "最新正式版 0.2.0")
        #expect(!ahead.hasUpdate && ahead.buttonTitle == "检查更新")
    }

    @Test func 手动检查仍可更新已跳过的版本() throws {
        let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
        let current = try #require(Version("0.1.9"))
        let skipped = UpdateStatus.compare(release, to: current, skipped: "0.2.0")
        #expect(!skipped.hasUpdate && skipped.buttonTitle == "检查更新")
        let available = UpdateStatus.compare(release, to: current)
        #expect(available.hasUpdate && !available.isBusy)
        #expect(available.subtitle == "发现新版本 0.2.0")
        #expect(available.buttonTitle == "立即更新")
    }

    @Test func 检查和安装时防止重复点击() throws {
        #expect(UpdateStatus.checking.isBusy)
        #expect(UpdateStatus.checking.buttonTitle == "检查中…")
        let installing = UpdateStatus.installing(try #require(Version("0.2.0")))
        #expect(installing.isBusy && !installing.hasUpdate)
        #expect(installing.subtitle == "正在安装版本 0.2.0…")
    }

    @Test func 无效版本或缺少安装包时可以重试() throws {
        for broken in [json.replacingOccurrences(of: "v0.2.0", with: "invalid"),
                       json.replacingOccurrences(of: "xTools-0.2.0.zip", with: "other.zip")] {
            let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(broken.utf8))
            let state = UpdateStatus.compare(release, to: try #require(Version("0.1.0")))
            #expect(!state.hasUpdate && !state.isBusy)
            #expect(state.detail != nil && state.buttonTitle == "重新检查")
        }
    }
}

struct UpdateInstallerTests {
    /// 在临时目录造一个最小的 .app 并用 ditto 打成 zip（和 release.sh 一样带外层文件夹）
    func makeZip(bundleID: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("updater-tests-\(UUID().uuidString)")
        let app = folder.appendingPathComponent("xTools.app/Contents")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleExecutable": "xTools", "CFBundlePackageType": "APPL"]
        try (plist as NSDictionary).write(to: app.appendingPathComponent("Info.plist"))
        let zip = folder.appendingPathComponent("xTools-9.9.9.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--keepParent", folder.appendingPathComponent("xTools.app").path, zip.path]
        try process.run()
        process.waitUntilExit()
        return zip
    }

    func requirement() throws -> SecRequirement {
        var requirement: SecRequirement?
        let status = SecRequirementCreateWithString("identifier \"io.github.wymanlee01.xtools\" and anchor apple generic" as CFString,
                                                    [], &requirement)
        #expect(status == errSecSuccess)
        return try #require(requirement)
    }

    @Test func 解压出app() throws {
        let app = try UpdateInstaller.extractApp(from: makeZip(bundleID: "io.github.wymanlee01.xtools"))
        #expect(app.lastPathComponent == "xTools.app")
    }

    @Test func bundle不对或没签名时拒绝安装() throws {
        let other = try UpdateInstaller.extractApp(from: makeZip(bundleID: "com.example.other"))
        #expect(throws: UpdateError.self) { try UpdateInstaller.verify(other, bundleID: "io.github.wymanlee01.xtools", requirement: requirement()) }
        let unsigned = try UpdateInstaller.extractApp(from: makeZip(bundleID: "io.github.wymanlee01.xtools"))
        #expect(throws: UpdateError.self) { try UpdateInstaller.verify(unsigned, bundleID: "io.github.wymanlee01.xtools", requirement: requirement()) }
    }
}
