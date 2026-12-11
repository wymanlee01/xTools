import Foundation

/// 访达扩展和主程序之间的通道：都用分布式通知，内容是放在 object 里的 JSON 字符串
/// 扩展在沙盒里，发通知时 userInfo 必须为空，否则整条通知会被系统丢掉
public enum FinderChannel {
    /// 访达扩展的 bundle id（必须以主程序 bundle id 开头）
    public static let extensionID = "io.github.wymanlee01.xtools.finder"

    /// 扩展 → 主程序：扩展启动或收到 ping 时报到，内容是 FinderHello
    public static let hello = Notification.Name("io.github.wymanlee01.xtools.finder.hello")
    /// 主程序 → 扩展：主程序启动时让扩展报到
    public static let ping = Notification.Name("io.github.wymanlee01.xtools.finder.ping")
    /// 主程序 → 扩展：菜单配置，内容是 FinderConfig
    public static let config = Notification.Name("io.github.wymanlee01.xtools.finder.config")
    /// 扩展 → 主程序：用户点了菜单项，内容是 FinderCommand
    public static let command = Notification.Name("io.github.wymanlee01.xtools.finder.command")

    /// 发带内容的通知
    public static func post<T: Encodable>(_ name: Notification.Name, _ value: T) {
        let json = (try? JSONEncoder().encode(value)).flatMap { String(data: $0, encoding: .utf8) }
        send(name, json)
    }

    /// 只发通知名（如 ping）
    public static func post(_ name: Notification.Name) {
        send(name, nil)
    }

    private static func send(_ name: Notification.Name, _ json: String?) {
        DistributedNotificationCenter.default().postNotificationName(name, object: json, userInfo: nil,
                                                                     deliverImmediately: true)
    }

    /// 从通知里解出内容
    public static func decode<T: Decodable>(_ type: T.Type, from notification: Notification) -> T? {
        guard let json = notification.object as? String else { return nil }
        return try? JSONDecoder().decode(type, from: Data(json.utf8))
    }
}

/// 扩展报到：带上自己的版本号，主程序据此判断扩展进程是不是旧版本
public struct FinderHello: Codable, Equatable {
    public var version: String

    public init(version: String) {
        self.version = version
    }
}

/// 主程序推给扩展的配置；running 为 false 表示主程序退出了
public struct FinderConfig: Codable, Equatable {
    public var version: String
    public var running: Bool
    /// 「新建文件 ▸」里的模板
    public var templates: [FinderMenuEntry]
    /// 「用 App 打开 ▸」里的 App
    public var apps: [FinderMenuEntry]
    /// 「复制到 ▸」「移动到 ▸」里的常用目录
    public var favorites: [FinderMenuEntry]
    /// 剪切时剪贴板的 changeCount：和当前剪贴板一致时才显示「粘贴」；nil 表示没有待粘贴的剪切项
    public var cutChangeCount: Int?
    /// 待粘贴的项数
    public var cutCount: Int

    public init(version: String, running: Bool, templates: [FinderMenuEntry] = [], apps: [FinderMenuEntry] = [],
                favorites: [FinderMenuEntry] = [], cutChangeCount: Int? = nil, cutCount: Int = 0) {
        self.version = version
        self.running = running
        self.templates = templates
        self.apps = apps
        self.favorites = favorites
        self.cutChangeCount = cutChangeCount
        self.cutCount = cutCount
    }
}

/// 子菜单里的一项：id 回传给主程序；图标取自 iconPath 指向的文件，或 iconType 这个后缀的文件类型
public struct FinderMenuEntry: Codable, Equatable {
    public var id: String
    public var title: String
    public var iconPath: String?
    public var iconType: String?

    public init(id: String, title: String, iconPath: String? = nil, iconType: String? = nil) {
        self.id = id
        self.title = title
        self.iconPath = iconPath
        self.iconType = iconType
    }
}

/// 扩展转给主程序的命令
public struct FinderCommand: Codable, Equatable {
    public enum Action: String, Codable {
        /// 新建文件，arg = 模板 id
        case newFile
        /// 剪切选中项
        case cut
        /// 把剪切的文件移动到 directory
        case paste
        /// 复制 / 移动选中项，arg = 目标目录；arg 为空时弹窗选择
        case copyTo, moveTo
        /// 用 App 打开，arg = App 的 id（bundle id 或 .app 路径）
        case openWith
        /// 把选中的文件夹加入常用目录
        case addFavorite
    }

    public var action: Action
    /// 选中的文件（路径）
    public var items: [String]
    /// 右键时访达当前所在的目录
    public var directory: String?
    public var arg: String?

    public init(action: Action, items: [String], directory: String?, arg: String? = nil) {
        self.action = action
        self.items = items
        self.directory = directory
        self.arg = arg
    }
}
