import AppKit

/// 在底栏内提供比原生窗口边缘更容易命中的拖动区域。
final class ClipboardResizeGrip: NSView {
    private var start: (frame: CGRect, mouse: CGPoint)?
    var isDragging: Bool { start != nil }
    var onFinish: ((CGSize) -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        if #available(macOS 15, *) {
            addCursorRect(bounds, cursor: .frameResize(position: .bottomRight, directions: .all))
        } else {
            addCursorRect(bounds, cursor: .openHand)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.secondaryLabelColor.setStroke()
        let lines = NSBezierPath()
        lines.lineWidth = 1.5
        lines.lineCapStyle = .round
        for length: CGFloat in [4, 8, 12] {
            lines.move(to: CGPoint(x: bounds.maxX - 10 - length, y: 10))
            lines.line(to: CGPoint(x: bounds.maxX - 10, y: 10 + length))
        }
        lines.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        start = (window.frame, window.convertPoint(toScreen: event.locationInWindow))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let start else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        let frame = start.frame
        let visible = window.screen?.visibleFrame ?? CGRect.infinite
        let width = max(window.minSize.width, min(visible.maxX - frame.minX, frame.width + point.x - start.mouse.x))
        let height = max(window.minSize.height, min(frame.maxY - visible.minY, frame.height - point.y + start.mouse.y))
        window.setFrame(CGRect(x: frame.minX, y: frame.maxY - height, width: width, height: height), display: true)
    }

    override func mouseUp(with event: NSEvent) {
        defer { start = nil }
        guard let window, let start, window.frame.size != start.frame.size else { return }
        onFinish?(window.frame.size)
    }
}
