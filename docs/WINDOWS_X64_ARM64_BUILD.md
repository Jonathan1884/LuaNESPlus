# Windows x64 and ARM64 builds

LuaNESPlus can be built as three separate native Windows packages:

| Package | MSVC target | Runtime folder | Output folder |
| --- | --- | --- | --- |
| x86 | x86 | `vendor\win32` | `dist\LuaNESPlus-win32` |
| x64 | x64 | `vendor\win64` | `dist\LuaNESPlus-win64` |
| ARM64 | ARM64 | `vendor\arm64` | `dist\LuaNESPlus-arm64` |

The existing x86 scripts and `vendor\win32` runtime are not modified by the
new targets. Never copy an x86 DLL into an x64 or ARM64 package. The launcher,
LuaJIT DLL, SDL3 DLLs and every transitive native dependency must use the same
PE machine architecture.

## Prerequisites

Install Visual Studio 2022 or newer Build Tools with:

- Desktop development with C++.
- Windows 10/11 SDK.
- MSVC x64 tools.
- MSVC ARM64 build tools and ARM64 libraries for the selected Windows SDK.
- Windows Resource Compiler (`rc.exe`) if embedding `assets\app.ico`.
- PowerShell 5.1 or later and Git.

Use a current LuaJIT 2.1 source checkout. LuaJIT's official Windows build
instructions support MSVC x64 and ARM64 targets. The x64-to-ARM64 cross
environment is also supported by Visual Studio. See the
[LuaJIT installation instructions](https://luajit.org/install.html) and
[architecture status](https://luajit.org/status.html).

SDL3, SDL_ttf 3.x and SDL_image 3.x must be built or obtained separately for
each target architecture. Keep the matching release versions together. Copy
the required runtime DLLs and any non-Windows transitive DLL dependencies into
the corresponding `vendor\win64` or `vendor\arm64` directory. Use
`dumpbin /dependents` to inspect the selected SDL builds. Do not copy Windows
system DLLs into the package.

The package scripts require these files in each architecture's vendor folder:

- `LuaNESPlus.exe`
- `luajit.exe`
- `lua51.dll`
- `SDL3.dll`
- `SDL3_ttf.dll`
- `SDL3_image.dll`
- LuaJIT's `jit\` support scripts, including `jit\vmdef.lua`

Add any additional DLLs required by your exact SDL builds to the same folder.

## Build Windows x64

Open **x64 Native Tools Command Prompt for Visual Studio**. From the
repository root:

    set LUAJIT_SRC=C:\src\LuaJIT
    build\windows-x64\build-luajit.bat
    build\windows-x64\build-launcher.bat

Stage the matching x64 SDL3, SDL_ttf and SDL_image DLLs in
`vendor\win64`, along with their required transitive dependencies.

Then package from the repository root:

    powershell -NoProfile -ExecutionPolicy Bypass -File build\windows-x64\package.ps1

The result is `dist\LuaNESPlus-win64`.

## Build Windows ARM64

Install the Visual Studio ARM64 C++ tools and open **ARM64 Native Tools
Command Prompt for Visual Studio**. From the repository root:

    set LUAJIT_SRC=C:\src\LuaJIT
    build\windows-arm64\build-luajit.bat
    build\windows-arm64\build-launcher.bat

If building from an x64 machine with the cross compiler, initialize the
Visual Studio x64-to-ARM64 environment (for example, with
`vcvarsall.bat x64_arm64`) before running the scripts. The active compiler
environment must report ARM64 as its target.

Stage ARM64 builds of SDL3, SDL_ttf and SDL_image plus their required runtime
dependencies in `vendor\arm64`. Then run:

    powershell -NoProfile -ExecutionPolicy Bypass -File build\windows-arm64\package.ps1

The result is `dist\LuaNESPlus-arm64`.

This target is native Windows ARM64, not ARM64EC. All FFI/native libraries
loaded into the process must use the standard ARM64 ABI. An x64 DLL cannot be
loaded into this native ARM64 process.

## Architecture validation

The x64 and ARM64 packaging scripts use `dumpbin /headers` when available
and reject a PE executable or DLL whose machine type does not match the
package:

- x64: `8664 machine`
- ARM64: `AA64 machine`

Run the packaging script from the corresponding Visual Studio developer
environment so `dumpbin.exe` is available. If it is not found, the script
warns that PE architecture validation was skipped; manually inspect every
EXE and DLL before distributing the package.

## Testing checklist

- Build LuaJIT and the native launcher for the selected target.
- Verify the PE machine type of every EXE and DLL.
- Confirm the package contains the matching SDL3, SDL_ttf, SDL_image and
  transitive dependencies.
- Launch on a clean Windows installation without Visual Studio installed.
- Test first-run setup, Unicode paths, ROM library scanning, game profiles,
  controller discovery and shutdown.
- Test the x64 build on x64 Windows and the ARM64 build on Windows ARM64
  hardware. Windows emulation is not a substitute for native ARM64 testing.
- Keep the x86 package as a separate release artifact; it remains the route
  for 32-bit Windows systems.

LuaJIT's bytecode format may differ between 32-bit and 64-bit builds. Do not
ship architecture-specific precompiled LuaJIT bytecode shared between these
packages; distribute the Lua source files as the current package scripts do.
