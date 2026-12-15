import AppKit

enum OCRWarmup {
    /// 预热和用户请求各自持有取消令牌，用户识别无需等待预热返回。
    static func schedule(delay: Duration = .seconds(3)) -> Task<Bool, Never> {
        Task.detached(priority: .utility) {
            do { try await Task.sleep(for: delay) } catch { return false }
            let cancellation = RecognitionCancellation()
            return await withTaskCancellationHandler {
                autoreleasepool {
                    guard !cancellation.isCancelled, let image = sampleImage() else { return false }
                    let start = ContinuousClock.now
                    let lines = TextRecognizer.textLines(in: image, cancellation: cancellation)
                    let success = !cancellation.isCancelled && !lines.isEmpty
                    TextRecognizer.log.debug("预热耗时 \(start.duration(to: .now).description, privacy: .public)，成功 \(success)")
                    return success
                }
            } onCancel: {
                cancellation.cancel()
            }
        }
    }

    // 空白图可能只触发文字检测，使用真实字形让 Vision 也执行中英文识别。
    private static func sampleImage() -> CGImage? {
        guard let bitmap = CGContext(data: nil, width: 400, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        bitmap.setFillColor(CGColor.white)
        bitmap.fill(CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
        let text = NSAttributedString(string: "文字识别 xTools 123", attributes: [
            .font: NSFont.systemFont(ofSize: 36), .foregroundColor: NSColor.black
        ])
        bitmap.textPosition = CGPoint(x: 24, y: 36)
        CTLineDraw(CTLineCreateWithAttributedString(text), bitmap)
        return bitmap.makeImage()
    }
}
