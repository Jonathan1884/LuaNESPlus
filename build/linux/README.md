# Linux AppImage builds

LuaNESPlus Linux builds are native per-architecture builds. The script refuses
to package a binary built for a different host architecture. Run it on the
target architecture directly, or inside a matching Linux VM/container under
QEMU user emulation. Do not merely rename an x86_64 AppImage to another arch.

Supported output names:

| Requested target | Linux machine | AppImage ARCH | Output |
| --- | --- | --- | --- |
| i386 | i686 | i686 | `dist/LuaNESPlus-i386.AppImage` |
| amd64 | x86_64 | x86_64 | `dist/LuaNESPlus-amd64.AppImage` |
| armhf | armv7l | armhf | `dist/LuaNESPlus-armhf.AppImage` |
| arm64 | aarch64 | aarch64 | `dist/LuaNESPlus-arm64.AppImage` |
| ppc64el | ppc64le | ppc64le | `dist/LuaNESPlus-ppc64el.AppImage` |
| riscv64 | riscv64 | riscv64 | `dist/LuaNESPlus-riscv64.AppImage` |

## Requirements

- A Linux system matching the requested architecture.
- GCC, GNU Make, Git, `file`, `readelf`, and standard build tools.
- A LuaJIT source checkout in `LUAJIT_SRC`.
- SDL3, SDL_ttf 3.x and SDL_image 3.x shared libraries built for the same
  architecture, with their development symlinks in `SDL3_LIB_DIR`.
- A `linuxdeploy` executable built for the host architecture.
- An `appimagetool` executable built for the host architecture.
- A matching type-2 AppImage runtime. If the selected appimagetool does not
  provide the right runtime automatically, set `APPIMAGETOOL_RUNTIME_FILE`
  to a type-2 runtime compiled for that exact architecture.

AppImage is a packaging format, not a cross-compilation system. The application
binary, libraries, appimagetool and embedded AppImage runtime must all match
the target architecture. AppImage's official appimagetool build instructions
document x86 and ARM builds; for PPC64LE and RISC-V, build the tooling/runtime
natively for the target and provide the runtime explicitly if necessary.

## LuaJIT architecture note

The upstream LuaJIT 2.1 architecture table currently lists x86, x64, ARM,
ARM64 and PPC32, but does not list PPC64 or RISC-V as supported JIT backends.
For the requested PPC64EL and RISC-V64 builds, the script therefore requires
the OpenResty LuaJIT fork by default. Its backend and runtime must be verified
on real hardware before release. Do not silently substitute stock LuaJIT and
claim those targets are supported.

## Build

Install/build SDL3, SDL_ttf and SDL_image for the target first. Then:

```sh
export LUAJIT_SRC="$HOME/src/luajit"
export SDL3_LIB_DIR="/usr/lib/$(gcc -print-multiarch)"
export LINUXDEPLOY="$HOME/bin/linuxdeploy"
export APPIMAGETOOL="$HOME/bin/appimagetool"

chmod +x "$LINUXDEPLOY" "$APPIMAGETOOL"
bash build/linux/build-appimage.sh amd64
```

Use the matching target name from the table. The script builds LuaJIT, stages
the Lua source/assets, asks linuxdeploy to bundle the SDL libraries and their
dependencies, checks the LuaJIT ELF architecture, and creates the AppImage.

For PPC64EL and RISC-V64, clone the OpenResty fork and point `LUAJIT_SRC`
there. If you maintain a different LuaJIT port with those backends, set
`LUAJIT_ALLOW_UNVERIFIED_FORK=1` after verifying it yourself.

## Linux frontend behavior

Settings are stored in `$XDG_CONFIG_HOME/LuaNESPlus/settings.ini`, falling
back to `$HOME/.config/LuaNESPlus/settings.ini`. The Linux file and folder
pickers use Zenity or KDialog; install either desktop utility to use those
buttons. ROM scanning and file I/O use the POSIX filesystem adapter.

## Release validation

Build and run each artifact on its matching architecture. Verify:
- `file LuaNESPlus-*.AppImage` reports the correct ELF machine.
- First-run setup, settings persistence and ROM scanning work.
- Zenity/KDialog file and folder selection work.
- SDL3 video, audio and gamepad initialization work with the target's drivers.
- A ROM launches, runs, and shuts down cleanly.

Do not mark PPC64EL or RISC-V64 as production-ready until the LuaJIT fork,
SDL stack, linuxdeploy, appimagetool and type-2 runtime have all been tested
on that hardware.
