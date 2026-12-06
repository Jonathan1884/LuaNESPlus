# LuaNESPlus

LuaNESPlus is a Lua-based NES emulator with a standalone Windows frontend in
development. The target desktop runtime is **32-bit LuaJIT 2.1 + SDL3**.
The same x86 package is intended to run on 32-bit Windows and on 64-bit Windows
through WoW64.

The emulator core remains Lua modules (CPU, PPU, APU, ROM/mappers, palette and
controller logic). The standalone UI is built with SDL3 and SDL_ttf through
LuaJIT FFI. LÖVE is no longer a runtime dependency of the standalone target.

## Current status

The SDL3 application has a Dolphin-inspired library table, keyboard/gamepad
input, and a separate game-output window. Selecting a raw supported cartridge
and pressing Play (or double-clicking its library row) now constructs the NES
core, resets the CPU/PPU/mapper, advances one emulated frame per frontend tick,
and presents the PPU's 256x240 output through the selected SDL software/OpenGL
renderer. The current launch path supports raw iNES cartridges and NES 2.0 cartridges
using implemented mappers and NTSC-compatible timing. NES 2.0 extended mapper
IDs and ROM/RAM size fields are parsed; unsupported submappers, unsupported
mapper IDs, PAL/Dendy timing, archive members, audio output and full
compatibility validation remain future work. Canonical game titles require a user-supplied CRC32 DAT in
assets/dat/nes-roms.dat; a filename alone is never treated as the game's
identity. SDL's normalized Gamepad mapping supports compatible USB/Bluetooth
controllers; XInput/DirectInput are not independent backends.

## Build for Windows

See [Windows x86 build and packaging](docs/WINDOWS_X86_BUILD.md) for the
compiler, LuaJIT build, DLL checklist, dependencies and packaging instructions.

The development entry point is:

    luajit.exe standalone.lua

A staged package is launched with run.bat.

## Emulator background

The project was originally based on LuaJIT and LÖVE. The emulator core is
still pure Lua/LuaJIT and keeps its LuaJIT FFI/bit dependencies. Do not replace
LuaJIT with stock Lua without first porting those parts.
