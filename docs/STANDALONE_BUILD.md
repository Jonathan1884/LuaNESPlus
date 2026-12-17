# Standalone GUI development

The standalone Windows frontend uses LuaJIT 2.1 and SDL3. Native runtime
packages are maintained separately for x86, x64 and ARM64; every native DLL
must match the selected process architecture.

For reproducible compiler, LuaJIT, runtime DLL and packaging instructions:

- [Windows x86 build](WINDOWS_X86_BUILD.md)
- [Windows x64 and ARM64 builds](WINDOWS_X64_ARM64_BUILD.md)

From the repository root, with the matching architecture's runtime DLLs and
fonts staged:

    luajit.exe standalone.lua

The GUI stores settings under %APPDATA%\LuaNESPlus\settings.ini.
