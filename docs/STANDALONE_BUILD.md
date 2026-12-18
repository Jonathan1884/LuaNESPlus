# Standalone GUI development

The standalone frontend uses LuaJIT 2.1 and SDL3 on Windows, Linux and macOS.

- [Windows x86 build](WINDOWS_X86_BUILD.md)
- [Windows x64 build](WINDOWS_X64_BUILD.md)
- [Linux AppImage builds](../build/linux/README.md)
- [macOS application builds](../build/macos/README.md)

From the repository root, with the matching platform's LuaJIT and SDL3 runtime
available:

    luajit standalone.lua

Windows settings are stored under `%APPDATA%\LuaNESPlus\settings.ini`.
Linux settings are stored under
`$XDG_CONFIG_HOME/LuaNESPlus/settings.ini`, falling back to
`$HOME/.config/LuaNESPlus/settings.ini`. macOS settings are stored under
`~/Library/Application Support/LuaNESPlus/settings.ini`.

Linux desktop file and folder selection requires Zenity or KDialog. macOS uses
AppleScript dialogs through `osascript`.
