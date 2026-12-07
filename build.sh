#!/bin/bash
# 编译 + 打包 + ad-hoc 签名。不依赖 Xcode 工程，也不需要开发者账号。
#
# 两条刻意的设计：
# 1) 先编译、后替换。swiftc 跑完之前不动 build/PowerWatch.app，
#    这样编译期间旧版仍在菜单栏运行，可以直接观察编译带来的负载上涨。
# 2) 就地替换二进制，而不是删掉整个 .app。删掉再建会让系统登录项记录
#    指向一个已经不存在的 bundle，系统设置里留下清不掉的孤儿条目。
set -eu

cd "$(dirname "$0")"
NAME="PowerWatch"
STAGE="build/.staging"
APP="build/${NAME}.app"

rm -rf "$STAGE"
mkdir -p "$STAGE/${NAME}.app/Contents/MacOS"
trap 'rm -rf "$STAGE"' EXIT      # 编译失败时也清掉暂存目录，不留半成品

swiftc -O -swift-version 5 \
  -target arm64-apple-macos13.0 \
  -framework AppKit -framework IOKit -framework SwiftUI -framework ServiceManagement \
  Sources/*.swift \
  -o "$STAGE/${NAME}.app/Contents/MacOS/${NAME}"

if [ ! -d "$APP" ]; then
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
fi
mkdir -p "$APP/Contents/Resources"

rm -f "$APP/Contents/MacOS/${NAME}"
cp "$STAGE/${NAME}.app/Contents/MacOS/${NAME}" "$APP/Contents/MacOS/${NAME}"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/LICENSE"

# 签名失败不再被吞掉：吞掉会让"系统设置里登录项异常"变成一个查不到根因的谜。
if ! codesign --force --sign - "$APP" 2>&1; then
  echo "错误：ad-hoc 签名失败，产物不可用" >&2
  exit 1
fi

echo "已生成 $APP"
