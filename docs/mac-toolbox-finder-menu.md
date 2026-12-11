# mac-toolbox 右键菜单方案

> 状态：5 个功能都已实现（2026-10-27），见 mac-toolbox README「右键菜单」。和下文的出入：pptx 没有内置（PowerPoint 格式太复杂，本机也没装 PowerPoint / Keynote），用自定义模板代替。

目标：在访达右键菜单里加 5 个功能——**新建文件、拷贝路径、剪切 / 粘贴、用终端或 IDE 打开、复制 / 移动到常用目录**。功能范围参考超级右键（iRightMouse），实现自己设计。

## 1. 技术路线（已实测）

访达右键菜单只能通过 **Finder Sync 扩展**（`.appex`）来加。下面几条都在本机（macOS 27.0.1，只装了命令行工具，签名用 `xTools Dev` 证书）跑通过：

| 验证项 | 结果 |
|---|---|
| SwiftPM `executableTarget` 链接时加 `-e _NSExtensionMain`，编出扩展可执行文件，并能依赖包里的共享模块 | ✅ |
| 放进 `xx.app/Contents/PlugIns/xx.appex`，带沙盒 entitlement 自签名后，`pluginkit` 能识别；启用后访达会拉起扩展进程 | ✅ |
| 扩展 → 主程序：`DistributedNotificationCenter`，`object` 里放 JSON 字符串 | ✅ 注意：沙盒里 `userInfo` 必须为空，否则整条通知被丢弃 |
| 主程序 → 扩展：同样方式推送配置 | ✅ |
| 扩展在沙盒里直接写剪贴板 | ✅ |

结论：**不需要 Xcode，也不需要 App Group**。App Group 自签名证书用不了，因此设置统一由主程序推送给扩展。

## 2. 架构

```
访达 ──右键──▶ FinderExtension（沙盒，只负责画菜单、发命令）
                    │  DistributedNotification（JSON 命令）
                    ▼
               App ─▶ FeatureFinderMenu（不在沙盒，执行文件操作、管理设置）
                    │  DistributedNotification（JSON 配置）
                    ▼
               FinderExtension 缓存配置，用来生成菜单
```

| Target | 类型 | 职责 |
|---|---|---|
| `FinderMenuShared` | library | 命令、配置的 Codable 结构和通知名，扩展和主程序共用（不依赖 AppKit 以外的东西） |
| `FinderExtension` | executable（链接 `_NSExtensionMain`） | `FIFinderSync` 子类：监听目录、生成菜单、把点击翻译成命令。只有“拷贝路径”在扩展里直接做完 |
| `FeatureFinderMenu` | library，依赖 `ToolboxCore` + `FinderMenuShared` | 实现 `ToolModule`：接收命令、执行文件操作、推送配置、设置页、开启引导 |

为什么文件操作放在主程序里做：扩展在沙盒里没有读写任意目录的权限，也没法拉起其他 App 去打开别的路径；主程序不在沙盒，没有这些限制。

**握手**：
- 扩展启动时发 `hello`，主程序收到后回推配置（带版本号）。
- 主程序启动或设置改变时，也会主动推送一次配置。
- 扩展没收到过配置（主程序没在运行）时，菜单里只显示「拷贝路径」和「启动 xTools」。

## 3. 菜单

先平铺在右键菜单里，不套一层「xTools ▸」：

| 右键位置 | 菜单项 |
|---|---|
| 选中文件 / 文件夹 | 拷贝路径、剪切、复制到 ▸、移动到 ▸、用 App 打开 ▸；只选中一个文件夹时多一项「添加到常用目录」 |
| 窗口空白处 | 新建文件 ▸、拷贝路径、粘贴（只在有待粘贴的剪切项时出现，显示为「粘贴 N 项」）、用 App 打开 ▸ |

**监听范围**：
- `directoryURLs = ["/"]`，外接磁盘挂载时把 `/Volumes/xxx` 也加进去。
- iCloud、OneDrive 这类 File Provider 目录，系统从 macOS 14 起不给 Finder Sync 扩展显示菜单，这一版不处理。

## 4. 各功能设计

### 4.1 新建文件
- **目标目录**：右键的当前目录（`targetedURL`）。
- **文件名**：「未命名.后缀」；重名时依次用「未命名 2.后缀」「未命名 3.后缀」。
- **新建之后**：在访达里选中新文件，用户按回车即可改名；设置里可选“新建后自动打开”。
- **内置模板**：

| 模板 | 生成方式 |
|---|---|
| 文本 `.txt`、Markdown `.md` | 空文件 |
| RTF `.rtf` | `NSAttributedString` 写出 |
| Word `.docx` | `NSAttributedString` 的 `.officeOpenXML` 类型写出（系统自带，不需要额外文件） |
| Excel `.xlsx` | 代码生成最小的空工作簿：几个 XML 用系统自带的 `zip` 打包 |

- **自定义模板**：设置里「添加模板文件…」，把文件拷到 `~/Library/Application Support/xTools/finder-templates/`。新建时复制这个模板，名称和后缀都跟着模板文件走。Pages、Keynote、PSD 这类没内置的格式，都用这种方式加。

### 4.2 拷贝路径
- 选中多项时，每项路径占一行；在空白处右键时，拷贝当前目录的路径。
- 在扩展里直接写剪贴板，主程序没运行也能用。

### 4.3 剪切 / 粘贴
- **剪切**：
  - 把选中文件的 URL 写进剪切板，效果和 ⌘C 一样（访达里按 ⌥⌘V 移动是否可用还没验证）。
  - 主程序同时记下“待剪切列表”和当时剪切板的 `changeCount`。
- **粘贴**：在目标目录空白处出现「粘贴 N 项」，点了就逐个 `moveItem`；跨磁盘移动由系统自动处理成“复制 + 删除”。完成后清空待剪切列表，弹一个 HUD 提示。
- **剪切什么时候失效**：剪切板又被复制了别的东西（`changeCount` 变了）、源文件已经不在了，或者用户已经用 ⌥⌘V 移走了。
- **拦截**：移动到原来的目录不做任何操作；把文件夹移进它自己的子目录时直接拒绝。
- 不提供撤销（访达自己的 ⌘Z 管不到这次移动）。

### 4.4 用终端 / IDE 打开（「用 App 打开 ▸」）
- **打开哪个目录**：选中的是文件夹就打开它；选中的是文件就打开它所在的目录；在空白处右键就打开当前目录。
- **怎么打开**：主程序调用 `NSWorkspace.open([目录], withApplicationAt:)`。终端、iTerm2、VSCode、JetBrains 这些 App 都支持“传入一个目录”的打开方式。
- **列表里显示哪些 App**：
  - 默认列表：终端、iTerm2、Warp、VSCode、Cursor、IDEA、PyCharm、WebStorm、GoLand、Sublime Text、Typora、Obsidian。
  - 只显示本机已安装的（按 bundle id 查）。
  - 设置里可以勾选显示哪些、调整顺序，还能「添加 App…」。

### 4.5 常用目录：复制到 / 移动到
- **常用目录列表**：在设置里增删、排序；也可以右键单个文件夹，用「添加到常用目录」加进来。
- **子菜单内容**：「复制到 ▸」「移动到 ▸」下面列出常用目录，最后一项是「选择文件夹…」，由主程序弹出 `NSOpenPanel`。
- **执行方式**：复制和移动都放在后台队列里执行，完成后弹 HUD，例如“已复制 3 项到「下载」”。

### 4.6 共用规则
- **重名**：统一“保留两者”，自动改名为「名称 2」，不弹窗，和访达选“保留两者”时的结果一致。新建、粘贴、复制、移动都按这条规则。
- **权限**：主程序第一次操作桌面、文稿、下载目录时，系统会各弹一次授权；要彻底免弹，可以在设置页引导用户开“完全磁盘访问”。

## 5. 开启引导与更新

- **开启引导**：
  - 设置页显示扩展状态（`FIFinderSyncController.isExtensionEnabled`）。
  - 没开启时，按钮「去开启」调用 `FIFinderSyncController.showExtensionManagementInterface()`。
  - 同时给出兜底命令 `pluginkit -e use -i io.github.wymanlee01.xtools.finder`，可以一键复制。
- **更新**：
  - 实测发现，扩展进程被杀掉后，访达不会自动重新拉起它。
  - 所以主程序启动后，如果握手发现扩展版本和自己不一致，就执行一次 `pluginkit -e ignore` + `-e use` 让扩展重启。
  - 这一步只在“扩展原本已开启”时做，不改变用户的选择。
- **打包**（`bundle.sh`）：
  - 多编一个 `FinderExtension` 产物，放到 `xTools.app/Contents/PlugIns/xToolsFinder.appex`，并生成它的 Info.plist（扩展点 `com.apple.FinderSync`，主类 `FinderExtension.FinderExt`）。
  - 签名顺序：先带沙盒 entitlement 签 appex，再签 app。
  - 检查更新的签名校验会一并校验嵌套的扩展，同一张证书签出来的，校验能通过。

## 6. 要改的文件

| 文件 | 改动 |
|---|---|
| `Package.swift` | 加 `FinderMenuShared`、`FinderExtension`、`FeatureFinderMenu` 和测试 target；App 依赖 `FeatureFinderMenu` |
| `Sources/FinderMenuShared/` | `FinderCommand.swift`（命令）、`FinderMenuConfig.swift`（配置）、通知名 |
| `Sources/FinderExtension/FinderExt.swift` | `FIFinderSync` 子类：菜单、握手、拷贝路径 |
| `Sources/FeatureFinderMenu/` | `FinderMenuModule.swift`（模块、命令分发）、`FileOps.swift`（新建 / 移动 / 复制 / 重名规则）、`CutBoard.swift`（剪切状态）、`OpenWithApps.swift`、`FinderTemplates.swift`、`FinderMenuSettings*.swift`（设置与设置页）、`FinderExtensionStatus.swift`（开启检测、重启扩展） |
| `Sources/App/AppDelegate.swift` | `modules` 加一行 `FinderMenuModule()` |
| `scripts/bundle.sh` | 打包、签名 appex；新增 `scripts/finder-ext.entitlements` |
| `Tests/FeatureFinderMenuTests/` | 重名命名、目标目录判定、剪切失效、移进自身子目录拦截、命令 / 配置编解码 |
| `README.md`、`docs/mac-toolbox-design.md` | 功能表、设置表、目录；设计文档的阶段表里加一行 |

## 7. 分步实施

| 步骤 | 内容 | 完成标志 |
|---|---|---|
| 1 | 打通链路：三个 target、打包签名、开启引导、握手、**拷贝路径** | `bundle.sh` 打出来的 app 装好后，右键能拷贝路径 |
| 2 | **新建文件**：内置模板 + 自定义模板 | 空白处右键能新建 txt / md / rtf / docx 和自定义模板文件 |
| 3 | **用 App 打开**：默认列表 + 设置页勾选 | 右键用终端 / VSCode 打开对应目录 |
| 4 | **剪切 / 粘贴** + **常用目录复制 / 移动**（共用 FileOps） | 跨目录、跨磁盘移动成功，重名自动改名 |
| 5 | 版本握手后重启扩展、README / 设计文档、单元测试补全 | `scripts/test.sh` 全过，升级后菜单是新版本 |

## 8. 默认决定（如有不同意见再改）

1. 菜单平铺，不收进「xTools ▸」子菜单。以后可以在设置里加一个“合并为子菜单”的开关。
2. 重名一律“保留两者”，不弹窗询问。
3. xlsx 内置：代码生成最小的空模板（几个 XML 用系统 zip 打包）；pptx 不内置，用自定义模板。
4. iCloud、OneDrive 目录这一版不支持。

## 附录：超级右键的实现方式（静态分析）

对象：本机 `/Applications/iRightMouse Pro.app` v2.5.0（App Store 版）。分析了 Info.plist、entitlements、链接库、ObjC 元数据、字符串、偏好文件和 AppleScript。没碰注册、购买校验相关的逻辑。

| 方面 | 超级右键的做法 | 对我们的影响 |
|---|---|---|
| 沙盒 | 主程序和扩展**都在沙盒里**，这是 App Store 的强制要求 | 我们不上架，主程序不进沙盒，所以能直接做文件操作 |
| 共享设置 | App Group `4K6FWZU8C4.group.cn.better365.iRightMouse`，双方读写同一份 UserDefaults（键名如 `config`、`arrOfCreateNewFile`、`arrOfCommonPath`、`FileCut`） | 自签名证书没有 App Group，继续用“主程序推送配置” |
| 文件读写权限 | 让用户在 `NSOpenPanel` 里选中根目录「/」（“授权根目录”），把 security-scoped bookmark 存起来（`YLBookmarkDatas['file:///']`），扩展解开 bookmark 后**在扩展里直接** `moveItem`、`copyItem` | 我们不需要这一步，由主程序执行 |
| 进程通信 | `CFNotificationCenter`（Darwin 通知，不带数据）通知对方“设置变了”，数据放在 App Group 里；需要主程序弹窗时，用 `iRightMousePro://` URL scheme 拉起主程序 | 印证了“通知 + 数据分开传”的思路；URL scheme 可以作为主程序没运行时的拉起方案 |
| 扩展结构 | `FinderSync` 主类只负责 `menu(for:)`，动作都在 `RightMenu` 里：`newFile:`、`copyFileTo:`、`moveFileTo:`、`commonDir:`、`chooseFloder:`、`toolbox:`、`fileInfo:` | 和我们的划分一致 |
| 剪切 | 剪切列表存在共享设置的 `FileCut`（路径数组）里，粘贴时逐个移动 | 和我们的设计一致；我们还加了“剪贴板变了就失效”的判断 |
| 新建文件 | 每种格式都**内置一个真实的模板文件**（xlsx、pptx、key、numbers、psd、ai…），复制到共享容器的 `Templates/CreateNewFile/` 后再拷贝出来 | 建议我们也内置自己生成的空 xlsx、pptx 模板，不再只靠用户添加 |
| 用 App 打开 | 终端走系统服务「New Terminal at Folder」；其他 App 用 AppleScript：`mdfind` 找到 .app，再用 `do shell script` 直接启动它的可执行文件并传入路径。沙盒里只能通过用户安装到 `~/Library/Application Scripts/` 的脚本执行 | 我们直接用 `NSWorkspace.open(_:withApplicationAt:)`，更简单也更稳 |
| 弹窗位置 | 扩展把鼠标位置写进 `FinderSyncMouseLocation`，主程序弹窗（选择文件夹、通过窗口新建）时用这个位置 | 可以借鉴：命令里带上鼠标位置，`NSOpenPanel` 等窗口在鼠标附近弹出 |
| iCloud 目录 | 绕开 Finder Sync：按住修饰键（默认 ⇧）右键时，主程序自己在鼠标处弹出菜单（`enableiRightMouseContextMenu`、`Simulate Right Click on Blank Area`） | 以后要支持 iCloud 目录时可以这么做（需要辅助功能权限读取访达当前选中项） |
| 外接磁盘 | 监听范围额外加了 `/System/Volumes/` 和外接卷，可在设置里开关 | 和我们的设计一致 |
| 增强组件 | 官网另外提供一个 Service 组件（`cn.better365.iRightMousePro.Service`，本机没装），做沙盒里做不了的事 | 我们不在沙盒里，不需要 |
