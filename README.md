# LuaNESPlus

LuaNESPlus is a Lua-based NES emulator with standalone Windows and Linux frontends. Windows packages are available for **x86 and x64**; Linux AppImages are built separately for **i386, amd64, armhf, arm64, ppc64el and riscv64**. Every native executable and library must match its target architecture. Windows ARM64 is not a supported target.

The emulator core remains Lua modules (CPU, PPU, APU, ROM/mappers, palette and
controller logic). The standalone UI is built with SDL3, SDL_ttf and SDL3_image
through LuaJIT FFI. LÖVE is no longer a runtime dependency of the standalone target.

## Current status

The SDL3 application has a Dolphin-inspired library table, keyboard/gamepad
input, and a separate game-output window. Right-clicking a library game opens
per-game Properties for automatic/manual titles, preset or custom 200×200 PNG
banners, and automatic/NTSC/PAL/Dendy timing. Right-clicking a controller
binding opens a separate visual expression editor with live 0–1 keyboard/mouse/gamepad meters
and NOT/AND/XOR/OR operators. Selecting a raw supported cartridge
and pressing Play (or double-clicking its library row) now constructs the NES
core, resets the CPU/PPU/mapper, advances one emulated frame per frontend tick,
and presents the PPU's 256x240 output through the selected SDL software,
Vulkan, or OpenGL renderer. The current launch path supports raw iNES cartridges and NES 2.0 cartridges
using implemented mappers. NTSC, PAL and Dendy timing profiles are selected
from the cartridge header before CPU/APU/PPU construction; NES 2.0 multi-region
images default to NTSC unless the caller supplies `opts.region = "PAL"`,
`opts.region = "NTSC"` or `opts.region = "Dendy"`. Timing is represented with
rational master-clock profiles rather than rounded nominal CPU frequencies:

| Timing | Master clock | CPU clock | PPU dot clock | Frame rate |
| --- | ---: | ---: | ---: | ---: |
| NTSC | 21,477,272.7272727 Hz | 1,789,772.7272727 Hz | 5,369,318.1818182 Hz | 60.0988139 Hz |
| PAL | 26,601,712.5 Hz | 1,662,607.03125 Hz | 5,320,342.5 Hz | 50.0069789 Hz |
| Dendy | 26,601,712.5 Hz | 1,773,447.5 Hz | 5,320,342.5 Hz | 50.0069789 Hz |

The discrete CPU/PPU divider ratios remain integer hardware clock counts.
The APU sample scheduler retains the master-clock fractions (NTSC /11, PAL
and Dendy /16) instead of confusing the master-clock denominator with the CPU
divider. PAL uses its 312-scanline frame timing and PAL APU tables. Dendy uses
312 scanlines with 51 post-render scanlines and a 20-scanline vblank, plus
NTSC-like APU frame-counter/noise/DMC periods. Unsupported mapper/submapper
variants, archive members, audio output and full compatibility validation
remain future work. Canonical game
titles require a user-supplied CRC32 DAT in assets/dat/nes-roms.dat; a filename
alone is never treated as the game's identity.

## Controller input

The controller selector routes input to one selected adapter:
- **SDL Gamepad** uses SDL's standardized Gamepad API.
- **XInput** calls the Windows XInput API directly (XInput 1.4, 1.3, or 9.1.0).
- **Keyboard + Mouse** disables controller polling.

SDL axis reads use the SDL `Sint16` return type and normalize centered sticks to -1..1 and triggers to 0..1; an untouched trigger maps to zero. The Vulkan and Direct3D 11 renderers use SDL3 renderer drivers and require an SDL3 build with the corresponding driver enabled; Vulkan also requires a working Vulkan loader/GPU driver. The Graphics settings page also exposes a numeric FPS ceiling (0 disables the cap); the effective rate never exceeds the NES region timing.

The separate mapping editor shows normalized analog values. In the Controller
configuration page, click a NES binding to begin capture: press a button, move
a stick, or squeeze a trigger. The first axis direction to cross **strictly
above 0.90** (or below -0.90) is captured; a competing value such as 0.89 is
ignored. Analog bindings remain continuous 0–1 inputs in the expression
evaluator. Run `luajit tests/test_input_capture.lua` to test threshold and
first-crossing behavior.

## Build for Windows

See [Windows x86 build and packaging](docs/WINDOWS_X86_BUILD.md) and
[Windows x64 build and packaging](docs/WINDOWS_X64_BUILD.md). The Windows
runtime uses matching SDL3 DLLs and the Windows-native file and folder pickers.

## Build for Linux

See [Linux AppImage builds](build/linux/README.md) for native builds targeting
i386, amd64, armhf, arm64, ppc64el and riscv64. Each artifact is built with a
matching LuaJIT runtime, SDL3 libraries and AppImage type-2 runtime. Linux
settings use XDG config paths; Zenity or KDialog provides native file pickers.

The development entry point is `luajit standalone.lua` from the repository
root.

## Emulator background

The project was originally based on LuaJIT and LÖVE. The emulator core is
still pure Lua/LuaJIT and keeps its LuaJIT FFI/bit dependencies. Do not replace
LuaJIT with stock Lua without first porting those parts.
