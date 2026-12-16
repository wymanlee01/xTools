# xTools · A native macOS menu bar toolbox

[简体中文](README.md) · [Website](https://wymanlee01.github.io/xTools/en/) · [Download for Mac](https://github.com/wymanlee01/xTools/releases/latest) · [Report an issue](https://github.com/wymanlee01/xTools/issues)

Capture and annotate screenshots, pin a reference above your editor, or search clipboard history without leaving the keyboard. xTools also reads on-screen text and QR codes, records part of your screen, tiles windows and adds shortcuts to Finder.

<p align="center">
  <img src="docs/images/clipboard.png" width="34%" alt="Clipboard history with a favorite, a color, a code snippet and a link">
  <img src="docs/images/settings.png" width="59%" alt="Clipboard preferences for shortcuts, history limits and excluded apps">
</p>

## Default shortcuts

| Key | Tool | How to use it |
| --- | --- | --- |
| F5 | Screenshot | Hover over a panel or card, scroll to switch between it and its window, then click to select. You can also drag to select an area. Annotate it, then press Return to copy, Space to save or T to pin. |
| F6 | Pin | Float clipboard text or an image above other windows. Scroll to zoom, Option-scroll to change opacity or press Shift-F6 to toggle all pins. |
| F7 | Clipboard history | Search, use the arrow keys and press Return to paste. Shift-Return pastes plain text. |
| F8 | OCR | Select text in an image or video and press Return. QR codes take priority when present. |
| F9 | Screen recording | Select a region and confirm. Shift-F9 pauses or resumes. F9 stops recording. |

Hold **fn** if your function keys control brightness or volume. Change shortcuts in the menu bar preferences.

## Installation

Requires **Apple silicon and macOS 14 or later**. The screenshots show the Chinese interface.

1. Open the [latest release](https://github.com/wymanlee01/xTools/releases/latest) and download the DMG under **Assets**. The ZIP is for in-app updates.
2. Open the DMG and drag xTools to Applications. The app is self-signed and has not been notarized by Apple. If macOS blocks it, verify the download source before choosing **Open Anyway** in System Settings → Privacy & Security.
3. Launch xTools and choose 检查权限 from the menu bar. Screen Recording enables screenshots, OCR and recording. Accessibility enables automatic pasting and window tiling. You can still paste manually with Command-V.

Check for updates under Preferences → General (偏好设置 → 通用).

## Everyday workflows

### Compare two windows

Press F5, select a reference and press T. It stays visible while you edit. Double-click to dismiss it. To tile two windows instead, select each window and use Control-Option-Left or Control-Option-Right. Control-Option-Delete restores the previous frame.

### Manage clipboard history

Press F7 to filter by text, images, files or favorites. With the search field empty, press Space to preview. Command-P adds a favorite and Command-1 through Command-9 paste a numbered item.

History lives in `~/Library/Application Support/xTools/clipboard/`. By default, xTools keeps up to 300 non-favorite items for 30 days. Favorites are exempt from automatic cleanup. You can exclude apps and turn off image or file history independently.

### Create files in Finder

Enable the xTools Finder extension in System Settings. Right-click to create Markdown, Word or Excel files, copy paths, move files to frequent destinations or open a folder in a terminal or editor. Put custom templates in `~/Library/Application Support/xTools/finder-templates/`.

## Build from source

Use a Mac with the Swift 6 toolchain. xTools uses AppKit and Swift Package Manager.

```bash
git clone https://github.com/wymanlee01/xTools.git
cd xTools/tools/mac-toolbox
./scripts/test.sh
./scripts/bundle.sh
open dist/xTools.app
```

[Detailed guide (Chinese)](tools/mac-toolbox/README.md) · [Architecture (Chinese)](docs/mac-toolbox-design.md) · [Release workflow](.github/workflows/release.yml)
