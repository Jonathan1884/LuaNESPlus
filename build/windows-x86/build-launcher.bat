@echo off
setlocal EnableExtensions
if "%LUAJIT_SRC%"=="" (
  echo ERROR: Set LUAJIT_SRC to your LuaJIT 2.1 source directory.
  exit /b 2
)
if not defined VSCMD_ARG_TGT_ARCH (
  echo ERROR: Open the x86 Native Tools Command Prompt for VS.
  exit /b 2
)
if /I not "%VSCMD_ARG_TGT_ARCH%"=="x86" (
  echo ERROR: The active compiler target is not x86.
  exit /b 2
)
if not exist "%LUAJIT_SRC%\src\lua.h" (
  echo ERROR: LuaJIT headers were not found.
  exit /b 2
)
if not exist "%LUAJIT_SRC%\src\lua51.lib" (
  echo ERROR: lua51.lib is missing. Run build-luajit.bat first.
  exit /b 2
)
set "REPO=%~dp0..\.."
cd /d "%REPO%"
cl /nologo /O2 /MT /LD build\windows-x86\input_backend.c /link /DEF:build\windows-x86\input_backend.def /MACHINE:X86 dinput8.lib dxguid.lib /OUT:vendor\win32\LuaNESPlusInput.dll
if errorlevel 1 (
  echo ERROR: DirectInput helper compilation or linking failed. Check the compiler output and verify the Windows SDK DirectInput headers and x86 libraries (dinput8.lib, dxguid.lib) are installed.
  exit /b 1
)
set "RES="
if exist assets\app.ico (
  rc /nologo /fo "%TEMP%\LuaNESPlus-x86.res" build\windows-x86\launcher.rc
  if errorlevel 1 exit /b 1
  set "RES=%TEMP%\LuaNESPlus-x86.res"
) else (
  echo NOTE: assets\app.ico not found; building without an embedded icon.
)
cl /nologo /O2 /MT /DUNICODE /D_UNICODE /I "%LUAJIT_SRC%\src" build\windows-x86\launcher.c /link /MACHINE:X86 /SUBSYSTEM:WINDOWS /DYNAMICBASE /NXCOMPAT "%LUAJIT_SRC%\src\lua51.lib" user32.lib %RES% /OUT:vendor\win32\LuaNESPlus.exe
if errorlevel 1 (
  echo ERROR: Native launcher compilation failed.
  exit /b 1
)
echo Built vendor\win32\LuaNESPlus.exe for x86.
