@echo off
setlocal
cd /d "%~dp0"
if not exist "luajit.exe" (
  echo ERROR: luajit.exe is missing.
  pause
  exit /b 1
)
luajit.exe standalone.lua
if errorlevel 1 (
  echo.
  echo LuaNESPlus exited with an error.
  pause
)
