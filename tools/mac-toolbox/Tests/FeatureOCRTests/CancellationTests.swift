import Testing
import Vision
@testable import FeatureOCR

private final class CancellationSpy: VNRecognizeTextRequest, @unchecked Sendable {
    var cancellationCount = 0
    override func cancel() { cancellationCount += 1; super.cancel() }
}

struct CancellationTests {
    @Test func 请求建立之前取消也能取消Vision请求() {
        let token = RecognitionCancellation()
        token.cancel()
        let request = CancellationSpy()
        token.attach(request)
        #expect(token.isCancelled)
        #expect(request.cancellationCount > 0)
    }
    @Test func 取消已开始的请求() {
        let token = RecognitionCancellation()
        let request = CancellationSpy()
        token.attach(request)
        token.cancel()
        token.cancel()
        #expect(request.cancellationCount > 0)
    }
}
