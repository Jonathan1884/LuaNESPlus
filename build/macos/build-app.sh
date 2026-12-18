#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TARGET="${1:-}"
if [[ -z "$TARGET" ]]; then
  echo "Usage: $0 {intel|arm64}" >&2
  exit 2
fi

case "$TARGET" in
  intel)  EXPECTED_ARCH=x86_64; OUTPUT_ARCH=intel ;;
  arm64)  EXPECTED_ARCH=arm64; OUTPUT_ARCH=arm64 ;;
  *) echo "Unsupported macOS target: $TARGET (use intel or arm64)." >&2; exit 2 ;;
esac

ACTUAL_ARCH="$(uname -m)"
if [[ "$ACTUAL_ARCH" != "$EXPECTED_ARCH" ]]; then
  echo "Native build required: $TARGET needs a $EXPECTED_ARCH Mac (found $ACTUAL_ARCH)." >&2
  echo "Build on matching hardware or a matching macOS VM. This script does not cross-compile." >&2
  exit 2
fi

: "${LUAJIT_SRC:?Set LUAJIT_SRC to a LuaJIT 2.1 source checkout}"
: "${SDL3_LIB_DIR:?Set SDL3_LIB_DIR to the directory containing SDL3 .dylib files}"
for tool in make cc file otool install_name_tool ditto; do
  command -v "$tool" >/dev/null || { echo "Missing macOS build tool: $tool" >&2; exit 1; }
done
[[ -f "$LUAJIT_SRC/src/luajit.c" ]] || { echo "LUAJIT_SRC is not a LuaJIT source tree." >&2; exit 1; }
for lib in libSDL3.dylib libSDL3_ttf.dylib libSDL3_image.dylib; do
  [[ -f "$SDL3_LIB_DIR/$lib" ]] || { echo "Missing $SDL3_LIB_DIR/$lib" >&2; exit 1; }
  DESC="$(file -L -b "$SDL3_LIB_DIR/$lib")"
  if ! grep -Eiq "$EXPECTED_ARCH" <<<"$DESC"; then
    echo "$SDL3_LIB_DIR/$lib does not appear to target $EXPECTED_ARCH: $DESC" >&2
    exit 1
  fi
done

JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"
MIN_MACOS_VERSION=10.15
if [[ "$TARGET" == "arm64" ]]; then MIN_MACOS_VERSION=11.0; fi
rm -rf "$ROOT/build/macos/luajit-stage"
APP="$ROOT/dist/LuaNESPlus-macOS-$OUTPUT_ARCH.app"
CONTENTS="$APP/Contents"
RESOURCES="$CONTENTS/Resources"
FRAMEWORKS="$CONTENTS/Frameworks"
mkdir -p "$ROOT/dist"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$RESOURCES/LuaNESPlus" "$FRAMEWORKS"

echo "==> Building LuaJIT for macOS $TARGET"
make -C "$LUAJIT_SRC" clean
make -C "$LUAJIT_SRC" -j"$JOBS" HOST_CC=cc
make -C "$LUAJIT_SRC" install DESTDIR="$ROOT/build/macos/luajit-stage" PREFIX=/usr/local

LUAJIT_STAGE="$ROOT/build/macos/luajit-stage"
[[ -x "$LUAJIT_STAGE/usr/local/bin/luajit" ]] || { echo "LuaJIT install did not produce usr/local/bin/luajit." >&2; exit 1; }
cp "$LUAJIT_STAGE/usr/local/bin/luajit" "$CONTENTS/MacOS/luajit"
if [[ -d "$LUAJIT_STAGE/usr/local/lib" ]]; then
  find "$LUAJIT_STAGE/usr/local/lib" -maxdepth 1 -name '*.dylib*' -exec cp -a {} "$FRAMEWORKS/" \;
fi

echo "==> Staging LuaNESPlus resources"
cp -a "$ROOT"/*.lua "$RESOURCES/LuaNESPlus/"
cp -a "$ROOT/app" "$ROOT/libs" "$ROOT/assets" "$RESOURCES/LuaNESPlus/"
cp "$ROOT/LICENSE" "$RESOURCES/LuaNESPlus/"

echo "==> Bundling SDL3 libraries"
find "$SDL3_LIB_DIR" -maxdepth 1 -name '*.dylib*' -exec cp -a {} "$FRAMEWORKS/" \;
for lib in "$FRAMEWORKS"/*.dylib; do
  [[ -e "$lib" ]] || continue
  install_name_tool -id "@rpath/$(basename "$lib")" "$lib" 2>/dev/null || true
done

cat > "$CONTENTS/MacOS/LuaNESPlus" <<'LAUNCHER'
#!/bin/bash
HERE="$(cd "$(dirname "$0")" && pwd)"
CONTENTS="$(cd "$HERE/.." && pwd)"
export DYLD_LIBRARY_PATH="$CONTENTS/Frameworks${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"
cd "$CONTENTS/Resources/LuaNESPlus"
exec "$HERE/luajit" standalone.lua "$@"
LAUNCHER
chmod +x "$CONTENTS/MacOS/LuaNESPlus" "$CONTENTS/MacOS/luajit"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>LuaNESPlus</string>
  <key>CFBundleDisplayName</key><string>LuaNESPlus</string>
  <key>CFBundleIdentifier</key><string>org.luanesplus.emulator</string>
  <key>CFBundleVersion</key><string>0.1.2</string>
  <key>CFBundleShortVersionString</key><string>0.1.2</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>LuaNESPlus</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS_VERSION</string>
</dict>
</plist>
PLIST

# Confirm all staged native code matches the selected architecture.
for binary in "$CONTENTS/MacOS/luajit" "$FRAMEWORKS"/*.dylib; do
  [[ -e "$binary" ]] || continue
  DESC="$(file -L -b "$binary")"
  if ! grep -Eiq "$EXPECTED_ARCH" <<<"$DESC"; then
    echo "Wrong architecture in app bundle: $binary ($DESC)" >&2
    exit 1
  fi
done

ARCHIVE="$ROOT/dist/LuaNESPlus-macOS-$OUTPUT_ARCH.zip"
rm -f "$ARCHIVE"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ARCHIVE"
echo "Created $APP"
echo "Created $ARCHIVE"
