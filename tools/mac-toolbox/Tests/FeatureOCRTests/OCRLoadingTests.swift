import AppKit
import Testing
import ToolboxCore
@testable import FeatureOCR

struct OCRLoadingTests {
    private enum Failure: Error { case engine }

    @MainActor
    @Test func 只有慢请求显示进度且后续慢请求也能取消() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        let store = SettingsStore(defaults: UserDefaults(suiteName: "xtools.ocr.\(UUID())")!)
        store.scoped("ocr").set("", for: "hotkey")
        store.scoped("ocr").set(true, for: "copyWithoutWindow")
        let gate = DispatchSemaphore(value: 0)
        let module = OCRModule { image, _ in
            if image.width == 1 { return .qrCodes(["二维码"]) }
            guard gate.wait(timeout: .now() + 5) == .success else { throw Failure.engine }
            return .lines(["识别成功"])
        }
        defer { gate.signal(); module.stop(); board.releaseGlobally() }
        module.start(context: ToolContext(settings: store, hotkeys: HotkeyCenter(), permissions: PermissionCenter(),
                                          pasteboard: PasteboardService(pasteboard: board), services: ServiceRegistry()))
        #expect(module.recognition == nil)
        func image(_ width: Int) throws -> CGImage {
            try #require(CGContext(data: nil, width: width, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        }
        module.recognize(image: try image(1), frame: nil)
        await module.recognition?.value
        try await Task.sleep(for: .milliseconds(250))
        #expect(module.progress == nil)
        #expect(board.string(forType: .string) == "二维码")
        let sample = try image(16)
        module.recognize(image: sample, frame: nil)
        #expect(module.progress == nil)
        func waitForProgress() async throws {
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            while module.progress == nil && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(module.progress != nil)
        }
        try await waitForProgress()
        gate.signal()
        await module.recognition?.value
        #expect(module.progress == nil)
        #expect(board.string(forType: .string) == "识别成功")

        module.recognize(image: sample, frame: nil)
        #expect(module.progress == nil)
        try await waitForProgress()
        board.clearContents()
        board.setString("更新的内容", forType: .string)
        let pending = module.recognition
        module.stop()
        gate.signal()
        await pending?.value
        #expect(module.progress == nil)
        #expect(board.string(forType: .string) == "更新的内容")
    }
}
