@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul 2>&1
Title 403. Codex Interface Manager - Windows 11

rem ==========================================================================
rem 403. Codex 接口管理（Windows 11）一行命令入口
rem
rem   curl -fsSL -o "%TEMP%\codex-403.cmd" https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11/403-Codex-Interface-Manager.cmd && call "%TEMP%\codex-403.cmd"
rem
rem 本文件只负责：建临时目录 -> 下载 PowerShell bootstrap -> 运行 -> 清理。
rem 真正的菜单/功能脚本由 bootstrap 和菜单按需从 GitHub main 拉取。
rem ==========================================================================

set "RAW=https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11"
set "WORKDIR=%TEMP%\codex-interface-manager-%RANDOM%%RANDOM%"
set "LAUNCHER=%WORKDIR%\403-Codex-Interface-Manager.ps1"

if not exist "%WORKDIR%" mkdir "%WORKDIR%" >nul 2>&1

where curl.exe >nul 2>&1
if not errorlevel 1 (
    curl.exe -fsSL --retry 3 --max-time 60 -o "%LAUNCHER%" "%RAW%/403-Codex-Interface-Manager.ps1"
) else (
    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -Uri '%RAW%/403-Codex-Interface-Manager.ps1' -OutFile '%LAUNCHER%'"
)

if not exist "%LAUNCHER%" (
    echo [ERROR] 无法下载 403-Codex-Interface-Manager.ps1，请检查网络后重试。
    set "RC=1"
    goto :cleanup
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%LAUNCHER%"
set "RC=%ERRORLEVEL%"

:cleanup
rd /s /q "%WORKDIR%" >nul 2>&1
if exist "%WORKDIR%" (
    start "" /min cmd /c "timeout /t 2 >nul & rd /s /q ""%WORKDIR%"""
)

rem 只有从 %TEMP% 目录直接运行时才自清理，避免误删用户保存的本地副本。
rem 延迟 2 秒，避免和正在执行的批处理冲突。
if /i "%~dp0"=="%TEMP%\" (
    del /f /q "%~f0" >nul 2>&1
    if exist "%~f0" (
        start "" /min cmd /c "timeout /t 2 >nul & del /f /q ""%~f0"""
    )
)

echo.
echo [INFO] Exit code: %RC%
pause
exit /b %RC%
