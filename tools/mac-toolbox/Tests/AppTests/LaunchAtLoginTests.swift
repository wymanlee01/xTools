import Foundation
import ServiceManagement
import Testing
import ToolboxCore
@testable import App

@MainActor
struct LaunchAtLoginTests {
    private let settings = SettingsStore(defaults: UserDefaults(suiteName: "xtools.tests.\(UUID())")!)

    private func launch(_ status: SMAppService.Status, isApp: Bool = true, register: () throws -> Void) {
        GeneralSettingsPage.applyLaunchAtLoginDefault(settings: settings, isApp: isApp, status: status, register: register)
    }

    @Test func 首次启动默认注册且手动关闭后不会重新开启() {
        var count = 0
        launch(.notRegistered) { count += 1 }
        #expect(count == 1)
        launch(.notRegistered) { count += 1 }
        #expect(count == 1)
        settings.reset()
        launch(.notRegistered) { count += 1 }
        #expect(count == 2)
    }

    @Test(arguments: [SMAppService.Status.enabled, .requiresApproval])
    func 尊重已有登录项和系统授权状态(_ status: SMAppService.Status) {
        launch(status) { Issue.record("不应重复注册") }
        launch(.notRegistered) { Issue.record("用户移除后不应重新注册") }
    }

    @Test func 非应用包或注册失败时不标记为已初始化() {
        launch(.notRegistered, isApp: false) { Issue.record("不应注册命令行程序") }
        launch(.notFound) { Issue.record("找不到服务时不应注册") }
        var count = 0
        launch(.notRegistered) {
            count += 1
            throw CocoaError(.fileNoSuchFile)
        }
        launch(.notRegistered) { count += 1 }
        #expect(count == 2)
    }
}
