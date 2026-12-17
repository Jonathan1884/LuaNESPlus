[CmdletBinding()]
param(
    [string]$RuntimeDir = (Join-Path $PSScriptRoot "..\..\vendor\arm64"),
    [string]$OutputDir = (Join-Path $PSScriptRoot "..\..\dist\LuaNESPlus-arm64")
)
$ErrorActionPreference = "Stop"
$repo = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$runtime = (Resolve-Path $RuntimeDir).Path
$out = [System.IO.Path]::GetFullPath($OutputDir)
$required = @("LuaNESPlus.exe", "luajit.exe", "lua51.dll", "SDL3.dll", "SDL3_ttf.dll", "SDL3_image.dll")
foreach ($name in $required) {
    if (-not (Test-Path (Join-Path $runtime $name))) {
        throw "Missing $name in $runtime. See docs/WINDOWS_X64_ARM64_BUILD.md."
    }
}
if (-not (Test-Path (Join-Path $runtime "jit\vmdef.lua"))) {
    throw "Missing LuaJIT jit scripts. Run build-luajit.bat; do not ship only luajit.exe."
}
if (-not (Test-Path (Join-Path $repo "assets\fonts\NotoSans-Regular.ttf"))) {
    throw "Missing assets\fonts\NotoSans-Regular.ttf. Obtain the licensed fonts listed in assets/fonts/README.md."
}
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item $out -ItemType Directory -Force | Out-Null
New-Item (Join-Path $out "jit") -ItemType Directory -Force | Out-Null
Get-ChildItem $runtime -Filter "*.dll" -File | Where-Object { $_.Name -ne "LuaNESPlusInput.dll" } | Copy-Item -Destination $out
foreach ($exe in @("LuaNESPlus.exe", "luajit.exe")) {
    Copy-Item (Join-Path $runtime $exe) $out
}
Copy-Item (Join-Path $runtime "jit\*") (Join-Path $out "jit") -Recurse -Force
Get-ChildItem $repo -Filter "*.lua" -File | Copy-Item -Destination $out
foreach ($dir in @("app", "libs", "assets")) {
    Copy-Item (Join-Path $repo $dir) (Join-Path $out $dir) -Recurse -Force
}
Copy-Item (Join-Path $PSScriptRoot "run.bat") $out
Copy-Item (Join-Path $repo "LICENSE") $out
foreach ($optional in @("app.png", "app.ico")) {
    $source = Join-Path $repo ("assets\" + $optional)
    if (Test-Path $source) { Copy-Item $source $out }
}
$dumpbin = Get-Command dumpbin.exe -ErrorAction SilentlyContinue
if ($dumpbin) {
    foreach ($binary in (Get-ChildItem $out -Include "*.exe", "*.dll" -File -Recurse)) {
        $headers = & $dumpbin.Source /headers $binary.FullName 2>&1 | Out-String
        if ($headers -notmatch "AA64 machine") {
            throw "Non-ARM64 or unrecognized PE machine type in package: $($binary.Name)"
        }
    }
} else {
    Write-Warning "dumpbin.exe not found; architecture validation was skipped. Use the ARM64 Developer Command Prompt."
}
Write-Host "ARM64 package staged at: $out"
