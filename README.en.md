<h1 align="center">xTools</h1>

<p align="center">
  Capture screenshots, pin references and search clipboard history from the Mac menu bar.<br>
  Read text and QR codes, record your screen, tile windows and add actions to Finder.
</p>

<p align="center">
  <a href="https://github.com/wymanlee01/xTools/releases/latest"><strong>Download for Mac</strong></a> ·
  <a href="#installation">Installation</a> ·
  <a href="tools/mac-toolbox/README.md#当前功能">User guide (Chinese)</a> ·
  <a href="https://wymanlee01.github.io/xTools/en/">Website</a> ·
  <a href="README.md">简体中文</a>
</p>

## Default shortcuts

| Key | Tool | What to do next |
| :---: | --- | --- |
| <kbd>F5</kbd> | Screenshot | Select an area and annotate it. Press Return to copy, Space to save and copy, `T` to pin or `O` to read text. |
| <kbd>F6</kbd> | Pin | Float the text or image you just copied above other windows. Shift-F6 hides or shows all pins. |
| <kbd>F7</kbd> | Clipboard history | Type to search, then use the arrow keys to select an item. Return pastes it. Shift-Return pastes plain text. |
| <kbd>F8</kbd> | Text and QR codes | Select a region and press Return. If it contains a QR code, xTools reads that first. |
| <kbd>F9</kbd> | Screen recording | Select a region and press Return to start. Shift-F9 pauses or resumes. Press F9 again to stop. |

Hold `fn` if the function keys trigger system actions. To change a shortcut, open Preferences (偏好设置) from the menu bar and select the tool.

## Installation

Requires **a Mac with Apple silicon running macOS 14 or later**. The app interface is in Chinese.

1. Download `xTools-<version>.dmg` under **Assets** on the [latest release](https://github.com/wymanlee01/xTools/releases/latest) page. The ZIP is for in-app updates.
2. Open the DMG, drag xTools to Applications and launch it from there. Look for its icon in the menu bar. It has no Dock icon.
3. Choose **检查权限…** from the xTools menu. Screen Recording enables screenshots, text recognition and recording. Accessibility enables automatic pasting and window tiling. You can also copy a selected item with Command-C and paste it manually with Command-V.

> xTools is self-signed and has not been notarized by Apple. If macOS blocks the first launch, verify that you downloaded the app from this repository before choosing **Open Anyway** in System Settings → Privacy & Security.

Open **偏好设置 → 通用** (Preferences → General) to check for updates, show or hide the menu bar icon, or change the launch-at-login setting. **Starting with v0.2.5, launch at login is on by default.** The first time you open xTools after upgrading from an earlier version, it tries to enable this setting once. If you turn it off afterward, xTools remembers your choice.

## Recover something you copied earlier

<img align="right" src="docs/images/clipboard.png" width="236" alt="Clipboard history showing a favorite, a color swatch, a code snippet and a link">

Copied a link just after copying a snippet of code? Press F7 in your editor, type a few characters from the snippet, select it and press Return to paste at the cursor.

- **Preview** an item with Space when the search field is empty.
- **Favorite** an item with Command-P to find it again in 收藏.
- **Paste by position** with Command-1 through Command-9.
- **Keep the panel open** with the pin in the upper left. Drag the lower-right corner to resize it.

History stays on your Mac. By default, xTools keeps up to **300** items for **30 days**. Favorites are exempt from both limits. Use the gear in the upper right to change these limits, exclude apps or clear history while keeping favorites.

<br clear="right">

## Keep a reference in view

Press F5 and hover over a dialog or card. Scroll to switch between the card and its enclosing window, then click to select. Press `T` to pin the selection in place and switch back to your editor. Scroll to zoom, Option-scroll to adjust opacity or double-click to close.

To work in both windows, select the reference window and press Control-Option-Left. Select your editor and press Control-Option-Right. Control-Option-Delete restores the active window to its previous size and position.

## Create files in Finder

Enable the extension through **偏好设置 → 访达菜单**. Right-click an empty area in a folder and choose **新建文件** to create a Markdown, Word or Excel file. You can also [add your own templates](tools/mac-toolbox/README.md#右键菜单) for reports and meeting notes.

## Build from source

Run these commands on a Mac with the Swift 6 toolchain.

```bash
git clone https://github.com/wymanlee01/xTools.git
cd xTools/tools/mac-toolbox
./scripts/test.sh
./scripts/bundle.sh
open dist/xTools.app
```

[Build and signing guide (Chinese)](tools/mac-toolbox/README.md#构建与运行) · [Architecture (Chinese)](docs/mac-toolbox-design.md) · [Release workflow](.github/workflows/release.yml) · [Report an issue](https://github.com/wymanlee01/xTools/issues)
