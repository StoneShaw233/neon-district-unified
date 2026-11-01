@echo off
chcp 65001 >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\godot.ps1" -Mode Validate
if errorlevel 1 (
    pause
    exit /b 1
)
