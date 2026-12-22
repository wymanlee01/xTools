import CoreGraphics

/// 只匹配竖直位移。匹配用横向缩小的灰度图，接缝和输出保留原始分辨率。
struct ScrollStitcher {
    static let maxHeight = 32_767
    static let maxPixels = 64_000_000

    enum Update: Equatable {
        case ready
        case unchanged
        case appended
        case noOverlap
        case limitReached
    }

    private struct Frame {
        let image: CGImage
        let luminance: [UInt8]

        init?(_ image: CGImage) {
            guard let gray = CGContext(data: nil, width: Self.columns, height: image.height,
                                       bitsPerComponent: 8, bytesPerRow: Self.columns,
                                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
                  let data = gray.data else { return nil }
            gray.interpolationQuality = .medium
            gray.draw(image, in: CGRect(x: 0, y: 0, width: Self.columns, height: image.height))
            self.image = image
            luminance = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self),
                                                  count: Self.columns * image.height))
        }

        static let columns = 48
        /// 避开左右边缘（尤其是右侧滚动条）
        static let activeColumns = 2..<(columns - 3)
    }

    private var previous: Frame?
    private var strips: [CGImage] = []
    private var tailStart = 0
    private var bottomExtension: CGImage?
    private(set) var width = 0
    private(set) var height = 0
    private(set) var appendCount = 0

    var outputHeight: Int { height + (bottomExtension?.height ?? 0) }

    var maxHeightForWidth: Int {
        width > 0 ? min(Self.maxHeight, Self.maxPixels / width) : Self.maxHeight
    }

    mutating func setBottomExtension(_ image: CGImage?) {
        guard let image else { bottomExtension = nil; return }
        guard width > 0, image.width == width, image.height > 0,
              height + image.height <= Self.maxHeight,
              (height + image.height) * width <= Self.maxPixels else { return }
        bottomExtension = image
    }

    mutating func reset() {
        previous = nil
        strips.removeAll()
        tailStart = 0
        bottomExtension = nil
        width = 0
        height = 0
        appendCount = 0
    }

    mutating func append(_ image: CGImage) -> Update {
        guard image.width >= 32, image.height >= 64, let frame = Frame(image) else { return .noOverlap }
        guard let previous else {
            self.previous = frame
            width = image.width
            height = image.height
            return .ready
        }
        guard previous.image.width == image.width, previous.image.height == image.height else { return .noOverlap }

        let still = error(previous, frame, shift: 0)
        guard still > 0.15 else { return .unchanged }

        // 保留至少约三成重叠。正负方向都参与匹配，回滚时不会向下追加。
        let maximumShift = image.height * 7 / 10
        var bestShift = 0
        var bestError = still
        var scores = Array(repeating: 0.0, count: 2 * maximumShift + 1)
        for shift in -maximumShift...maximumShift where shift != 0 {
            let score = error(previous, frame, shift: shift)
            scores[shift + maximumShift] = score
            if score < bestError {
                bestError = score
                bestShift = shift
            }
        }
        guard bestShift != 0,
              bestError < min(3.5, still * 0.65) || (bestError < 0.25 && still > 0.35)
        else { return .noOverlap }
        let ambiguous = scores.enumerated().contains { index, score in
            let shift = index - maximumShift
            return shift != 0 && abs(shift - bestShift) > 2 && score <= bestError + 0.12
        }
        guard !ambiguous, bestShift > 0 else { return .noOverlap }

        // 在重叠中间接缝。初始帧保留顶部，最后一帧保留底部，减少固定页眉页脚重复。
        let seam = (image.height + bestShift) / 2
        let newHeight = height + bestShift
        guard newHeight <= Self.maxHeight, newHeight * image.width <= Self.maxPixels else { return .limitReached }
        if seam > tailStart {
            let start = tailStart
            guard let strip = autoreleasepool(invoking: {
                Self.copyStrip(from: previous.image, start: start, end: seam)
            }) else { return .noOverlap }
            strips.append(strip)
        }
        tailStart = seam - bestShift
        self.previous = frame
        height = newHeight
        appendCount += 1
        return .appended
    }

    func previewImage(maxWidth: Int = 220, maxHeight: Int = 600) -> CGImage? {
        let total = outputHeight
        guard let image = previous?.image, total > 0, image.width > 0 else { return nil }
        let scale = min(Double(maxWidth) / Double(image.width), Double(maxHeight) / Double(total), 1.0)
        let outW = max(1, Int((Double(image.width) * scale).rounded()))
        let outH = max(1, Int((Double(total) * scale).rounded()))
        guard let tail = image.cropping(to: CGRect(x: 0, y: tailStart, width: image.width, height: image.height - tailStart)),
              let canvas = Self.canvas(width: outW, height: outH) else { return nil }
        canvas.interpolationQuality = .low
        var y = Double(total)
        for strip in strips {
            y -= Double(strip.height)
            canvas.draw(strip, in: CGRect(x: 0, y: y * scale, width: Double(outW), height: Double(strip.height) * scale))
        }
        y -= Double(tail.height)
        canvas.draw(tail, in: CGRect(x: 0, y: y * scale, width: Double(outW), height: Double(tail.height) * scale))
        if let bottomExtension {
            canvas.draw(bottomExtension, in: CGRect(x: 0, y: 0, width: Double(outW), height: Double(bottomExtension.height) * scale))
        }
        return canvas.makeImage()
    }

    func render() -> CGImage? {
        let total = outputHeight
        guard let image = previous?.image,
              let tail = image.cropping(to: CGRect(x: 0, y: tailStart, width: image.width, height: image.height - tailStart)),
              let canvas = Self.canvas(width: image.width, height: total) else { return nil }
        var y = total
        for strip in strips {
            y -= strip.height
            canvas.draw(strip, in: CGRect(x: 0, y: y, width: strip.width, height: strip.height))
        }
        y -= tail.height
        canvas.draw(tail, in: CGRect(x: 0, y: y, width: tail.width, height: tail.height))
        if let bottomExtension {
            canvas.draw(bottomExtension, in: CGRect(x: 0, y: 0, width: bottomExtension.width, height: bottomExtension.height))
        }
        return canvas.makeImage()
    }

    /// 比较重叠区的绝对灰度差。避开两端，压低个别变化行对整体匹配的影响。
    private func error(_ previous: Frame, _ current: Frame, shift: Int) -> Double {
        let margin = previous.image.height / 10
        let overlap = previous.image.height - abs(shift) - 2 * margin
        let oldStart = margin + max(0, shift)
        let newStart = margin + max(0, -shift)
        let columns = Frame.columns
        let active = Frame.activeColumns
        let rows = min(36, overlap)
        var cost = 0
        for row in 0..<rows {
            let y = row * overlap / rows
            let oldIndex = (oldStart + y) * columns
            let newIndex = (newStart + y) * columns
            var difference = 0
            for column in active {
                difference += abs(Int(previous.luminance[oldIndex + column]) - Int(current.luminance[newIndex + column]))
            }
            cost += min(difference, 16 * active.count)
        }
        return Double(cost) / Double(rows * active.count)
    }

    private static func copyStrip(from image: CGImage, start: Int, end: Int) -> CGImage? {
        let height = end - start
        guard let strip = image.cropping(to: CGRect(x: 0, y: start, width: image.width, height: height)),
              let canvas = canvas(width: image.width, height: height) else { return nil }
        canvas.draw(strip, in: CGRect(x: 0, y: 0, width: image.width, height: height))
        return canvas.makeImage()
    }

    private static func canvas(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }
}
