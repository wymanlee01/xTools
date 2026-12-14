import AppKit

/// 贴图图片的变换：旋转、翻转（右键菜单里的“向左/向右旋转、水平/垂直翻转”）
public enum PinImageOps {
    public enum Transform {
        case rotateLeft, rotateRight, flipHorizontal, flipVertical
    }

    /// 生成变换后的新图片；旋转会交换宽高
    public static func apply(_ transform: Transform, to image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        let rotates = transform == .rotateLeft || transform == .rotateRight
        let outW = rotates ? h : w, outH = rotates ? w : h
        guard let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        // 先把坐标系变换好，再按原尺寸画进去
        switch transform {
        case .rotateLeft:  // 逆时针 90°
            context.translateBy(x: CGFloat(outW), y: 0)
            context.rotate(by: .pi / 2)
        case .rotateRight:  // 顺时针 90°
            context.translateBy(x: 0, y: CGFloat(outH))
            context.rotate(by: -.pi / 2)
        case .flipHorizontal:
            context.translateBy(x: CGFloat(outW), y: 0)
            context.scaleBy(x: -1, y: 1)
        case .flipVertical:
            context.translateBy(x: 0, y: CGFloat(outH))
            context.scaleBy(x: 1, y: -1)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }

    /// 把文字（可带格式）画成图片：白底、四周留 10 点边距，按 scale 倍像素输出
    public static func image(from text: NSAttributedString, scale: CGFloat, maxWidth: CGFloat = 600) -> CGImage? {
        guard text.length > 0 else { return nil }
        let padding: CGFloat = 10
        let bounds = text.boundingRect(with: CGSize(width: maxWidth, height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin, .usesFontLeading])
        let size = CGSize(width: ceil(bounds.width) + padding * 2, height: ceil(bounds.height) + padding * 2)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        text.draw(with: CGRect(x: padding, y: padding, width: maxWidth, height: bounds.height),
                  options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// 根据原图计算目标大小，避免连续滚轮操作累积窗口取整误差。
    public static func zoomedFrame(_ frame: CGRect, baseSize: CGSize, to scale: Int, anchor: CGPoint) -> CGRect {
        let pad = PinRules.shadowInset
        let content = frame.insetBy(dx: pad, dy: pad)
        guard content.width > 0, content.height > 0 else { return frame }
        let width = max(1, (baseSize.width * CGFloat(scale) / 100).rounded())
        let height = max(1, (baseSize.height * CGFloat(scale) / 100).rounded())
        let x = content.minX + (anchor.x - pad) * (1 - width / content.width)
        let y = content.minY + (anchor.y - pad) * (1 - height / content.height)
        return PinRules.windowFrame(forContent: CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height))
    }
}
