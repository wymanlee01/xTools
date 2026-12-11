import AppKit
import AVFoundation
import ToolboxCore

/// 录屏模块：快捷键 → 框选区域（CaptureService）→ 倒计时 → 录制（可暂停）→ 停止 → 按设置保存
@MainActor
public final class RecordModule: ToolModule {
    public let id = "record"
    public let title = "录屏"
    public let requiredPermissions: [Permission] = [.screenRecording]

    private var context: ToolContext?
    private var settings: RecordSettings?

    // 录制中的状态
    private var recorder: ScreenRecorder?
    private var border: RecordingBorderWindow?
    private var statusItem: RecordingStatusItem?
    private var isPaused = false
    private var recordingID = UUID()
    private var phase = RecordingPhase.idle
    private var countdown: CountdownWindow?
    private var stopRequested = false
    private var interruption: String?

    public init() {}

    public func menuItems() -> [NSMenuItem] {
        let titles: [RecordingPhase: String] = [.idle: "开始录屏", .selecting: "正在选择录制区域…",
            .countingDown: "取消录屏倒计时", .starting: "正在启动录屏…", .recording: "停止录屏",
            .paused: "停止录屏", .stopping: "正在保存录像…"]
        let item = NSMenuItem(title: titles[phase] ?? "录屏", action: #selector(toggle), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: nil)
        item.isEnabled = phase != .selecting && phase != .stopping
        item.setHotkey(settings?.toggleHotkey)
        return [item]
    }

    public func start(context: ToolContext) {
        self.context = context
        settings = RecordSettings(store: context.settings.scoped(id))
        registerHotkeys()
    }

    public func stop() {
        context?.hotkeys.unregisterAll(owner: id)
        countdown?.cancel()
        countdown = nil
        if phase == .starting { stopRequested = true }
        else if recorder != nil { stopRecording() }
        else { phase = .idle }
    }

    public func reloadSettings() {
        registerHotkeys()
    }

    public func settingsPages() -> [SettingsPageInfo] {
        guard let settings else { return [] }
        return [RecordSettingsPage.make(settings: settings) { [weak self] in self?.registerHotkeys() }]
    }

    private func registerHotkeys() {
        guard let context, let settings else { return }
        context.hotkeys.unregisterAll(owner: id)
        let pairs: [(Hotkey?, () -> Void)] = [
            (settings.toggleHotkey, { [weak self] in self?.toggle() }),
            (settings.pauseHotkey, { [weak self] in self?.togglePause() }),
        ]
        for (hotkey, action) in pairs {
            guard let hotkey else { continue }
            do {
                try context.hotkeys.register(hotkey, owner: id, action: action)
            } catch {
                NSLog("[record] 快捷键 \(hotkey.displayName) 注册失败：\(error)")
                HUD.show("快捷键 \(hotkey.displayName) 未启用：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 开始 / 停止

    /// 开始/停止录屏
    @objc private func toggle() {
        switch phase {
        case .countingDown:
            countdown?.cancel()
            countdown = nil
            phase = .idle
            HUD.show("已取消录屏")
        case .starting:
            stopRequested = true
            HUD.show("正在结束录屏启动…")
        case .recording, .paused: stopRecording()
        case .stopping: HUD.show("正在保存录像，请稍候…")
        case .selecting: break
        case .idle:
            guard let capture = context?.services.resolve(CaptureService.self) else { return }
            phase = .selecting
            capture.selectRegion(purpose: .record) { [weak self] result in
                guard let self, self.phase == .selecting else { return }
                guard let result else { self.phase = .idle; return }
                self.countdownThenRecord(result)
            }
        }
    }

    private func countdownThenRecord(_ region: CaptureResult) {
        guard let settings else { phase = .idle; return }
        phase = .countingDown
        let window = CountdownWindow(center: CGPoint(x: region.frame.midX, y: region.frame.midY))
        countdown = window
        window.run(seconds: settings.countdown) { [weak self] in
            guard let self, self.phase == .countingDown else { return }
            self.countdown = nil
            self.startRecording(region)
        }
    }

    private func startRecording(_ region: CaptureResult) {
        guard let settings,
              let screen = NSScreen.screens.first(where: {
                  ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == region.displayID
              }) else { phase = .idle; return }
        // ScreenCaptureKit 的区域：显示器内坐标、原点在左上
        let local = region.frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        let sourceRect = CGRect(x: local.minX, y: screen.frame.height - local.maxY, width: local.width, height: local.height)
        let fileType: AVFileType = settings.format == "mov" ? .mov : .mp4
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("xTools-\(UUID().uuidString).\(settings.format)")
        let options = ScreenRecorder.Options(
            displayID: region.displayID, sourceRect: sourceRect, pixelScale: region.scale,
            frameRate: settings.frameRate, showsCursor: settings.showsCursor, showsClicks: settings.showsClicks,
            systemAudio: settings.systemAudio, microphone: settings.microphone, fileType: fileType, outputURL: url)

        phase = .starting
        stopRequested = false
        interruption = nil
        let token = UUID()
        recordingID = token
        let recorder = ScreenRecorder { [weak self] error in
            Task { @MainActor in
                guard let self, self.recordingID == token, self.recorder != nil, self.phase != .stopping else { return }
                self.interruption = error.localizedDescription
                if self.phase == .starting { self.stopRequested = true }
                else { self.stopRecording() }
            }
        }
        self.recorder = recorder
        isPaused = false
        border = RecordingBorderWindow(frame: region.frame)
        border?.orderFrontRegardless()
        statusItem = RecordingStatusItem(pauseTitle: pauseMenuTitle(), stopTitle: "停止录制  \(settings.toggleHotkey?.displayName ?? "")",
                                         onPause: { [weak self] in self?.togglePause() },
                                         onStop: { [weak self] in self?.stopRecording() })
        statusItem?.setMessage("正在启动录屏…")
        Task { @MainActor in
            do {
                try await recorder.start(options)
                self.phase = .recording
                self.statusItem?.setMessage(nil)
                if self.stopRequested { self.stopRecording() }
            } catch {
                _ = await recorder.stop()
                self.cleanUp()
                self.phase = .idle
                self.showError("开始录屏失败", error.localizedDescription)
            }
        }
    }

    /// 暂停/恢复录屏
    @objc private func togglePause() {
        guard let recorder, phase == .recording || phase == .paused else { return }
        isPaused.toggle()
        phase = isPaused ? .paused : .recording
        recorder.setPaused(isPaused)
        border?.isPaused = isPaused
        statusItem?.setPaused(isPaused, pauseTitle: pauseMenuTitle())
    }

    private func pauseMenuTitle() -> String {
        "\(isPaused ? "继续录制" : "暂停录制")  \(settings?.pauseHotkey?.displayName ?? "")"
    }

    private func stopRecording() {
        guard let recorder, phase != .stopping else { return }
        phase = .stopping
        statusItem?.setMessage("正在保存录像…")
        border?.orderOut(nil)
        Task { @MainActor in
            let url = await recorder.stop()
            let reason = self.interruption
            self.cleanUp()
            // 保存对话框结束前仍保持 stopping，不能被第二段录像重入。
            defer { self.phase = .idle }
            guard let url else {
                self.showError("录屏未完成", reason ?? "没有录到画面，请重新尝试。")
                return
            }
            self.deliver(url)
            if let reason { self.showError("录屏已中断", "\(reason)\n已尝试保存中断前的画面。") }
        }
    }

    private func cleanUp() {
        recordingID = UUID()
        recorder = nil
        border?.orderOut(nil)
        border = nil
        statusItem?.remove()
        statusItem = nil
    }

    // MARK: - 保存

    /// 按“保存方式”“保存路径”“完成时动作”处理录好的文件
    private func deliver(_ temp: URL) {
        guard let settings else { return }
        var target = temp
        // 0 本地文件、2 同时保存到剪切板和本地：移到保存路径
        if settings.saveMethod != 1 {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH.mm.ss"
            let name = "xTools录屏_\(formatter.string(from: Date())).\(temp.pathExtension)"
            var url = URL(fileURLWithPath: settings.saveDirectory).appendingPathComponent(name)
            if settings.askPath {
                let panel = NSSavePanel()
                panel.nameFieldStringValue = name
                panel.directoryURL = URL(fileURLWithPath: settings.saveDirectory)
                NSApp.activate(ignoringOtherApps: true)
                guard panel.runModal() == .OK, let chosen = panel.url else {
                    showRecovery(temp, message: "已取消另存为，录像仍保留在临时目录。")
                    return
                }
                url = chosen
            }
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                // 不覆盖同名文件，保留两份录像。
                url = Self.availableOutputURL(url)
                try FileManager.default.moveItem(at: temp, to: url)
                target = url
            } catch {
                showRecovery(temp, message: "保存录屏失败：\(error.localizedDescription)")
                return
            }
        }
        // 1 剪切板、2 同时：把文件放到剪切板，可直接粘贴到聊天软件或 Finder
        if settings.saveMethod != 0 {
            let board = NSPasteboard.general
            board.clearContents()
            board.writeObjects([target as NSURL])
        }
        HUD.show(settings.saveMethod == 1 ? "录像已复制" : "录像已保存", actionTitle: "在访达中显示", duration: 6) {
            NSWorkspace.shared.activateFileViewerSelecting([target])
        }
        switch settings.finishAction {
        case 1: NSWorkspace.shared.open(target)
        case 2: NSWorkspace.shared.activateFileViewerSelecting([target])
        default: break
        }
    }

    static func availableOutputURL(_ original: URL) -> URL {
        var url = original
        var suffix = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = original.deletingLastPathComponent().appendingPathComponent("\(original.deletingPathExtension().lastPathComponent) \(suffix).\(original.pathExtension)")
            suffix += 1
        }
        return url
    }

    private func showRecovery(_ url: URL, message: String) {
        let alert = NSAlert()
        alert.messageText = "录像已保留"
        alert.informativeText = "\(message)\n\(url.path)\n请及时将录像移到需要保存的位置。"
        alert.addButton(withTitle: "在访达中显示")
        alert.addButton(withTitle: "稍后处理")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    private func showError(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

/// 异步启动与结束期间保持互斥，倒计时可独立取消。
enum RecordingPhase: Hashable {
    case idle, selecting, countingDown, starting, recording, paused, stopping
}
