<h1 align="center">xTools</h1>

<p align="center">
  Mac 菜单栏里的截图、贴图和剪贴板工具<br>
  支持文字与二维码识别、区域录屏、窗口分屏和访达右键菜单
</p>

<p align="center">
  <a href="https://github.com/wymanlee01/xTools/releases/latest"><strong>下载 Mac 版</strong></a> ·
  <a href="#安装">安装说明</a> ·
  <a href="tools/mac-toolbox/README.md#当前功能">使用指南</a> ·
  <a href="https://wymanlee01.github.io/xTools/">官网</a> ·
  <a href="README.en.md">English</a>
</p>

## 常用快捷键

| 按键 | 功能 | 接下来怎么做 |
| :---: | --- | --- |
| <kbd>F5</kbd> | 截图标注 | 框选后按 `↩` 复制、空格保存并复制、`T` 贴在原位，或按 `O` 识别文字 |
| <kbd>F6</kbd> | 贴图 | 把刚复制的文字或图片悬浮在其他窗口上方，按 `⇧F6` 隐藏或显示所有贴图 |
| <kbd>F7</kbd> | 剪贴板历史 | 输入关键词，按 `↑` `↓` 选择，按 `↩` 粘贴或 `⇧↩` 粘贴纯文本 |
| <kbd>F8</kbd> | 文字与二维码识别 | 框选后按 `↩`。选区内有二维码时优先读取二维码内容 |
| <kbd>F9</kbd> | 区域录屏 | 框选后按 `↩` 开始，按 `⇧F9` 暂停或继续，再按 `F9` 停止 |

如果按功能键时触发了系统操作，请同时按住 `fn`。也可以点击菜单栏里的 xTools 图标，在「偏好设置」中为各项功能换键。

## 安装

需要 **Apple 芯片（M 系列）的 Mac，运行 macOS 14 或更高版本**。

1. 在 [GitHub Releases](https://github.com/wymanlee01/xTools/releases/latest) 的 **Assets** 中下载 `xTools-版本号.dmg`。同页的 ZIP 包用于应用内更新。
2. 打开 DMG，将 xTools 拖到「应用程序」，从那里启动。xTools 常驻菜单栏，程序坞里没有图标。
3. 点击菜单栏图标，选择「检查权限…」。截图、识别和录屏需要「屏幕录制」，自动粘贴和分屏需要「辅助功能」。只想手动粘贴时，可以选中记录按 `⌘C`，再回到目标窗口按 `⌘V`。

> xTools 使用自签名证书，尚未经过 Apple 公证。如果 macOS 拦截首次启动，请先确认安装包来自本仓库，再到「系统设置 → 隐私与安全性」选择「仍要打开」。

在「偏好设置 → 通用」可以检查更新、控制菜单栏图标和登录时启动。**从 v0.2.5 起，默认开启登录时启动**。从旧版升级后，首次运行会尝试开启一次，之后手动关闭会保留你的选择。

## 找回之前复制的内容

<img align="right" src="docs/images/clipboard.png" width="236" alt="剪贴板面板中有收藏的发布清单、颜色值、代码和链接">

刚复制了一段代码，又复制了一个网址？在编辑器里按 `F7`，输入代码中的几个字，选中记录后按 `↩`，就能粘贴到原来的光标位置。

- **预览**　清空搜索框后按空格，查看完整内容。
- **收藏**　按 `⌘P` 收藏常用内容，之后从「收藏」里查找。
- **快速粘贴**　按 `⌘1` 到 `⌘9` 直接粘贴列表中的第 1 到第 9 条记录。
- **连续使用**　点击左上角图钉固定面板，拖动右下角调整大小。

历史记录保存在本机。默认最多保留 **300 条**未收藏记录，超过 **30 天**自动清理。收藏不受这两项限制。点击右上角齿轮可调整保留策略、管理忽略的应用或清空未收藏记录。

<br clear="right">

## 边看参考图边工作

按 `F5`，把鼠标移到弹框或卡片上，滚动切换选区层级，单击选中。按 `T` 把这块内容贴在原位，再切回编辑器。滚轮可以缩放贴图，按住 `⌥` 滚动可以调整透明度，双击即可关闭。

如果两个窗口都需要操作，先选中参考窗口按 `⌃⌥←`，再选中编辑器按 `⌃⌥→`。按 `⌃⌥⌫` 可还原当前窗口的位置和大小。

## 在访达里新建文件

从「偏好设置 → 访达菜单」启用扩展。在文件夹空白处点右键，选择「新建文件」，即可创建 Markdown、Word 或 Excel 文件。常用的周报、会议记录也可以[添加为自定义模板](tools/mac-toolbox/README.md#右键菜单)。

## 从源码构建

在装有 Swift 6 工具链的 Mac 上运行以下命令。

```bash
git clone https://github.com/wymanlee01/xTools.git
cd xTools/tools/mac-toolbox
./scripts/test.sh
./scripts/bundle.sh
open dist/xTools.app
```

[构建与签名](tools/mac-toolbox/README.md#构建与运行) · [模块设计](docs/mac-toolbox-design.md) · [发布流程](.github/workflows/release.yml) · [反馈问题](https://github.com/wymanlee01/xTools/issues)
