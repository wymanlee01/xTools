import AppKit
import ScreenCaptureKit

/// 某块屏幕在按下快捷键那一刻的“冻结”画面
struct FrozenScreen {
    let screen: NSScreen
    let image: CGImage
    /// 图片像素 / 屏幕点，Retina 一般是 2
    var scale: CGFloat { CGFloat(image.width) / screen.frame.width }
}

/// 屏幕上可被识别的窗口（全局坐标，原点在主屏左上）
struct VisibleWindow {
    let frame: CGRect
    let owner: String
}

enum ScreenCapturer {
    private enum CaptureError: Error { case noDisplay }

    /// 只截取指定屏幕，未指定时冻结所有屏幕。
    @MainActor
    static func captureScreens(showsCursor: Bool = false, displayID: CGDirectDisplayID? = nil) async throws -> [FrozenScreen] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screens = NSScreen.screens
        let targets = content.displays.compactMap { display -> (SCDisplay, NSScreen)? in
            guard displayID == nil || displayID == display.displayID,
                  let screen = screens.first(where: { $0.displayID == display.displayID }) else { return nil }
            return (display, screen)
        }
        guard !targets.isEmpty else { throw CaptureError.noDisplay }
        // 同时提交截图请求，全部成功后按原顺序展示遮罩。
        return try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
            for (index, target) in targets.enumerated() {
                let (display, screen) = target
                let config = SCStreamConfiguration()
                config.width = Int(screen.frame.width * screen.backingScaleFactor)
                config.height = Int(screen.frame.height * screen.backingScaleFactor)
                config.showsCursor = showsCursor
                let filter = SCContentFilter(display: display, excludingWindows: [])
                group.addTask {
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    return (index, image)
                }
            }
            var images: [(Int, CGImage)] = []
            for try await result in group { images.append(result) }
            return images.sorted { $0.0 < $1.0 }.map { FrozenScreen(screen: targets[$0.0].1, image: $0.1) }
        }
    }

    /// 当前屏幕上的普通窗口，按从前到后排序（命中测试取第一个）
    static func visibleWindows() -> [VisibleWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return selectableWindows(from: list)
    }

    // 列表在创建截图遮罩之前获取，保留 xTools 自己的设置、OCR 和贴图窗口。
    static func selectableWindows(from list: [[String: Any]]) -> [VisibleWindow] {
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? Int32,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { return nil }
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            guard isSelectable(layer: info[kCGWindowLayer as String] as? Int ?? -1,
                               alpha: info[kCGWindowAlpha as String] as? Double ?? 1,
                               size: bounds.size, bundleID: bundleID) else { return nil }
            return VisibleWindow(frame: bounds, owner: info[kCGWindowOwnerName as String] as? String ?? "")
        }
    }

    /// 某个窗口能不能被窗口识别选中
    /// - 层级 0~1000：普通窗口、浮动面板、菜单栏都能选中，桌面（负层级）除外
    /// - 程序坞在主屏上铺了一个整屏大小的透明窗口，层级比普通窗口高，不排除的话光标在哪都只能选中整屏
    /// - 全透明、太小的窗口（比如某些工具放的 1×1 窗口）不选
    static func isSelectable(layer: Int, alpha: Double, size: CGSize, bundleID: String?) -> Bool {
        guard (0...1000).contains(layer), alpha > 0.05, size.width > 20, size.height > 20 else { return false }
        return bundleID != "com.apple.dock"
    }
}

extension NSScreen {
    /// 屏幕对应的 CGDirectDisplayID，用来和 ScreenCaptureKit 的显示器对上
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
