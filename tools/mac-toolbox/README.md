# xTools 使用与开发指南

[下载安装](../../README.md#安装) · [偏好设置](#偏好设置) · [构建与运行](#构建与运行) · [签名与发布](#签名与发布) · [项目结构](#项目结构)

xTools 常驻 Mac 菜单栏。第一次使用时，点击菜单栏图标，选择「检查权限…」。截图、屏幕文字识别和录屏需要「屏幕录制」权限，自动粘贴和分屏需要「辅助功能」权限。访达扩展需要[单独启用](#右键菜单)。

## 当前功能

| 入口 | 适合做什么 |
| --- | --- |
| [截图与标注](#截图与标注) · `F5` | 选中弹框或任意区域，画箭头、打码、取色、保存或复制 |
| [贴图](#贴图) · `F6` | 让参考图或文字悬浮在其他窗口上方 |
| [粘贴板](#粘贴板) · `F7` | 找回之前复制的文字、图片和文件，收藏常用内容 |
| [OCR](#ocr) · `F8` | 读取图片、视频画面里的文字或二维码 |
| [录屏](#录屏) · `F9` | 录制指定区域，可选系统声音或麦克风 |
| [分屏](#分屏) · `⌃⌥` 加方向键 | 并排摆放窗口，在多个显示器之间移动 |
| [右键菜单](#右键菜单) · 访达扩展 | 从模板新建文件、拷贝路径、整理文件 |

以下均为默认快捷键。`⌘` 表示 Command，`⌥` 表示 Option，`⌃` 表示 Control，`⇧` 表示 Shift。功能键触发系统操作时，请同时按住 `fn`。

### 截图与标注

按 `F5` 冻结画面。将鼠标移到弹框或卡片上，滚动可在不同层级之间切换，单击选中高亮区域。需要截取任意范围时，直接拖动框选。

**只想取色？** 在框选前把光标移到目标像素，按 `C` 复制 HEX，或按 `⇧C` 复制 RGB。放大镜显示光标附近的细节。

| 操作 | 方法 |
| --- | --- |
| 移动和调整选区 | 拖动选区内部移动，拖动边缘手柄缩放。方向键移动 1 点，按住 `⇧` 每次移动 10 点 |
| 绘制形状 | `1` 矩形、`2` 椭圆、`3` 直线、`4` 箭头。按住 `⇧` 画正方形、正圆或锁定线条角度 |
| 标记重点 | `5` 画笔、`6` 马赛克、`7` 文字、`8` 步骤编号、`9` 高亮 |
| 编辑标注 | 点选已有标注后拖动或修改样式。滚轮调整不透明度，选中步骤标注时改序号。按 Delete 删除 |
| 撤销、重做 | `⌘Z` 撤销，`⇧⌘Z` 重做 |
| 复制或保存 | `↩` 或 `⌘C` 复制。空格或 `⌘S` 保存并复制，默认在桌面保存 PNG |
| 继续处理 | `T` 将带标注的选区贴在原位，`O` 识别文字，`Esc` 取消截图 |

选择标注工具后，选区会锁定。样式栏可调整颜色、大小和不透明度，也可设置矩形圆角、画笔模糊、马赛克效果、文字字体和背景。把鼠标停在工具栏按钮上，可在浮动提示里修改单键快捷键。若新键已分配，两项操作会交换按键。

### 贴图

按 `F6` 可把剪贴板中的图片、图片文件、PDF 或文字贴到屏幕上。文字会渲染成图片。刚用 `F5` 截好图时，直接按 `T` 即可贴图。

| 操作 | 方法 |
| --- | --- |
| 移动 | 拖动贴图，或用方向键微调 |
| 缩放 | 滚轮或触控板捏合。按 `0`、`1`、`2` 分别切到 50%、100%、200% |
| 调整外观 | 按住 `⌥` 滚动调整透明度（10% 到 100%），按 `H` 切换阴影和光晕。右键可旋转或翻转 |
| 拷贝或另存为 | `⌘C` 拷贝，`⇧⌘S` 另存为 |
| 临时隐藏 | `⇧F6` 隐藏全部贴图，再按一次恢复 |
| 关闭 | 双击、点关闭按钮、按 `Esc` 或 `⌘W` 关闭当前贴图。`⇧⌘W` 关闭全部 |

### 粘贴板

在目标应用中按 `F7`，历史面板会出现在鼠标附近。输入关键词搜索，或按文字、图片、文件和收藏筛选。点击左上角图钉可固定面板，拖动顶栏或底栏空白处可以移动，拖动右下角可以调整大小。下次打开会沿用上次的尺寸。

| 操作 | 快捷键 |
| --- | --- |
| 选择并粘贴 | `↑` `↓` 选择，`↩` 或双击粘贴，`⇧↩` 粘贴纯文本 |
| 按顺序粘贴 | `⌘1` 到 `⌘9` 直接粘贴当前列表中对应的记录 |
| 只拷贝 | `⌘C`，然后回到目标应用按 `⌘V` |
| 预览 | 搜索框为空时按空格，再按一次收起 |
| 收藏或取消收藏 | `⌘P` |
| 删除记录 | `⌘⌫` |

右键点击图片可以直接贴到屏幕，右键点击文件可以在访达中显示。若未授予「辅助功能」权限，或关闭了「选中后自动粘贴」，按回车后内容会写入剪贴板，需手动按 `⌘V` 粘贴。

#### 历史记录与隐私

历史记录保存在本机的 `~/Library/Application Support/xTools/clipboard/`。重复复制的内容会移到最前，并保留收藏状态。点击面板右上角的齿轮可管理以下设置。

- **最多保存**默认 300 条，**保留时间**默认 30 天。超过任一限制的未收藏记录会被清理。选择「永久」后仍受条数限制。
- **忽略的应用**默认包含钥匙串访问、密码、1Password、Bitwarden 和 LastPass。xTools 也会跳过标记为隐藏、临时或自动生成的剪贴板内容。其他应用中复制的敏感文字仍可能被记录，可将这些应用加入忽略列表。
- **清空历史，保留收藏**只删除未收藏记录。要删除某条收藏，选中后按 `⌘⌫`。

### OCR

按 `F8` 框选画面，按回车、双击或点「识别文字」。已经在截图界面选好区域时，按 `O` 即可。选区内有二维码时优先返回二维码内容。要提取旁边的文字，请缩小选区，避开二维码。

文字识别使用 macOS Vision，支持简繁中文、英语、法语、意大利语、德语、西班牙语和葡萄牙语。默认显示可编辑的结果窗口，按 `Esc` 关闭。在「偏好设置 → OCR」可开启合并换行、显示窗口并复制，或直接复制结果。识别最长等待 90 秒，期间可从菜单栏取消。

### 录屏

1. 按 `F9` 框选区域，按回车或点「开始录制」。默认倒计时 3 秒，倒计时期间再按 `F9` 可以取消。
2. 红色边框表示正在录制。按 `⇧F9` 暂停，边框变成橙色虚线，再按一次继续。暂停时间不计入视频。
3. 按 `F9` 或从菜单栏计时器选择「停止录制」。默认保存到「影片」文件夹。取消另存为或保存失败时，请按提示找回临时录像。

| 「偏好设置 → 录屏」 | 可选项 |
| --- | --- |
| 视频 | MP4（默认）或 MOV，15、30（默认）或 60 FPS |
| 倒计时 | 关闭、3 秒或 5 秒 |
| 声音 | 系统声音和麦克风默认关闭。麦克风选项需要 macOS 15 或更高版本 |
| 保存 | 本地文件、剪贴板或两者。可指定目录或每次询问 |
| 完成后 | 仅提示、播放视频或在访达中显示 |

### 分屏

先选中要调整的窗口，再使用快捷键或菜单栏的「窗口分屏」。例如，选中浏览器按 `⌃⌥←`，再选中编辑器按 `⌃⌥→`，两个窗口就会左右并排。

| 布局 | 默认快捷键 |
| --- | --- |
| 左、右、上、下半屏 | `⌃⌥` 加对应方向键 |
| 左上、右上、左下、右下四分之一 | `⌃⌥U`、`⌃⌥I`、`⌃⌥J`、`⌃⌥K` |
| 上一个、下一个显示器 | `⌃⌥⌘←`、`⌃⌥⌘→`，保留相对位置和比例 |
| 最大化、居中 | `⌃⌥↩`、`⌃⌥C` |
| 还原到分屏前的位置和大小 | `⌃⌥⌫` |

在「偏好设置 → 分屏」可调整窗口间距、修改快捷键或设置忽略的应用。只有一块显示器、窗口已经处于目标位置或没有可还原的位置时，相应菜单项会变灰。

### 右键菜单

打开「偏好设置 → 访达菜单」，点击「前往开启…」，在系统设置中勾选 xTools 访达扩展。返回访达，在本地文件夹里点右键。部分云盘目录可能不显示扩展菜单。

| 右键位置 | 可以做什么 |
| --- | --- |
| 文件夹空白处 | 新建文本、Markdown、RTF、Word 或 Excel 文件，拷贝当前目录路径 |
| 一个或多个文件 | 拷贝路径（每项一行），剪切，复制或移动到常用目录或指定文件夹 |
| 单个文件夹 | 添加到常用目录，或用终端、编辑器等应用打开 |
| 文件或空白处 | 选择「用 App 打开」，在指定应用中打开所在目录或当前目录 |

**使用自己的模板。** 在「访达菜单 → 自定义模板」点击「添加…」，或把文件放到 `~/Library/Application Support/xTools/finder-templates/`。下次在文件夹空白处点右键，就能从「新建文件」选择该模板。

**移动文件。** 选中文件后右键「剪切」，到目标文件夹空白处右键「粘贴 N 项」。中途复制其他内容会取消这次剪切。用「复制到」或「移动到」时，重名文件会自动加序号，原文件不会被覆盖。

如果右键菜单只有「拷贝路径」和「启动 xTools」，请先启动主程序。

## 偏好设置

点击菜单栏图标，选择「偏好设置…」。在「通用」页可以查看权限、检查更新和管理以下选项。

- **登录时启动 xTools** 从 v0.2.5 起默认开启。已有登录项会保留，等待系统批准的项目仍需批准。旧版没有记录你是否曾主动关闭此选项，因此从 v0.2.4 或更早版本升级后，首次运行时如果没有登录项，xTools 会尝试添加一次。此后手动关闭会保留你的选择。
- **显示菜单栏图标** 默认开启。隐藏后，从「应用程序」再次打开正在运行的 xTools 即可进入偏好设置。
- **自动检查更新** 默认开启。启动时距上次成功检查超过 24 小时会检查更新，打开通用页也会检查。发现新版后，点击「立即更新」查看说明，确认后才安装。
- **恢复全部默认设置** 会重置偏好设置和快捷键，并重新尝试开启登录时启动。剪贴板历史会保留。

截图的阴影、圆角和保存位置在「截图」页调整。贴图圆角在「贴图」页单独设置。全局快捷键可在对应功能页修改，截图工具栏的单键快捷键在截图时修改。

## 构建与运行

项目使用 Swift 6、AppKit 和 Swift Package Manager，最低支持 macOS 14。打包脚本只生成 Apple 芯片（`arm64`）版本。可使用带 Swift 6 的 Xcode 或 Command Line Tools。

在仓库根目录运行以下命令。

```bash
cd tools/mac-toolbox
./scripts/test.sh
./scripts/bundle.sh
open dist/xTools.app
```

- [test.sh](scripts/test.sh) 会在需要时指定 Swift Testing 的宏插件路径。直接运行 `swift test` 遇到 `plugin for module 'TestingMacros' not found` 时，请使用该脚本。
- [bundle.sh](scripts/bundle.sh) 从 [VERSION](VERSION) 读取版本号，默认编译 Release，并将访达扩展打包到 `xTools.app/Contents/PlugIns/xToolsFinder.appex`。调试时可运行 `CONFIG=debug ./scripts/bundle.sh`。
- 打开的应用会使用真实的用户偏好和 macOS 登录项。只想验证登录启动逻辑时，运行 `./scripts/test.sh --filter LaunchAtLoginTests`，测试会模拟系统状态。

## 签名与发布

本地构建优先使用 `SIGN_IDENTITY` 指定的代码签名身份，其次查找钥匙串里的 `xTools Dev`。两者都没有时使用临时签名。临时签名版本重新构建后可能需要重新授权，也无法使用应用内更新。

<details>
<summary>为本地开发创建固定的自签名证书</summary>

已有 `xTools Dev` 证书时请复用。以下命令适用于首次创建本地开发证书，请在空的临时目录中运行，并将两处「临时密码」替换为相同的一次性密码。

```bash
cat > cert.cnf <<'EOF'
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = xTools Dev
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 3650 -config cert.cnf
/usr/bin/openssl pkcs12 -export -inkey key.pem -in cert.pem -name "xTools Dev" -out xtools.p12 -passout pass:临时密码
security import xtools.p12 -k ~/Library/Keychains/login.keychain-db -P 临时密码 -T /usr/bin/codesign
rm key.pem cert.pem xtools.p12 cert.cnf
```

用 `security find-identity -p codesigning` 查看签名身份。新建的同名证书与已有发布证书不同，无法用于给旧版本发布兼容更新。

</details>

### 发布新版本

1. 在 GitHub Actions 的仓库 Secrets 中配置 `XTOOLS_CERT_P12_BASE64` 和 `XTOOLS_CERT_PASSWORD`，分别存放发布证书及私钥导出的 P12 文件的 Base64 内容和导出密码。
2. 更新 [VERSION](VERSION) 和[发布说明](../../.github/release-notes.md)，运行测试并提交。推送与版本号完全匹配的 `v<版本号>` 标签。
3. [发布工作流](../../.github/workflows/release.yml) 会核对版本、运行测试、导入证书、打包并创建 GitHub Release。检查附件是否同时包含手动安装用的 `xTools-<版本号>.dmg` 和应用内更新用的 `xTools-<版本号>.zip`。

本地打包可在 `tools/mac-toolbox` 下运行 [`./scripts/release.sh`](scripts/release.sh)。它需要钥匙串中有 `xTools Dev` 证书，产物位于 `dist/`。

应用从 GitHub Releases 获取最新正式版。要使用其他公开发布仓库，可运行 `UPDATE_REPO=owner/repo ./scripts/bundle.sh`。安装前会校验新应用的 Bundle ID、签名完整性以及当前应用的签名要求。发布时请沿用原证书。

## 项目结构

| 目录 | 职责 |
| --- | --- |
| [App](Sources/App) | 组装模块，管理菜单栏、设置窗口、登录项和更新提示 |
| [ToolboxCore](Sources/ToolboxCore) | 定义模块和服务协议，管理快捷键、权限、设置与剪贴板监听 |
| [FeatureScreenshot](Sources/FeatureScreenshot) · [FeaturePin](Sources/FeaturePin) · [FeatureOCR](Sources/FeatureOCR) | 选区、标注、贴图和文字识别 |
| [FeatureRecord](Sources/FeatureRecord) | 使用 ScreenCaptureKit 和 AVAssetWriter 录制并保存视频 |
| [FeatureClipboard](Sources/FeatureClipboard) · [FeatureWindow](Sources/FeatureWindow) | 管理剪贴板历史与面板，通过辅助功能接口调整窗口 |
| [FeatureFinderMenu](Sources/FeatureFinderMenu) · [FinderExtension](Sources/FinderExtension) · [FinderMenuShared](Sources/FinderMenuShared) | 主程序执行文件操作，扩展生成菜单，两端共享消息格式和路径规则 |
| [AppUpdater](Sources/AppUpdater) | 检查更新、下载、验证签名和替换应用 |
| [Tests](Tests) | 各模块测试与应用级回归测试 |

新增功能时，在 `Sources/` 下建立 `FeatureXxx` 模块，实现 `ToolModule`，在 [Package.swift](Package.swift) 声明依赖，并在 [AppDelegate](Sources/App/AppDelegate.swift) 的 `modules` 中注册。功能模块之间通过 `ToolboxCore` 的协议和 `ServiceRegistry` 协作，避免相互导入。

[模块设计](../../docs/mac-toolbox-design.md) · [访达扩展设计](../../docs/mac-toolbox-finder-menu.md) · [返回项目首页](../../README.md)
