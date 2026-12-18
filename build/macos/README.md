# macOS application builds

LuaNESPlus produces a native macOS `.app` bundle for each supported CPU
architecture. Builds are native: run Intel builds on an Intel Mac and Apple
Silicon builds on an arm64 Mac. This script does not cross-compile or create a
universal binary.

| Target | Required host | Bundle | Archive |
| --- | --- | --- | --- |
| Intel | x86_64 | `dist/LuaNESPlus-macOS-intel.app` | `dist/LuaNESPlus-macOS-intel.zip` |
| Apple Silicon | arm64 | `dist/LuaNESPlus-macOS-arm64.app` | `dist/LuaNESPlus-macOS-arm64.zip` |

## Requirements

- macOS 10.15 or later and Xcode Command Line Tools.
- LuaJIT 2.1 source checkout in `LUAJIT_SRC`.
- SDL3, SDL_ttf 3.x and SDL_image 3.x built as dynamic libraries for the
  selected architecture. Set `SDL3_LIB_DIR` to the directory containing
  `libSDL3.dylib`, `libSDL3_ttf.dylib` and `libSDL3_image.dylib`.
- `make`, `cc`, `file`, `otool`, `install_name_tool` and `ditto`.

Build SDL3 and its companion libraries for the target first. Then:

```sh
export LUAJIT_SRC="$HOME/src/luajit"
export SDL3_LIB_DIR="$HOME/opt/SDL3/lib"
bash build/macos/build-app.sh arm64
```

Use `intel` on an Intel Mac or `arm64` on Apple Silicon. The build creates
both an app bundle and a ZIP archive suitable for transferring the bundle.

The app bundle includes LuaJIT and all top-level dylibs in `SDL3_LIB_DIR`.
Build SDL3, SDL_ttf and SDL_image with their non-system dependencies either
statically linked or present in that same directory. Apple system frameworks
are provided by macOS. The launcher sets `DYLD_LIBRARY_PATH` to the bundled
Frameworks directory.

## Frontend behavior

Settings are stored under
`~/Library/Application Support/LuaNESPlus/settings.ini`. File and folder
pickers use the macOS AppleScript dialogs provided by `osascript`.

## Validation before release

Open the .app on a clean Mac of the matching architecture and verify first-run
setup, settings persistence, ROM scanning, file/folder dialogs, SDL video,
audio and gamepad initialization, and launching/shutting down a ROM. This
script checks the architecture of staged executables and dylibs, but it does
not notarize or code-sign the application. Gatekeeper distribution may require
Developer ID signing and Apple notarization.
