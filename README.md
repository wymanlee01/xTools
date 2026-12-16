<h1 align="center">xTools · macOS 效率工具箱</h1>

<p align="center">
  用 Swift 和 AppKit 开发的原生 Mac 菜单栏应用。按 F5 截图标注、T 贴图，按 F7 搜索剪贴板历史。还支持 OCR 文字识别、二维码读取、录屏、窗口分屏和访达扩展。
</p>

<p align="center">
  <a href="README.en.md">English</a> · <a href="https://wymanlee01.github.io/xTools/">官网</a> ·
  <a href="https://github.com/wymanlee01/xTools/releases/latest"><strong>下载最新版</strong></a> ·
  <a href="#安装">安装说明</a> ·
  <a href="tools/mac-toolbox/README.md#当前功能">完整使用指南</a> ·
  <a href="https://github.com/wymanlee01/xTools/issues">反馈问题</a>
</p>

<p align="center">
  <img src="docs/images/clipboard.png" width="34%" alt="粘贴板面板展示收藏、颜色、代码和链接示例">
  &nbsp;
  <img src="docs/images/settings.png" width="59%" alt="粘贴板偏好设置，可调整快捷键、历史保留时间和忽略的应用">
</p>

## 五个常用快捷键

| 默认按键 | 功能 | 常用操作 |
| :---: | --- | --- |
| <kbd>F5</kbd> | 截图 | 悬停吸附弹框或卡片，滚轮切换选区层级，单击选中或拖动框选。标注后按回车复制、空格保存、`T` 贴到屏幕 |
| <kbd>F6</kbd> | 贴图 | 将剪贴板中的图片或文字悬浮在桌面。滚轮缩放，`⌥` 加滚轮调透明度，`⇧F6` 隐藏或显示全部 |
| <kbd>F7</kbd> | 粘贴板 | 输入关键词搜索历史，方向键选择，回车粘贴，`⇧↩` 粘贴纯文本 |
| <kbd>F8</kbd> | 识别文字 | 框选图片或视频中的文字，按回车识别。遇到二维码时优先读取二维码内容 |
| <kbd>F9</kbd> | 录屏 | 框选区域并确认开始录制，`⇧F9` 暂停或继续，再按 `F9` 停止 |

如果功能键默认控制音量或亮度，请同时按住 `fn`。也可以从菜单栏打开「偏好设置」，在各功能页面修改快捷键。

## 安装

**需要 Apple 芯片（M 系列）和 macOS 14 或更高版本。** macOS 26 及以上使用原生液态玻璃显示粘贴板顶栏和底栏，较早的系统使用毛玻璃效果。

1. 打开 [GitHub Releases](https://github.com/wymanlee01/xTools/releases/latest)，在 **Assets** 中下载 `xTools-版本号.dmg`。同一页面的 ZIP 包供应用内更新使用。
2. 打开 DMG，将 **xTools** 拖到「应用程序」，再从那里启动。
3. 点击菜单栏里的 xTools 图标，选择「检查权限…」。截图、屏幕文字识别和录屏需要屏幕录制权限，自动粘贴和窗口分屏需要辅助功能权限。未授权自动粘贴时，仍可选中记录后手动按 `⌘V`。

> xTools 使用自签名证书，尚未经过 Apple 公证。如果首次启动被拦截，请先确认安装包来自本仓库，再到「系统设置 → 隐私与安全性」中选择「仍要打开」。

后续可在「偏好设置 → 通用」中检查更新。

## 日常用法

### 一边看参考图，一边改内容

按 `F5` 框选参考区域，按 `T` 把选区贴在原位。切换到编辑器后，参考图仍悬浮在上方。按 `H` 可以开关光晕，双击贴图即可关闭。

需要对照两个窗口时，分别选中它们，按 `⌃⌥←` 和 `⌃⌥→` 让它们左右并排。按 `⌃⌥⌫` 还原当前窗口的位置和大小。

### 找回刚才复制的内容

按 `F7` 打开粘贴板，可按文字、图片、文件或收藏筛选。搜索框为空时按空格预览，按 `⌘P` 收藏，按 `⌘1` 到 `⌘9` 直接粘贴对应记录。点击右上角齿轮可直接进入粘贴板设置。

历史记录保存在本机的 `~/Library/Application Support/xTools/clipboard/`。默认最多保留 300 条未收藏记录，保留期为 30 天。收藏不参与自动清理。可以单独关闭图片或文件记录，也可以把不希望记录的应用加入忽略列表。

### 在访达里新建和整理文件

在系统设置中启用 xTools 的访达扩展后，右键即可新建 Markdown、Word 或 Excel 文件，拷贝路径，将文件移动到常用目录，或用终端和编辑器打开文件夹。

把常用模板放进 `~/Library/Application Support/xTools/finder-templates/`，即可从「新建文件」菜单使用。详见[访达菜单说明](tools/mac-toolbox/README.md#右键菜单)。

## 从源码构建

项目使用 Swift 6、AppKit 和 Swift Package Manager。在装有 Swift 6 工具链的 Mac 上运行以下命令。

```bash
git clone https://github.com/wymanlee01/xTools.git
cd xTools/tools/mac-toolbox
./scripts/test.sh
./scripts/bundle.sh
open dist/xTools.app
```

[源码与构建说明](tools/mac-toolbox/README.md) · [模块设计](docs/mac-toolbox-design.md) · [发布工作流](.github/workflows/release.yml)
