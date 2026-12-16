import CoreGraphics

/// 在冻结画面里寻找有四条连续边的面板。每屏只分析一次，鼠标移动时只需命中测试。
enum SmartRegionDetector {
    private struct Edge {
        let position: Int
        let start: Int
        let end: Int
    }

    static func detect(in image: CGImage, scale: CGFloat) -> [CGRect] {
        guard scale >= 1 else { return [] }
        // 以屏幕点为单位，Retina 屏上的细描边也会参与采样。
        let width = Int((CGFloat(image.width) / scale).rounded())
        let height = Int((CGFloat(image.height) / scale).rounded())
        guard width >= 64, height >= 40, !Task.isCancelled,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = context.data else { return [] }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        let regions = withExtendedLifetime(context) {
            let rows = edges(pixels, count: height, length: width, across: width, along: 1, minimum: 42)
            let columns = edges(pixels, count: width, length: height, across: 1, along: width, minimum: 24)
            return rectangles(rows: rows, columns: columns, height: height)
        }
        var refined: [CGRect] = []
        for region in regions {
            if Task.isCancelled { return [] }
            let rect = CGRect(x: region.minX * scale, y: (CGFloat(height) - region.maxY) * scale,
                              width: region.width * scale, height: region.height * scale)
            let crop = refinedPixelRect(rect, in: image, scale: scale)
            refined.append(CGRect(x: crop.minX / scale, y: CGFloat(height) - crop.maxY / scale,
                                  width: crop.width / scale, height: crop.height / scale))
        }
        return refined.sorted { $0.width * $0.height < $1.width * $1.height }
    }

    // 降采样后，背景和半透明描边可能落在同一个屏幕点。回到原图逐边校准，
    // 只读边缘的窄条，保持整像素坐标，避免导出时再次向外取整。
    static func refinedPixelRect(_ rect: CGRect, in image: CGImage, scale: CGFloat) -> CGRect {
        let depth = Int(scale.rounded(.up)) + 2
        guard rect.width > CGFloat(depth * 2), rect.height > CGFloat(depth * 2),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return rect }
        func trim(vertical: Bool, reversed: Bool) -> CGFloat {
            let length = Int(vertical ? rect.height : rect.width)
            let width = vertical ? depth + 1 : length
            let height = vertical ? length : depth + 1
            let x = vertical ? (reversed ? rect.maxX - CGFloat(depth) : rect.minX - 1) : rect.minX
            let y = vertical ? rect.minY : (reversed ? rect.maxY - CGFloat(depth) : rect.minY - 1)
            let strip = CGRect(x: x, y: y, width: CGFloat(width), height: CGFloat(height))
            guard let part = image.cropping(to: strip), part.width == width, part.height == height,
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
                  let data = context.data else { return 0 }
            context.draw(part, in: CGRect(origin: .zero, size: strip.size))
            let pixels = data.assumingMemoryBound(to: UInt8.self)
            let across = (vertical ? 4 : width * 4) * (reversed ? -1 : 1)
            let along = vertical ? width * 4 : 4
            let origin = reversed ? (depth - 1) * abs(across) : across
            return withExtendedLifetime(context) {
                // 略过圆角，最多向内检查一个屏幕点。只有连续的内边界才可用于校准。
                let margin = min(length / 4, Int(22 * scale))
                let count = length - 2 * margin
                for distance in 1..<(depth - 1) {
                    var transitions = 0, background = 0, noise = 0
                    for offset in margin..<(length - margin) {
                        let first = origin + offset * along
                        let i = first + distance * across
                        if !contrast(pixels, first, first - across) { background += 1 }
                        if contrast(pixels, i - across, i - across - along) &&
                            !contrast(pixels, i, i - along) { noise += 1 }
                        if contrast(pixels, i, i - across) && !contrast(pixels, i, i + across) {
                            transitions += 1
                        }
                    }
                    // 选区首列与背景相连，或描边混入了内侧没有的杂色。保留干净的细描边。
                    if transitions * 4 >= count * 3 && (background * 2 >= count || noise * 20 >= count) {
                        return CGFloat(distance)
                    }
                }
                return 0
            }
        }
        let left = trim(vertical: true, reversed: false)
        let right = trim(vertical: true, reversed: true)
        let top = trim(vertical: false, reversed: false)
        let bottom = trim(vertical: false, reversed: true)
        return CGRect(x: rect.minX + left, y: rect.minY + top,
                      width: rect.width - left - right, height: rect.height - top - bottom)
    }

    private static func contrast(_ pixels: UnsafePointer<UInt8>, _ i: Int, _ j: Int) -> Bool {
        abs(Int(pixels[i]) - Int(pixels[j])) >= 7 ||
        abs(Int(pixels[i + 1]) - Int(pixels[j + 1])) >= 7 ||
        abs(Int(pixels[i + 2]) - Int(pixels[j + 2])) >= 7
    }

    /// 沿边扫描相邻两行（或两列）的色差，允许少量断点，跳过文字和纹理。
    private static func edges(_ pixels: UnsafePointer<UInt8>, count: Int, length: Int,
                              across: Int, along: Int, minimum: Int) -> [Edge] {
        var result: [Edge] = []
        for position in 1..<count {
            if Task.isCancelled { return [] }
            var start = 0, last = -1, hits = 0, stable = 0
            for offset in 0..<length {
                let i = (position * across + offset * along) * 4
                let j = i - across * 4
                if contrast(pixels, i, j) {
                    // 允许背景文字穿过边框，但大多数位置至少一侧颜色应稳定。
                    if offset == 0 || !contrast(pixels, i, i - along * 4) || !contrast(pixels, j, j - along * 4) { stable += 1 }
                    if hits == 0 { start = offset }
                    hits += 1
                    last = offset
                }
                if hits > 0 && (offset - last >= 3 || offset == length - 1) {
                    let span = last + 1 - start
                    if span >= minimum && hits * 5 >= span * 4 && stable * 3 >= hits * 2 {
                        result.append(Edge(position: position, start: start, end: last + 1))
                    }
                    hits = 0
                    stable = 0
                }
            }
        }
        return result
    }

    private static func rectangles(rows: [Edge], columns: [Edge], height: Int) -> [CGRect] {
        // 圆角让直边提前结束，文字或阴影有时使直边多延伸几个点。
        let corner = -4...22
        let vertical = Dictionary(grouping: columns, by: \.position)
        let horizontal = Dictionary(grouping: rows, by: \.position)
        var regions: [CGRect] = []
        for top in rows {
            if Task.isCancelled { return [] }
            // 只在每个角附近找相连的边，避免在复杂画面中两两遍历所有线段。
            func side(from x: Int, direction: Int) -> Edge? {
                var best: Edge?
                var error = Int.max
                for dx in corner {
                    guard let edge = vertical[x + direction * dx]?.first(where: { corner.contains($0.start - top.position) })
                    else { continue }
                    // 圆角两条直边的缩进接近。优先匹配本框，避免吸到相邻卡片。
                    let difference = abs(dx - (edge.start - top.position))
                    if difference < error { best = edge; error = difference }
                }
                return best
            }
            guard let left = side(from: top.start, direction: -1),
                  let right = side(from: top.end, direction: 1),
                  right.position - left.position >= 64, abs(left.end - right.end) <= 12 else { continue }
            // 两排卡片间的空隙也可能符合圆角尺寸。若侧边前还有同宽的顶边，
            // 当前这条其实是上一排的底边。相差 1~2 点的细描边仍允许合并。
            let gap = min(left.start, right.start) - top.position
            if gap >= 3 && (3...gap).contains(where: { offset in
                horizontal[top.position + offset]?.contains {
                    abs($0.start - top.start) <= 2 && abs($0.end - top.end) <= 2
                } == true
            }) { continue }
            var bottomY: Int?
            var error = Int.max
            for dy in corner {
                let y = left.end + dy
                guard y - top.position >= 40, corner.contains(y - right.end),
                      let bottom = horizontal[y]?.first(where: {
                          corner.contains($0.start - left.position) && corner.contains(right.position - $0.end)
                      }) else { continue }
                let difference = abs(bottom.start - left.position - dy) + abs(right.position - bottom.end - (y - right.end))
                if difference < error { bottomY = y; error = difference }
            }
            guard let bottomY else { continue }
            let rect = CGRect(x: left.position, y: height - bottomY,
                              width: right.position - left.position, height: bottomY - top.position)
            // 一条描边通常有内外两条边缘，合并后保留完整外框。
            if let i = regions.firstIndex(where: {
                $0.insetBy(dx: -3, dy: -3).contains(rect) && rect.insetBy(dx: -3, dy: -3).contains($0)
            }) {
                regions[i] = regions[i].union(rect)
            } else {
                regions.append(rect)
            }
        }
        return regions
    }
}
