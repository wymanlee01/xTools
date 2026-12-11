import AppKit
import Testing
@testable import FeatureRecord

@MainActor
struct RecordingRegressionTests {
    @Test func 保存同名录像不会覆盖旧文件() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("xtools-record-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = folder.appendingPathComponent("record.mp4")
        try Data("old".utf8).write(to: original)
        let second = RecordModule.availableOutputURL(original)
        #expect(second.lastPathComponent == "record 2.mp4")
        try Data("second".utf8).write(to: second)
        #expect(RecordModule.availableOutputURL(original).lastPathComponent == "record 3.mp4")
        #expect(try Data(contentsOf: original) == Data("old".utf8))
    }
    @Test func 取消倒计时不会启动录制() async throws {
        let window = CountdownWindow(center: .zero)
        var started = false
        window.run(seconds: 1) { started = true }
        window.cancel()
        try await Task.sleep(nanoseconds: 1_200_000_000)
        #expect(!started)
        #expect(!window.isVisible)
    }
}
