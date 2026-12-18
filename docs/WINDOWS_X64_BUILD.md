# Windows x64 build

LuaNESPlus supports the existing Windows x86 package and a separate native
Windows x64 package. Windows ARM64 is not a supported target.

| Package | Compiler target | Runtime folder | Output folder |
| --- | --- | --- | --- |
| x86 | x86 | `vendor\\win32` | `dist\\LuaNESPlus-win32` |
| x64 | x64 | `vendor\\win64` | `dist\\LuaNESPlus-win64` |

## Prerequisites

Install Visual Studio Build Tools with Desktop development with C++, the
Windows 10/11 SDK, MSVC x64 tools, Resource Compiler (`rc.exe`) and PowerShell.
Use a LuaJIT 2.1 source checkout.

SDL3, SDL_ttf 3.x and SDL_image 3.x must be built or obtained for x64. Stage
`SDL3.dll`, `SDL3_ttf.dll`, `SDL3_image.dll` and their transitive runtime
dependencies in `vendor\\win64`. Do not mix x86 DLLs into the x64 package
or copy Windows system DLLs into it.

## Build

Open **x64 Native Tools Command Prompt for Visual Studio**. From the repository
root:

```bat
set LUAJIT_SRC=C:\\src\\LuaJIT
build\\windows-x64\\build-luajit.bat
build\\windows-x64\\build-launcher.bat
```

Stage the matching SDL runtime DLLs in `vendor\\win64`, then package:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File build\\windows-x64\\package.ps1
```

The result is `dist\\LuaNESPlus-win64`.

The package script validates PE machine type `8664` when `dumpbin.exe` is
available. Test the package on a clean x64 Windows installation without
Visual Studio installed. Keep x86 and x64 runtime folders separate.
