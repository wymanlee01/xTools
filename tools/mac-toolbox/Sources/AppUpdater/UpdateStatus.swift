/// 通用设置页和启动检查共享同一份状态。仅可安装的较新正式版才提供安装操作。
public enum UpdateStatus: Sendable {
    case unchecked
    case checking
    case current
    case localAhead(Version)
    case available(Version, GitHubRelease)
    case skipped(Version)
    case failed(String)
    case installing(Version)

    public static func compare(_ release: GitHubRelease, to current: Version, skipped: String? = nil) -> UpdateStatus {
        guard let latest = release.version else { return .failed("无法读取最新正式版的版本号。") }
        if latest == current { return .current }
        if latest < current { return .localAhead(latest) }
        if latest.description == skipped { return .skipped(latest) }
        guard release.appArchive != nil else { return .failed("最新正式版 \(latest) 暂无可用的 Mac 更新包。") }
        return .available(latest, release)
    }

    public var subtitle: String {
        switch self {
        case .unchecked: return "尚未检查更新"
        case .checking: return "正在检查更新…"
        case .current: return "已是最新版本"
        case .localAhead(let latest): return "最新正式版 \(latest)"
        case .available(let latest, _): return "发现新版本 \(latest)"
        case .skipped(let latest): return "已跳过版本 \(latest)"
        case .failed: return "检查更新失败，请重试"
        case .installing(let latest): return "正在安装版本 \(latest)…"
        }
    }

    public var detail: String? {
        if case .failed(let message) = self { return message }
        return nil
    }

    public var buttonTitle: String {
        switch self {
        case .checking: return "检查中…"
        case .available: return "立即更新"
        case .installing: return "安装中…"
        case .failed: return "重新检查"
        default: return "检查更新"
        }
    }

    public var hasUpdate: Bool {
        if case .available = self { return true }
        return false
    }

    public var isBusy: Bool {
        switch self {
        case .checking, .installing: return true
        default: return false
        }
    }
}
