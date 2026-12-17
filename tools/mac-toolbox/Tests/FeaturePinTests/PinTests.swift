import AppKit
import Testing
import ToolboxCore
@testable import FeaturePin

struct PinRulesTests {
    @Test func 贴图关闭按钮始终在内容外且避开屏幕边界() throws {
        let screen = CGRect(x: -1200, y: 40, width: 1200, height: 800)
        let normal = CGRect(x: -700, y: 400, width: 200, height: 100)
        let button = try #require(PinRules.closeButtonFrame(for: normal, visibleFrame: screen))
        #expect(button.maxX == normal.minX && button.minY == normal.maxY)
        #expect(button.size == CGSize(width: 20, height: 20))
        for content in [CGRect(x: -1200, y: 120, width: 200, height: 100),
                        CGRect(x: -850, y: 740, width: 200, height: 100),
                        CGRect(x: -1200, y: 740, width: 200, height: 100),
                        CGRect(x: -1200, y: 740, width: 1200, height: 100),
                        CGRect(x: -1210, y: 740, width: 400, height: 160)] {
            let rect = try #require(PinRules.closeButtonFrame(for: content, visibleFrame: screen))
            #expect(screen.contains(rect))
            #expect(!rect.intersects(content))
        }
        #expect(PinRules.closeButtonFrame(for: screen, visibleFrame: screen) == nil)
    }

    @Test func 滚轮缩放按速度分档() {
        #expect(PinRules.zoomStep(forDelta: 3) == 1)
        #expect(PinRules.zoomStep(forDelta: -8) == 5)
        #expect(PinRules.zoomStep(forDelta: 15) == 10)
        #expect(PinRules.zoomStep(forDelta: 40) == 20)
        #expect(PinRules.zoomStep(forDelta: 100) == 30)
    }

    @Test func 透明度按速度分档() {
        #expect(PinRules.opacityStep(forDelta: 2) == 1)
        #expect(PinRules.opacityStep(forDelta: 9) == 2)
        #expect(PinRules.opacityStep(forDelta: 25) == 5)
        #expect(PinRules.opacityStep(forDelta: 60) == 10)
        #expect(PinRules.opacityStep(forDelta: 90) == 30)
        #expect(PinRules.clampOpacity(0.02) == 0.1)
        #expect(PinRules.clampOpacity(1.5) == 1)
    }

    @Test func 缩放不小于60乘30也不超过800() {
        let size = CGSize(width: 300, height: 100)
        #expect(PinRules.clampScale(5, baseSize: size) == 30)    // 高度 30 点 → 30%
        #expect(PinRules.clampScale(2000, baseSize: size) == 800)
        #expect(PinRules.clampScale(150, baseSize: size) == 150)
    }

    @Test func 超大图片初始缩小到屏幕90以内() {
        #expect(PinRules.initialScale(imageSize: CGSize(width: 400, height: 300), screenSize: CGSize(width: 1440, height: 900)) == 100)
        #expect(PinRules.initialScale(imageSize: CGSize(width: 2880, height: 900), screenSize: CGSize(width: 1440, height: 900)) == 44)
    }

    @Test func 以鼠标位置为中心缩放() {
        let original = CGRect(x: 100, y: 100, width: 222, height: 122)
        let base = CGSize(width: 200, height: 100)
        let frame = PinImageOps.zoomedFrame(original, baseSize: base, to: 200, anchor: CGPoint(x: 61, y: 61))
        #expect(frame == CGRect(x: 50, y: 50, width: 422, height: 222))
        let restored = PinImageOps.zoomedFrame(frame, baseSize: base, to: 100, anchor: CGPoint(x: 111, y: 111))
        #expect(restored == original)
    }
}

struct PinImageOpsTests {
    /// 2×1 的图：左红右蓝
    func makeImage() -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
        return context.makeImage()!
    }

    /// 读像素颜色（原点左上），返回 "R" / "B"
    func color(_ image: CGImage, _ x: Int, _ y: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes[0] > 200 ? "R" : (bytes[2] > 200 ? "B" : "?")
    }

    @Test func 向左旋转后红色在下() throws {
        let image = try #require(PinImageOps.apply(.rotateLeft, to: makeImage()))
        #expect(image.width == 1 && image.height == 2)
        // 左红右蓝逆时针转 90°：右边（蓝）转到上面，左边（红）转到下面
        #expect(color(image, 0, 0) == "B")
        #expect(color(image, 0, 1) == "R")
    }

    @Test func 向右旋转后红色在上() throws {
        let image = try #require(PinImageOps.apply(.rotateRight, to: makeImage()))
        #expect(color(image, 0, 0) == "R")
        #expect(color(image, 0, 1) == "B")
    }

    @Test func 水平翻转左右互换() throws {
        let image = try #require(PinImageOps.apply(.flipHorizontal, to: makeImage()))
        #expect(color(image, 0, 0) == "B")
        #expect(color(image, 1, 0) == "R")
    }

    @Test func 文字转成图片带边距和倍率() throws {
        let text = NSAttributedString(string: "贴图", attributes: [.font: NSFont.systemFont(ofSize: 14)])
        let image = try #require(PinImageOps.image(from: text, scale: 2))
        // 四周各 10 点边距，2 倍像素
        #expect(image.width > 40 * 2 && image.height > 20 * 2)
        #expect(image.width % 2 == 0)
        #expect(PinImageOps.image(from: NSAttributedString(string: ""), scale: 2) == nil)
    }
}

struct PinShadowTests {
    @Test func 贴回原位时窗口比选区四周大11点() {
        #expect(PinRules.windowFrame(forContent: CGRect(x: 100, y: 100, width: 50, height: 40))
                == CGRect(x: 89, y: 89, width: 72, height: 62))
    }
}

@MainActor
struct PinPasteboardTests {
    @Test func Retina截图复制后贴图保持原始显示尺寸() throws {
        let board = NSPasteboard(name: .init("xtools.tests.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let image = try #require(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let service = PasteboardService(pasteboard: board)
        for pixelScale: CGFloat in [1, 2] {
            let png = try #require(PasteboardService.encodePNG(image, pixelScale: pixelScale))
            #expect(service.write(png: png, source: "screenshot"))
            let (pinned, scale) = try #require(PinManager.image(from: board))
            #expect(abs(CGFloat(pinned.width) / scale - 400 / pixelScale) < 0.1)
            #expect(abs(CGFloat(pinned.height) / scale - 200 / pixelScale) < 0.1)
            // 贴图再复制，倍率仍保留，不会越贴越大。
            #expect(service.write(image: pinned, source: "pin", pixelScale: scale))
            let (repinned, nextScale) = try #require(PinManager.image(from: board))
            #expect(abs(CGFloat(repinned.width) / nextScale - 400 / pixelScale) < 0.1)
        }
    }

    @Test func 剪贴板文字能转成贴图() throws {
        let board = NSPasteboard(name: NSPasteboard.Name("xtools.tests.\(UUID().uuidString)"))
        board.clearContents()
        board.setString("hello", forType: .string)
        let (image, scale) = try #require(PinManager.image(from: board))
        #expect(image.width > 0 && scale > 0)
        board.releaseGlobally()
    }

    @Test func 空剪贴板没有可贴内容() {
        let board = NSPasteboard(name: NSPasteboard.Name("xtools.tests.\(UUID().uuidString)"))
        board.clearContents()
        #expect(PinManager.image(from: board) == nil)
        board.releaseGlobally()
    }
}

struct PinSettingsTests {
    @Test func 默认值和iShot一致() {
        let defaults = UserDefaults(suiteName: "xtools.tests.\(UUID().uuidString)")!
        let settings = PinSettings(store: SettingsStore(defaults: defaults).scoped("pin"))
        #expect(!settings.pinnedToOneSpace)
        #expect(settings.cornerRadius == 8)
        #expect(settings.pasteHotkey?.displayName == "F6")
        #expect(settings.toggleHotkey?.displayName == "⇧F6")
    }
}

@MainActor
struct PinLayerTests {
    @Test func 旧版关闭设置不影响悬停按钮和双击关闭() throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        let store = SettingsStore(defaults: UserDefaults(suiteName: "xtools.pin.\(UUID())")!).scoped("pin")
        store.set(false, for: "showsControls")
        store.set(false, for: "doubleClickClose")
        let manager = PinManager(pasteboard: PasteboardService(pasteboard: board), settings: PinSettings(store: store))
        let frame = CGRect(x: 100, y: 100, width: 200, height: 100)
        let pin = PinController(image: PinImageOpsTests().makeImage(), frame: frame, pixelScale: 1, manager: manager)
        defer { pin.close(); board.releaseGlobally() }
        let view = try #require(pin.window.contentView)
        pin.window.orderFront(nil)
        view.mouseEntered(with: try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: pin.window.windowNumber, context: nil,
            eventNumber: 1, trackingNumber: 1, userData: nil)))
        let panel = try #require(pin.window.childWindows?.first)
        #expect(panel.isVisible)
        for clicks in 1...2 {
            let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 60, y: 40),
                modifierFlags: [], timestamp: 0, windowNumber: pin.window.windowNumber, context: nil,
                eventNumber: clicks, clickCount: clicks, pressure: 1))
            view.mouseDown(with: event)
            #expect(pin.window.isVisible == (clicks == 1))
        }
        #expect(!panel.isVisible)
    }

    @Test func 旧透明度设置不影响新贴图且调整仅作用于当前贴图() throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = SettingsStore(defaults: UserDefaults(suiteName: "xtools.pin.\(UUID())")!)
        store.set(40.0, for: "defaultOpacity")
        let manager = PinManager(pasteboard: PasteboardService(pasteboard: board), settings: PinSettings(store: store))
        let image = PinImageOpsTests().makeImage()
        func makePin() throws -> (PinController, CALayer) {
            let pin = PinController(image: image, frame: CGRect(x: 0, y: 0, width: 200, height: 100),
                                    pixelScale: 1, manager: manager)
            let view = try #require(pin.window.contentView)
            view.layoutSubtreeIfNeeded()
            let layer = try #require(view.layer?.sublayers?.first { $0.shadowPath != nil })
            return (pin, layer)
        }
        let (first, layer) = try makePin()
        defer { first.close() }
        #expect(layer.opacity == 1)
        first.adjustOpacity(byPercent: -25)
        #expect(layer.opacity == 0.75)
        let (second, nextLayer) = try makePin()
        defer { second.close() }
        #expect(nextLayer.opacity == 1)
    }

    @Test func Esc只关闭当前贴图且长按不连关() throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        let store = SettingsStore(defaults: UserDefaults(suiteName: "xtools.pin.\(UUID())")!)
        let manager = PinManager(pasteboard: PasteboardService(pasteboard: board), settings: PinSettings(store: store))
        defer { manager.closeAll(); board.releaseGlobally() }
        let image = PinImageOpsTests().makeImage()
        let frame = CGRect(x: 100, y: 100, width: 200, height: 100)
        let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
        manager.pin(image: image, frame: frame, scale: 1)
        manager.pin(image: image, frame: frame, scale: 1)
        let pins = NSApp.windows.compactMap { $0 as? PinWindow }.filter {
            $0.isVisible && !existing.contains(ObjectIdentifier($0))
        }
        try #require(pins.count == 2)
        func escape(_ window: PinWindow, repeated: Bool) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: repeated, keyCode: 53))
            window.sendEvent(event)
        }
        try escape(pins[0], repeated: false)
        #expect(!pins[0].isVisible)
        #expect(manager.count == 1)
        try escape(pins[1], repeated: true)
        #expect(pins[1].isVisible)
        #expect(manager.count == 1)
        try escape(pins[1], repeated: false)
        #expect(manager.count == 0)
    }

    @Test func 关闭按钮跟随贴图且移入按钮不消失() async throws {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        let store = SettingsStore(defaults: UserDefaults(suiteName: "xtools.pin.\(UUID())")!)
        let manager = PinManager(pasteboard: PasteboardService(pasteboard: board), settings: PinSettings(store: store))
        let screen = try #require(NSScreen.main).visibleFrame
        // 让真实光标避开测试窗口，单独模拟跨窗口事件。
        let x = NSEvent.mouseLocation.x < screen.midX ? screen.maxX - 320 : screen.minX + 120
        let content = CGRect(x: x.rounded(), y: screen.midY.rounded() - 50, width: 200, height: 100)
        let image = try #require(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        let pin = PinController(image: image, frame: content, pixelScale: 1, manager: manager)
        defer { pin.close(); board.releaseGlobally() }
        let view = try #require(pin.window.contentView)
        pin.window.orderFront(nil)
        view.layoutSubtreeIfNeeded()
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.enterExitEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: pin.window.windowNumber, context: nil, eventNumber: 1, trackingNumber: 1, userData: nil))
        }
        view.mouseEntered(with: try event(.mouseEntered))
        let panel = try #require(pin.window.childWindows?.first)
        let button = try #require(panel.contentView as? NSButton)
        #expect(button.toolTip == "关闭")
        #expect(panel.isVisible)
        #expect(panel.frame == PinRules.closeButtonFrame(for: content, visibleFrame: screen))
        #expect(button.bounds.size == panel.frame.size)
        #expect(view.subviews.allSatisfy { $0.isHidden })
        view.mouseExited(with: try event(.mouseExited))
        button.mouseEntered(with: try event(.mouseEntered))
        try await Task.sleep(for: .milliseconds(180))
        #expect(panel.isVisible)
        // 从按钮返回贴图时，两个窗口的进入、离开事件也可能逆序到达。
        view.mouseEntered(with: try event(.mouseEntered))
        button.mouseExited(with: try event(.mouseExited))
        try await Task.sleep(for: .milliseconds(180))
        #expect(pin.window.childWindows?.first === panel)
        button.mouseEntered(with: try event(.mouseEntered))
        view.mouseExited(with: try event(.mouseExited))
        try await Task.sleep(for: .milliseconds(180))
        #expect(pin.window.childWindows?.first === panel)
        pin.move(dx: 20, dy: -20)
        #expect(panel.frame == PinRules.closeButtonFrame(for: content.offsetBy(dx: 20, dy: -20), visibleFrame: screen))
        button.mouseExited(with: try event(.mouseExited))
        try await Task.sleep(for: .milliseconds(180))
        #expect(!panel.isVisible)
        #expect(panel.parent == nil)
        pin.setScale(150)
        view.layoutSubtreeIfNeeded()
        view.mouseEntered(with: try event(.mouseEntered))
        let resized = try #require(pin.window.childWindows?.first)
        let resizedContent = pin.window.frame.insetBy(dx: PinRules.shadowInset, dy: PinRules.shadowInset)
        #expect(resized.frame == PinRules.closeButtonFrame(for: resizedContent, visibleFrame: screen))
        pin.hide()
        #expect(!resized.isVisible && resized.parent == nil)
        pin.window.orderFront(nil)
        view.mouseEntered(with: try event(.mouseEntered))
        let next = try #require(pin.window.childWindows?.first)
        let close = try #require(next.contentView as? NSButton)
        close.performClick(nil)
        #expect(!pin.window.isVisible && !next.isVisible)
    }

    @Test func 新复制的截图贴回时去除导出阴影并保留倍率() throws {
        let board = NSPasteboard(name: .init(UUID().uuidString))
        defer { board.releaseGlobally() }
        let service = PasteboardService(pasteboard: board)
        let context = try #require(CGContext(data: nil, width: 472, height: 272, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let png = try #require(PasteboardService.encodePNG(image, pixelScale: 2))
        #expect(service.write(png: png, source: "screenshot", request: service.beginWrite(), shadowInset: 36))
        let (content, scale) = try #require(PinManager.image(from: board))
        #expect(content.width == 400 && content.height == 200)
        #expect(abs(scale - 2) < 0.01)
        #expect(board.data(forType: .png) == png)
    }

    @Test func 不裁剪未标记和非法留边的图片() throws {
        let context = try #require(CGContext(data: nil, width: 12, height: 8, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        for inset in [nil, -1, 0, 4, Int.max] {
            #expect(PasteboardService.pinContent(image, shadowInset: inset) === image)
        }
    }


    @Test func Retina贴图切换焦点和缩放不会更换原图() throws {
        let context = try #require(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let view = PinView(frame: CGRect(x: 0, y: 0, width: 222, height: 122), image: image, pixelScale: 2)
        view.setDecoration(radius: 8, shadow: PinRules.activeShadow)
        view.layoutSubtreeIfNeeded()
        let outline = try #require(view.layer?.sublayers?.first { $0.shadowPath != nil })
        let content = try #require(outline.sublayers?.first)
        #expect(content.frame == CGRect(x: 0, y: 0, width: 200, height: 100))
        #expect((content.contents as AnyObject?) === image)
        #expect(outline.shadowOpacity == 1)
        #expect(outline.shadowRadius == 3.6)
        #expect(outline.shadowOffset == .zero)
        #expect(outline.shadowPath?.boundingBox == outline.bounds.insetBy(dx: -1, dy: -1))
        #expect(outline.frame == view.bounds.insetBy(dx: 11, dy: 11))
        #expect(outline.shadowColor == PinRules.activeShadow)
        view.setFrameSize(CGSize(width: 422, height: 222))
        view.setDecoration(radius: 8, shadow: PinRules.inactiveShadow)
        view.layoutSubtreeIfNeeded()
        #expect(outline.shadowOpacity == 1)
        #expect(outline.shadowRadius == 3.6)
        #expect(outline.shadowOffset == .zero)
        #expect(outline.shadowPath?.boundingBox == outline.bounds.insetBy(dx: -1, dy: -1))
        #expect(outline.frame == view.bounds.insetBy(dx: 11, dy: 11))
        #expect(outline.shadowColor == PinRules.inactiveShadow)
        #expect(outline.borderWidth == 0)
        view.setDecoration(radius: 8, shadow: nil)
        view.layoutSubtreeIfNeeded()
        #expect(content.frame == CGRect(x: 0, y: 0, width: 400, height: 200))
        #expect(outline.shadowOpacity == 0)
        #expect(outline.borderWidth == 0)
        #expect(content.cornerRadius == 16)
        #expect((content.contents as AnyObject?) === image)
    }
}
