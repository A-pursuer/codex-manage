@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul 2>&1
Title 403. Codex Interface Manager - Windows 11

rem ==========================================================================
rem 403. Codex 接口管理（Windows 11）一行命令入口
rem
rem   先用 curl 下载本文件到 %TEMP%\codex-403.cmd，再 call 运行，最后删除入口文件。
rem   （完整命令见 README；rem 行里不要出现命令分隔符，cmd 仍会解析它。）
rem
rem 本文件只负责：建临时目录 -> 下载 PowerShell bootstrap -> 运行 -> 清理工作目录。
rem 入口文件由用户的一行命令在 call 返回后删除，不要在本文件里自删：
rem cmd 按字节偏移继续读取被删的批处理会导致乱码命令。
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
    start "" /min cmd /c "ping -n 3 127.0.0.1 >nul & rd /s /q ""%WORKDIR%"""
)

rem 注意：不要在这里删除入口文件。cmd 按字节偏移继续读取正在执行的批处理，
rem 文件被删后剩余行会变成乱码命令。入口文件由用户的一行命令在 call 返回后删除，
rem 具体命令见 README。

echo.
echo [INFO] Exit code: %RC%
pause
exit /b %RC%
