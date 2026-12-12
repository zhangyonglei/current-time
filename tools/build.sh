#!/usr/bin/env bash
# 构建 CurrentTime.app：每次编译自动递增版本号并写入编译时间。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/CurrentTime.app"
BUILD_FILE="$ROOT/.build-number"
GEN_HEADER="$ROOT/src/CTBuildInfo.h"

AUTHOR="Zhang Yonglei"
YEAR="$(date "+%Y")"

mkdir -p "$BUILD_DIR"

# 版本号：1.0.<每次编译自增的构建号>
BUILD_NUMBER=1
if [[ -f "$BUILD_FILE" ]]; then
    BUILD_NUMBER=$(( $(cat "$BUILD_FILE") + 1 ))
fi
printf '%s\n' "$BUILD_NUMBER" > "$BUILD_FILE"

VERSION="1.0.$BUILD_NUMBER"
BUILD_TIME="$(date "+%Y-%m-%d %H:%M:%S")"

cat > "$GEN_HEADER" <<EOF
// 由 tools/build.sh 自动生成，请勿手工修改。
#define CT_AUTHOR @"$AUTHOR"
#define CT_COPYRIGHT @"Copyright © $YEAR $AUTHOR"
#define CT_BUILD_TIME @"$BUILD_TIME"
#define CT_VERSION @"$VERSION"
EOF

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

ICON="$ROOT/assets/CurrentTime.icns"
if [[ ! -f "$ICON" ]]; then
    echo "error: 缺少 $ICON，请先运行 make icon" >&2
    exit 1
fi
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>CurrentTime</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.zhangyonglei.currenttime</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Current Time</string>
    <key>CFBundleDisplayName</key>
    <string>Current Time</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>11.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © $YEAR $AUTHOR</string>
</dict>
</plist>
EOF

printf 'APPL????' > "$APP/Contents/PkgInfo"

xcrun --sdk macosx clang \
    -fobjc-arc -Oz -flto -Wall -Wextra \
    -mmacosx-version-min=11.0 \
    -Wl,-dead_strip \
    -Wl,-no_function_starts \
    -x objective-c \
    "$ROOT/src/main.m" \
    "$ROOT/src/CTZones.m" \
    "$ROOT/src/CTClockView.m" \
    "$ROOT/src/CTGlowView.m" \
    "$ROOT/src/CTAboutView.m" \
    -framework Cocoa \
    -framework ServiceManagement \
    -o "$APP/Contents/MacOS/CurrentTime"

strip -x "$APP/Contents/MacOS/CurrentTime"
codesign --force --sign - --timestamp=none "$APP" >/dev/null 2>&1

SIZE="$(du -sh "$APP" | awk '{print $1}')"
BIN_SIZE="$(stat -f%z "$APP/Contents/MacOS/CurrentTime")"

echo "built  : $APP"
echo "version: v$VERSION"
echo "time   : $BUILD_TIME"
echo "bundle : $SIZE (binary $((BIN_SIZE / 1024)) KB)"
