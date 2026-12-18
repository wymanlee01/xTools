#!/bin/zsh
# 生成发布用的两个安装包：
#   dist/xTools-<版本>.dmg  给人下载安装：打开后把 xTools 拖进“应用程序”
#   dist/xTools-<版本>.zip  给旧版本的“检查更新”下载替换
# 步骤：1. 改 VERSION 里的版本号  2. 运行本脚本  3. 按最后打印的提示建 tag、上传（推 tag 时 Actions 会自动做）
# App 和访达扩展使用 “xTools Dev” 签名，自动更新会校验证书是否一致
set -euo pipefail

cd "$(dirname "$0")/.."
if ! security find-identity -p codesigning | grep -q '"xTools Dev"'; then
    echo "钥匙串里没有 “xTools Dev” 证书，发布包必须用它签名" >&2
    exit 1
fi

VERSION=$(tr -d '[:space:]' < VERSION)
SIGN_IDENTITY="xTools Dev" ./scripts/bundle.sh
codesign --verify --strict dist/xTools.app

ZIP="dist/xTools-$VERSION.zip"
rm -f "$ZIP"
# ditto 打包能保留签名和扩展属性
ditto -c -k --keepParent dist/xTools.app "$ZIP"

# DMG 仅封装已签名的 App 和应用程序目录快捷方式，避免自签名镜像触发额外的打开确认
DMG="dist/xTools-$VERSION.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto dist/xTools.app "$STAGE/xTools.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "xTools $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"

echo
echo "已生成 $DMG 和 $ZIP"
echo "发布：在 GitHub 仓库的 Releases 里新建 tag v$VERSION 的正式版（不要勾预发布），把这两个文件作为附件上传，说明里写更新内容"
