import Testing
@testable import FeatureOCR

struct OCRWarmupTests {
    @Test func 中英文样图能触发文字识别() async {
        let task = OCRWarmup.schedule(delay: .zero)
        #expect(await task.value)
    }

    @Test func 延迟期间取消会跳过预热() async {
        let task = OCRWarmup.schedule(delay: .seconds(30))
        task.cancel()
        #expect(await task.value == false)
    }
}
