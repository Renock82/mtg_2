@echo off
rem Starts Spellbench Desktop with Godot 4.3 (standard Windows build). Looks next to this file, in a
rem "Godot_v4.3-stable_win64.exe" folder next to it (as the Godot download unzips), and in C:\MTG\Godot.
setlocal
set "HERE=%~dp0"
for %%G in (
  "%HERE%Godot_v4.3-stable_win64.exe\Godot_v4.3-stable_win64.exe"
  "%HERE%Godot_v4.3-stable_win64.exe"
  "%HERE%Godot\Godot_v4.3-stable_win64.exe"
  "%HERE%..\Godot\Godot_v4.3-stable_win64.exe"
  "%HERE%..\Godot_v4.3-stable_win64.exe"
  "C:\MTG\Godot\Godot_v4.3-stable_win64.exe"
) do (
  if exist "%%~G" if not exist "%%~G\" (
    start "" "%%~G" --path "%HERE%."
    exit /b 0
  )
)
echo Godot 4.3 wasn't found. Download "Godot Engine 4.3 - Windows 64-bit" (standard, not .NET)
echo from https://godotengine.org/download/archive/4.3-stable/ and unzip it into C:\MTG\mtg_2
pause
