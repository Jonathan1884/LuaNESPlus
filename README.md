# LuaNESPlus

LuaNESPlus is a Lua-based NES emulator with a standalone Windows frontend in
development. The target desktop runtime is **32-bit LuaJIT 2.1 + SDL3**.
The same x86 package is intended to run on 32-bit Windows and on 64-bit Windows
through WoW64.

The emulator core remains Lua modules (CPU, PPU, APU, ROM/mappers, palette and
controller logic). The standalone UI is built with SDL3, SDL_ttf and SDL3_image through
LuaJIT FFI. LÖVE is no longer a runtime dependency of the standalone target.

## Current status

The SDL3 application has a Dolphin-inspired library table, keyboard/gamepad
input, and a separate game-output window. Right-clicking a library game opens
per-game Properties for automatic/manual titles, preset or custom 200×200 PNG
banners, and automatic/NTSC/PAL/Dendy timing. Right-clicking a controller
binding opens a separate visual expression editor with live 0–1 keyboard/mouse/gamepad meters
and NOT/AND/XOR/OR operators. Selecting a raw supported cartridge
and pressing Play (or double-clicking its library row) now constructs the NES
core, resets the CPU/PPU/mapper, advances one emulated frame per frontend tick,
and presents the PPU's 256x240 output through the selected SDL software/OpenGL
renderer. The current launch path supports raw iNES cartridges and NES 2.0 cartridges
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
alone is never treated as the game's identity. SDL's normalized Gamepad
mapping supports compatible USB/Bluetooth controllers; XInput/DirectInput are
not independent backends.

## Build for Windows

See [Windows x86 build and packaging](docs/WINDOWS_X86_BUILD.md) for the
compiler, LuaJIT build, DLL checklist, dependencies and packaging instructions.

The top-bar Open action uses the Windows native file picker for `.nes`, `.fds`, `.nez`, `.unf`, and `.unif` cartridge images. The Credits window renders Markdown formatting from `assets/CREDITS.MD` and displays `assets/banner.png` above its Close button (requires the matching x86 SDL3_image runtime).

The development entry point is:

    luajit.exe standalone.lua

A staged package is launched with run.bat.

## Emulator background

The project was originally based on LuaJIT and LÖVE. The emulator core is
still pure Lua/LuaJIT and keeps its LuaJIT FFI/bit dependencies. Do not replace
LuaJIT with stock Lua without first porting those parts.
