@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul 2>&1
Title 403. Codex Interface Manager - Windows 11

rem ==========================================================================
rem 403. Codex Interface Manager (Windows 11) - one-line entry
rem
rem   curl -fsSL -o "%TEMP%\codex-403.cmd" "https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11/403-Codex-Interface-Manager.cmd?v=%RANDOM%" && call "%TEMP%\codex-403.cmd" & del /f /q "%TEMP%\codex-403.cmd"
rem
rem This file only creates a work dir, downloads the PowerShell bootstrap,
rem runs it, and cleans the work dir.
rem
rem Do NOT delete this batch file from inside itself: cmd keeps reading the
rem file by byte offset and the remaining lines become garbage commands.
rem The one-liner above deletes it after "call" returns.
rem
rem Keep this file ASCII-only. Chinese comments after powershell.exe exits
rem can be split mid-character if the console code page changed, producing
rem "'xxx' is not recognized" errors.
rem ==========================================================================

set "RAW=https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11"
set "WORKDIR=%TEMP%\codex-interface-manager-%RANDOM%%RANDOM%"
set "LAUNCHER=%WORKDIR%\403-Codex-Interface-Manager.ps1"

if not exist "%WORKDIR%" mkdir "%WORKDIR%" >nul 2>&1

where curl.exe >nul 2>&1
if not errorlevel 1 (
    curl.exe -fsSL --retry 5 --retry-all-errors --max-time 60 -o "%LAUNCHER%" "%RAW%/403-Codex-Interface-Manager.ps1?v=%RANDOM%"
) else (
    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -Uri '%RAW%/403-Codex-Interface-Manager.ps1?v=%RANDOM%' -OutFile '%LAUNCHER%'"
)

if not exist "%LAUNCHER%" (
    echo [ERROR] Failed to download 403-Codex-Interface-Manager.ps1. Check your network and retry.
    set "RC=1"
    goto :cleanup
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%LAUNCHER%"
set "RC=%ERRORLEVEL%"

:cleanup
rd /s /q "%WORKDIR%" >nul 2>&1
if exist "%WORKDIR%" (
    start "" /min cmd /c "ping -n 3 127.0.0.1 >nul & rd /s /q ""%WORKDIR%"""
)

echo.
echo [INFO] Exit code: %RC%
pause
exit /b %RC%
