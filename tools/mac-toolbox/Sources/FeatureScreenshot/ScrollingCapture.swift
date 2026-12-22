import AppKit
import CoreImage
import ScreenCaptureKit
import ToolboxCore

@MainActor
final class ScrollingCapture: NSObject {
    private let panel: NSPanel
    private let previewPanel: NSPanel?
    private let handlePanel: NSPanel?
    private let previewImageView = NSImageView()
    private let outline: NSPanel
    private let border = NSView()
    private let status = NSTextField(labelWithString: "稍等，准备好后再滚动")
    private let copyButton = NSButton(title: "复制", target: nil, action: nil)
    private let saveButton = NSButton(title: "保存", target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消", target: nil, action: nil)
    private let onFinish: (CaptureSession.Result, CaptureOutput?) -> Void
    private let frame: CGRect
    private let screenFrame: CGRect
    private let visibleFrame: CGRect
    private let displayID: CGDirectDisplayID
    private let scale: CGFloat
    private var extensionHeight: CGFloat = 0
    private var stream: SCStream?
    private var startup: Task<Void, Never>?
    private var firstFrameTimeout: Task<Void, Never>?
    private var overlapWarning: Task<Void, Never>?
    private var borderReset: Task<Void, Never>?
    private var hasReadyFrame = false
    private var exporting = false
    private var closed = false
    private lazy var frames = ScrollFrames(
        update: { [weak self] state in self?.update(state) },
        failed: { [weak self] in self?.streamFailed() }
    )

    init(frame: CGRect, screen: NSScreen, scale: CGFloat,
         onFinish: @escaping (CaptureSession.Result, CaptureOutput?) -> Void) {
        self.frame = frame
        self.screenFrame = screen.frame
        self.visibleFrame = screen.visibleFrame
        displayID = screen.displayID
        self.scale = scale
        self.onFinish = onFinish

        let visible = screen.visibleFrame
        let width = min(300, visible.width)
        let height: CGFloat = 70
        let x = max(visible.minX, min(frame.maxX - width, visible.maxX - width))
        let below = frame.minY - height - 16
        let above = frame.maxY + 8
        let y = below >= visible.minY ? below : min(above, visible.maxY - height)
        panel = Self.makePanel(frame: CGRect(x: x, y: max(y, visible.minY), width: width, height: height))
        outline = Self.makePanel(frame: frame)

        // 底部补截拖拽手柄：当选区下方还有屏幕空间时，拖动即可向下补截末尾文字
        let handleW: CGFloat = 76
        let handleH: CGFloat = 18
        if frame.minY > visible.minY + 12 {
            let hx = frame.midX - handleW / 2
            let hy = frame.minY - handleH / 2
            handlePanel = Self.makePanel(frame: CGRect(x: hx, y: hy, width: handleW, height: handleH))
        } else {
            handlePanel = nil
        }

        // 实时预览侧边栏：优先放选区右侧，放不下则放左侧；屏幕太满时自动隐藏
        let previewGap: CGFloat = 10
        let previewWidth: CGFloat = 148
        let rightRoom = visible.maxX - frame.maxX - previewGap
        let leftRoom = frame.minX - visible.minX - previewGap
        if rightRoom >= 120 || leftRoom >= 120 {
            let actualWidth = min(previewWidth, max(rightRoom, leftRoom))
            let px = rightRoom >= 120 ? frame.maxX + previewGap : frame.minX - previewGap - actualWidth
            let ph = min(max(frame.height, 220), visible.height - 20)
            let py = max(visible.minY + 10, min(frame.maxY - ph, visible.maxY - ph - 10))
            previewPanel = Self.makePanel(frame: CGRect(x: px, y: py, width: actualWidth, height: ph))
        } else {
            previewPanel = nil
        }
        super.init()

        border.frame = CGRect(origin: .zero, size: frame.size)
        border.wantsLayer = true
        border.layer?.borderColor = NSColor.controlAccentColor.cgColor
        border.layer?.borderWidth = 2
        outline.contentView = border
        outline.ignoresMouseEvents = true
        outline.hasShadow = false

        if let handlePanel {
            let handleView = BottomDragHandleView(
                onDrag: { [weak self] deltaY in self?.dragBottomHandle(by: deltaY) },
                onEnd: { [weak self] in self?.captureBottomExtension() }
            )
            handlePanel.contentView = handleView
            handlePanel.hasShadow = true
        }

        if let previewPanel {
            let previewBg = NSVisualEffectView()
            previewBg.material = .hudWindow
            previewBg.state = .active
            previewBg.blendingMode = .behindWindow
            previewBg.wantsLayer = true
            previewBg.layer?.cornerRadius = 10
            previewBg.layer?.masksToBounds = true
            previewPanel.contentView = previewBg
            previewPanel.ignoresMouseEvents = true
            previewPanel.hasShadow = true

            previewImageView.imageScaling = .scaleProportionallyUpOrDown
            previewImageView.imageAlignment = .alignBottom
            previewImageView.translatesAutoresizingMaskIntoConstraints = false
            previewBg.addSubview(previewImageView)
            NSLayoutConstraint.activate([
                previewImageView.leadingAnchor.constraint(equalTo: previewBg.leadingAnchor, constant: 6),
                previewImageView.trailingAnchor.constraint(equalTo: previewBg.trailingAnchor, constant: -6),
                previewImageView.topAnchor.constraint(equalTo: previewBg.topAnchor, constant: 6),
                previewImageView.bottomAnchor.constraint(equalTo: previewBg.bottomAnchor, constant: -6),
            ])
        }

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true
        panel.contentView = background
        panel.title = "长截图"
        panel.hasShadow = true

        status.lineBreakMode = .byTruncatingTail
        let buttons = NSStackView(views: [cancelButton, saveButton, copyButton])
        buttons.spacing = 6
        let controls = NSStackView(views: [status, buttons])
        controls.orientation = .vertical
        controls.alignment = .trailing
        controls.spacing = 6
        controls.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 12),
            controls.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -12),
            controls.centerYAnchor.constraint(equalTo: background.centerYAnchor),
            status.leadingAnchor.constraint(equalTo: controls.leadingAnchor),
        ])
        for (button, action) in [(copyButton, #selector(copyImage)), (saveButton, #selector(saveImage)),
                                 (cancelButton, #selector(cancel))] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
            button.controlSize = .small
        }
        copyButton.keyEquivalent = "\r"
        setActionButtonsEnabled(false)
    }

    private static func makePanel(frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }

    func start(sourceRect: CGRect) {
        outline.orderFrontRegardless()
        handlePanel?.orderFrontRegardless()
        previewPanel?.orderFrontRegardless()
        panel.orderFrontRegardless()
        var excludedPanels = [outline, panel]
        if let handlePanel { excludedPanels.append(handlePanel) }
        if let previewPanel { excludedPanels.append(previewPanel) }
        let windowIDs = excludedPanels.compactMap { CGWindowID(exactly: $0.windowNumber) }
        firstFrameTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.streamFailed()
        }
        startup = Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                try Task.checkCancellation()
                guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                    streamFailed()
                    return
                }
                let excluded = content.windows.filter { windowIDs.contains($0.windowID) }
                let filter = SCContentFilter(display: display, excludingWindows: excluded)
                let config = SCStreamConfiguration()
                config.sourceRect = sourceRect
                config.width = Int((sourceRect.width * scale).rounded())
                config.height = Int((sourceRect.height * scale).rounded())
                config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.colorSpaceName = CGColorSpace.sRGB
                config.showsCursor = false
                let capture = SCStream(filter: filter, configuration: config, delegate: frames)
                try capture.addStreamOutput(frames, type: .screen, sampleHandlerQueue: frames.queue)
                try await capture.startCapture()
                guard !Task.isCancelled else {
                    try? await capture.stopCapture()
                    return
                }
                stream = capture
            } catch {
                guard !Task.isCancelled else { return }
                NSLog("[screenshot] 长截图启动失败：\(error)")
                streamFailed()
            }
        }
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard !closed, !exporting else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { cancel(); return true }
        if flags.contains(.command), let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "c": copyImage(); return true
            case "s": saveImage(); return true
            default: break
            }
        }
        if flags.isEmpty, (event.keyCode == 36 || event.keyCode == 76) {
            copyImage()
            return true
        }
        return false
    }

    private func setActionButtonsEnabled(_ enabled: Bool) {
        copyButton.isEnabled = enabled
        saveButton.isEnabled = enabled
    }

    private func setBorderColor(_ color: NSColor) {
        border.layer?.borderColor = color.cgColor
    }

    private func update(_ state: ScrollFrameState) {
        guard !closed, !exporting else { return }
        if let preview = state.preview {
            previewImageView.image = NSImage(cgImage: preview, size: NSSize(width: preview.width, height: preview.height))
        }
        switch state.update {
        case .ready:
            firstFrameTimeout?.cancel()
            hasReadyFrame = true
            setActionButtonsEnabled(true)
            setBorderColor(.controlAccentColor)
            showScrollHint(stitched: false)
        case .appended:
            clearOverlapWarning()
            hasReadyFrame = true
            setActionButtonsEnabled(true)
            setBorderColor(.systemGreen)
            borderReset?.cancel()
            borderReset = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                self?.setBorderColor(.controlAccentColor)
            }
            showScrollHint(stitched: true)
        case .unchanged:
            clearOverlapWarning()
            setBorderColor(.controlAccentColor)
            showScrollHint(stitched: state.appendCount > 0)
        case .noOverlap:
            overlapWarning = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                self?.setBorderColor(.systemOrange)
                self?.status.stringValue = "往回滚一点，再慢慢向下滚动"
            }
        case .limitReached:
            setBorderColor(.systemOrange)
            status.stringValue = "已达长度上限，可复制或保存"
            stopStream()
        }
    }

    private func showScrollHint(stitched: Bool) {
        status.stringValue = stitched ? "正在拼接，可继续滚动或完成" : "现在可以在选区内向下滚动"
    }

    private func streamFailed() {
        guard !closed, !exporting else { return }
        stopStream()
        if hasReadyFrame {
            setBorderColor(.systemOrange)
            status.stringValue = "采集已中断，可导出已截内容"
        } else {
            cancel()
            HUD.show("无法采集长截图，请检查屏幕录制权限后重试")
        }
    }

    @objc func cancel() {
        finish(.cancel, image: nil)
    }

    private func dragBottomHandle(by screenY: CGFloat) {
        guard !closed, !exporting, hasReadyFrame else { return }
        let maxExtension = max(0, frame.minY - visibleFrame.minY)
        extensionHeight = min(maxExtension, max(0, frame.minY - screenY))
        layoutOutlineAndPanel()
    }

    private func layoutOutlineAndPanel() {
        let extended = CGRect(x: frame.minX, y: frame.minY - extensionHeight,
                              width: frame.width, height: frame.height + extensionHeight)
        outline.setFrame(extended, display: true)
        border.frame = CGRect(origin: .zero, size: extended.size)
        if let handlePanel {
            let size = handlePanel.frame.size
            handlePanel.setFrameOrigin(CGPoint(x: extended.midX - size.width / 2,
                                               y: extended.minY - size.height / 2))
        }
        let pSize = panel.frame.size
        let px = max(visibleFrame.minX, min(extended.maxX - pSize.width, visibleFrame.maxX - pSize.width))
        let below = extended.minY - pSize.height - 16
        let above = extended.maxY + 8
        let py = below >= visibleFrame.minY ? below : min(above, visibleFrame.maxY - pSize.height)
        panel.setFrameOrigin(CGPoint(x: px, y: max(py, visibleFrame.minY)))
    }

    private func captureBottomExtension() {
        guard !closed, !exporting, hasReadyFrame else { return }
        let extH = extensionHeight
        guard extH >= 2 else {
            extensionHeight = 0
            layoutOutlineAndPanel()
            frames.setBottomExtension(nil)
            return
        }
        let extMinY = frame.minY - extH
        let sourceRect = CGRect(x: frame.minX - screenFrame.minX,
                                y: screenFrame.maxY - frame.minY,
                                width: frame.width, height: extH)
        var excludedPanels = [outline, panel]
        if let handlePanel { excludedPanels.append(handlePanel) }
        if let previewPanel { excludedPanels.append(previewPanel) }
        let windowIDs = excludedPanels.compactMap { CGWindowID(exactly: $0.windowNumber) }
        let displayID = self.displayID
        let scale = self.scale
        Task { [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard let self, !self.closed, !self.exporting,
                      let display = content.displays.first(where: { $0.displayID == displayID }) else { return }
                let excluded = content.windows.filter { windowIDs.contains($0.windowID) }
                let filter = SCContentFilter(display: display, excludingWindows: excluded)
                let config = SCStreamConfiguration()
                config.sourceRect = sourceRect
                config.width = max(1, Int((sourceRect.width * scale).rounded()))
                config.height = max(1, Int((sourceRect.height * scale).rounded()))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.colorSpaceName = CGColorSpace.sRGB
                config.showsCursor = false
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                guard !self.closed, !self.exporting, abs(self.frame.minY - self.extensionHeight - extMinY) < 1 else { return }
                self.frames.setBottomExtension(image)
                self.status.stringValue = "已补截底部 \(Int(extH.rounded())) pt，可继续调整或导出"
            } catch {
                NSLog("[screenshot] 底部补截失败：\(error)")
            }
        }
    }

    @objc private func copyImage() { export(.copy) }
    @objc private func saveImage() { export(.save) }

    private func export(_ result: CaptureSession.Result) {
        guard !closed, !exporting, hasReadyFrame else { return }
        exporting = true
        status.stringValue = "正在生成长截图…"
        setActionButtonsEnabled(false)
        stopStream()
        frames.render { [weak self] image in
            guard let self, !self.closed else { return }
            if let image {
                self.finish(result, image: image)
            } else {
                self.finish(.cancel, image: nil)
                HUD.show("长截图生成失败")
            }
        }
    }

    private func stopStream() {
        startup?.cancel()
        firstFrameTimeout?.cancel()
        borderReset?.cancel()
        clearOverlapWarning()
        if let stream {
            self.stream = nil
            Task { try? await stream.stopCapture() }
        }
    }

    private func clearOverlapWarning() {
        overlapWarning?.cancel()
        overlapWarning = nil
    }

    private func finish(_ result: CaptureSession.Result, image: CGImage?) {
        guard !closed else { return }
        closed = true
        stopStream()
        outline.orderOut(nil)
        handlePanel?.orderOut(nil)
        previewPanel?.orderOut(nil)
        panel.orderOut(nil)
        onFinish(result, image.map { CaptureOutput(image: $0, frame: frame, scale: scale, displayID: displayID) })
    }
}

private final class BottomDragHandleView: NSView {
    private let onDrag: (CGFloat) -> Void
    private let onEnd: () -> Void
    private let label = NSTextField(labelWithString: "⇕ 补底")

    init(onDrag: @escaping (CGFloat) -> Void, onEnd: @escaping () -> Void) {
        self.onDrag = onDrag
        self.onEnd = onEnd
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        layer?.cornerRadius = 9
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        window?.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .greatestFiniteMagnitude,
                            mode: .eventTracking) { [weak self] event, stop in
            guard let self, let event else { stop.pointee = true; return }
            self.onDrag(NSEvent.mouseLocation.y)
            if event.type == .leftMouseUp {
                self.onEnd()
                stop.pointee = true
            }
        }
    }
}

private struct ScrollFrameState: @unchecked Sendable {
    let update: ScrollStitcher.Update
    let width: Int
    let height: Int
    let appendCount: Int
    let preview: CGImage?
}

private final class ScrollFrames: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "xtools.screenshot.scroll", qos: .userInitiated)
    private let update: @MainActor (ScrollFrameState) -> Void
    private let failed: @MainActor () -> Void
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var stitcher = ScrollStitcher()
    private var stopped = false
    private var lastUpdate: ScrollStitcher.Update?
    private var lastPreviewHeight = 0

    init(update: @escaping @MainActor (ScrollFrameState) -> Void, failed: @escaping @MainActor () -> Void) {
        self.update = update
        self.failed = failed
    }

    func reset() {
        queue.async {
            self.stitcher.reset()
            self.lastUpdate = nil
            self.lastPreviewHeight = 0
        }
    }

    func setBottomExtension(_ image: CGImage?) {
        queue.async {
            self.stitcher.setBottomExtension(image)
            let preview = self.stitcher.previewImage(maxWidth: 260, maxHeight: 720)
            self.lastPreviewHeight = self.stitcher.outputHeight
            let state = ScrollFrameState(update: self.lastUpdate ?? .ready, width: self.stitcher.width,
                                         height: self.stitcher.outputHeight, appendCount: self.stitcher.appendCount,
                                         preview: preview)
            DispatchQueue.main.async { self.update(state) }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !stopped, type == .screen,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let buffer = sample.imageBuffer else { return }
        let input = CIImage(cvPixelBuffer: buffer)
        guard let image = context.createCGImage(input, from: input.extent) else { return }
        let result = stitcher.append(image)
        let shouldEmit = result != lastUpdate || result == .appended
        guard shouldEmit else { return }
        lastUpdate = result
        let totalHeight = stitcher.outputHeight
        let preview: CGImage?
        if (result == .ready || result == .appended || result == .limitReached), totalHeight != lastPreviewHeight {
            preview = stitcher.previewImage(maxWidth: 260, maxHeight: 720)
            lastPreviewHeight = totalHeight
        } else {
            preview = nil
        }
        let state = ScrollFrameState(update: result, width: stitcher.width, height: totalHeight,
                                     appendCount: stitcher.appendCount, preview: preview)
        if result == .limitReached { stopped = true }
        DispatchQueue.main.async { self.update(state) }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async {
            guard !self.stopped else { return }
            self.stopped = true
            NSLog("[screenshot] 长截图采集中断：\(error)")
            DispatchQueue.main.async { self.failed() }
        }
    }

    func render(completion: @escaping @MainActor (CGImage?) -> Void) {
        queue.async {
            self.stopped = true
            let image = self.stitcher.render()
            DispatchQueue.main.async { completion(image) }
        }
    }
}
