#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ARCH_NAME="${1:-}"
if [[ -z "$ARCH_NAME" ]]; then
  echo "Usage: $0 {i386|amd64|armhf|arm64|ppc64el|riscv64}" >&2
  exit 2
fi

case "$ARCH_NAME" in
  i386)    HOST_ARCH=i686;    APPIMAGE_ARCH=i686;    ELF_CLASS='ELF32'; ELF_MATCH='Intel 80386' ;;
  amd64)   HOST_ARCH=x86_64;  APPIMAGE_ARCH=x86_64;  ELF_CLASS='ELF64'; ELF_MATCH='X86-64' ;;
  armhf)   HOST_ARCH=armv7l;  APPIMAGE_ARCH=armhf;   ELF_CLASS='ELF32'; ELF_MATCH='ARM' ;;
  arm64)   HOST_ARCH=aarch64; APPIMAGE_ARCH=aarch64; ELF_CLASS='ELF64'; ELF_MATCH='AArch64' ;;
  ppc64el) HOST_ARCH=ppc64le; APPIMAGE_ARCH=ppc64le; ELF_CLASS='ELF64'; ELF_MATCH='PowerPC64' ;;
  riscv64) HOST_ARCH=riscv64; APPIMAGE_ARCH=riscv64; ELF_CLASS='ELF64'; ELF_MATCH='RISC-V' ;;
  *) echo "Unsupported target: $ARCH_NAME" >&2; exit 2 ;;
esac

ACTUAL_ARCH="$(uname -m)"
if [[ "$ACTUAL_ARCH" != "$HOST_ARCH" ]]; then
  echo "This is a native build: target $ARCH_NAME requires a $HOST_ARCH Linux build host (found $ACTUAL_ARCH)." >&2
  echo "Use a native machine or a Linux VM/container running under QEMU user emulation for that architecture." >&2
  exit 2
fi

: "${LUAJIT_SRC:?Set LUAJIT_SRC to a LuaJIT source checkout}"
: "${SDL3_LIB_DIR:?Set SDL3_LIB_DIR to the directory containing the SDL3 shared libraries}"
: "${LINUXDEPLOY:?Set LINUXDEPLOY to a native linuxdeploy executable}"
: "${APPIMAGETOOL:?Set APPIMAGETOOL to a native appimagetool executable}"

for tool in make gcc file readelf; do
  command -v "$tool" >/dev/null || { echo "Missing build tool: $tool" >&2; exit 1; }
done
[[ -f "$LUAJIT_SRC/src/luajit.c" ]] || { echo "LUAJIT_SRC is not a LuaJIT source tree." >&2; exit 1; }
[[ -x "$LINUXDEPLOY" ]] || { echo "LINUXDEPLOY is not executable: $LINUXDEPLOY" >&2; exit 1; }
[[ -x "$APPIMAGETOOL" ]] || { echo "APPIMAGETOOL is not executable: $APPIMAGETOOL" >&2; exit 1; }

# Upstream LuaJIT 2.1 does not currently list PPC64 or RISC-V as supported
# JIT backends. Use the OpenResty LuaJIT fork for those two targets.
if [[ "$ARCH_NAME" == "ppc64el" || "$ARCH_NAME" == "riscv64" ]]; then
  REMOTE="$(git -C "$LUAJIT_SRC" remote get-url origin 2>/dev/null || true)"
  if [[ "$REMOTE" != *"openresty/luajit2"* && "${LUAJIT_ALLOW_UNVERIFIED_FORK:-0}" != "1" ]]; then
    echo "For $ARCH_NAME, use the OpenResty LuaJIT fork (https://github.com/openresty/luajit2)." >&2
    echo "Set LUAJIT_ALLOW_UNVERIFIED_FORK=1 only if your custom source has the required backend." >&2
    exit 1
  fi
fi

for lib in libSDL3.so libSDL3_ttf.so libSDL3_image.so; do
  [[ -e "$SDL3_LIB_DIR/$lib" ]] || { echo "Missing $SDL3_LIB_DIR/$lib (install/build SDL3, SDL_ttf 3 and SDL_image 3 for $ARCH_NAME)." >&2; exit 1; }
  LIB_DESC="$(file -b "$SDL3_LIB_DIR/$lib")"
  LIB_HEADER="$(readelf -h "$SDL3_LIB_DIR/$lib")"
  if ! grep -q "$ELF_CLASS" <<<"$LIB_HEADER" || ! grep -Eiq "$ELF_MATCH" <<<"$LIB_DESC"; then
    echo "$SDL3_LIB_DIR/$lib has the wrong architecture: $LIB_DESC" >&2
    exit 1
  fi
done

JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
APPDIR="$ROOT/build/linux/AppDir"
OUTDIR="$ROOT/dist"
mkdir -p "$OUTDIR"
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/lib" "$APPDIR/usr/share/applications" "$APPDIR/usr/share/icons/hicolor/256x256/apps" "$APPDIR/usr/share/luanesplus"

echo "==> Building LuaJIT for $ARCH_NAME"
make -C "$LUAJIT_SRC" clean
make -C "$LUAJIT_SRC" -j"$JOBS" PREFIX=/usr
make -C "$LUAJIT_SRC" install DESTDIR="$APPDIR" PREFIX=/usr

echo "==> Staging LuaNESPlus"
cp -a "$ROOT"/*.lua "$APPDIR/usr/share/luanesplus/"
cp -a "$ROOT/app" "$ROOT/libs" "$ROOT/assets" "$APPDIR/usr/share/luanesplus/"
cp "$ROOT/LICENSE" "$APPDIR/usr/share/luanesplus/"
cp "$ROOT/assets/app.png" "$APPDIR/usr/share/icons/hicolor/256x256/apps/luanesplus.png"

echo "==> Bundling SDL3 runtime libraries"
for lib in libSDL3.so libSDL3_ttf.so libSDL3_image.so; do
  "$LINUXDEPLOY" --appdir "$APPDIR" --library "$(readlink -f "$SDL3_LIB_DIR/$lib")"
done
"$LINUXDEPLOY" --appdir "$APPDIR" --executable "$APPDIR/usr/bin/luajit"

cat > "$APPDIR/usr/share/applications/luanesplus.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=LuaNESPlus
Comment=Lua-based Nintendo Entertainment System emulator
Exec=AppRun
Icon=luanesplus
Categories=Game;Emulator;
Terminal=false
DESKTOP

cp "$ROOT/build/linux/AppRun" "$APPDIR/AppRun"
chmod +x "$APPDIR/AppRun"

# Check the LuaJIT executable before wrapping it in an AppImage runtime.
BIN_DESC="$(file -b "$APPDIR/usr/bin/luajit")"
ELF_HEADER="$(readelf -h "$APPDIR/usr/bin/luajit")"
if ! grep -q "$ELF_CLASS" <<<"$ELF_HEADER" || ! grep -Eiq "$ELF_MATCH" <<<"$BIN_DESC"; then
  echo "LuaJIT executable has the wrong architecture: $BIN_DESC" >&2
  echo "$ELF_HEADER" >&2
  exit 1
fi

OUTPUT="$OUTDIR/LuaNESPlus-$ARCH_NAME.AppImage"
export ARCH="$APPIMAGE_ARCH"
if [[ -n "${APPIMAGETOOL_RUNTIME_FILE:-}" ]]; then
  [[ -f "$APPIMAGETOOL_RUNTIME_FILE" ]] || { echo "APPIMAGETOOL_RUNTIME_FILE does not exist." >&2; exit 1; }
  export APPIMAGETOOL_RUNTIME_FILE
fi
"$APPIMAGETOOL" "$APPDIR" "$OUTPUT"
chmod +x "$OUTPUT"
echo "Created $OUTPUT"
