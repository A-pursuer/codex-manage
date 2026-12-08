#requires -Version 5.1
<#
403. Codex 接口管理（Windows 11）- bootstrap

推荐入口（一行命令）：
  curl -fsSL -o "%TEMP%\codex-403.cmd" https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11/403-Codex-Interface-Manager.cmd && call "%TEMP%\codex-403.cmd"

本文件是 bootstrap：
1. 把 common.ps1 和 menu.ps1 拉到本次运行的临时目录；
2. dot-source 这两个文件；
3. 进入统一菜单。provider.ps1 / account.ps1 在选中对应功能时才按需拉取，
   用完后立即删除，退出时整个临时目录会被清理。

每次启动都会从 GitHub main 拉取最新脚本，因此不再保留本地模块缓存、
也不需要"检查更新"选项。
#>

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$script:ManagerRepoRawBase = 'https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11'
$script:ManagerTempDir = $PSScriptRoot
$script:ManagerOwnsTempDir = $false

try {
    [Console]::OutputEncoding = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
    [Console]::InputEncoding = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
} catch {}
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch {}

function Save-BootstrapModule([string]$Name) {
    $dest = Join-Path $script:ManagerTempDir $Name
    if ((Test-Path -LiteralPath $dest -PathType Leaf) -and ((Get-Item -LiteralPath $dest).Length -gt 0)) {
        return
    }

    # 加时间戳参数绕过 raw.githubusercontent.com 的 CDN 缓存，
    # 保证"每次运行都拿到 main 最新脚本"在设计上真正成立。
    $cacheBust = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $uri = $script:ManagerRepoRawBase.TrimEnd('/') + '/' + $Name + '?v=' + $cacheBust
    $lastError = ''
    try {
        Invoke-WebRequest -Uri $uri -OutFile $dest -UseBasicParsing -TimeoutSec 30 -Headers @{ 'User-Agent' = 'Codex-Interface-Manager-Win11/2.0' }
        if ((Test-Path -LiteralPath $dest -PathType Leaf) -and ((Get-Item -LiteralPath $dest).Length -gt 0)) { return }
    } catch {
        $lastError = $_.Exception.Message
    }
    try {
        & curl.exe -fsSL --retry 4 --retry-all-errors --max-time 30 -o $dest $uri 2>$null
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $dest -PathType Leaf) -and ((Get-Item -LiteralPath $dest).Length -gt 0)) { return }
    } catch {}

    $detail = if ($lastError) { "：$lastError" } else { '' }
    throw "无法从 GitHub 拉取 $Name$detail"
}

$exitCode = 0
try {
    Write-Host '[INFO] 正在从 GitHub 拉取 Codex 接口管理脚本...' -ForegroundColor Cyan
    foreach ($name in @('common.ps1', 'menu.ps1')) {
        Save-BootstrapModule $name
    }

    . (Join-Path $script:ManagerTempDir 'common.ps1')
    . (Join-Path $script:ManagerTempDir 'menu.ps1')

    Initialize-UnifiedManager
    Show-UnifiedMenu
} catch {
    Write-Host "[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    $exitCode = 1
} finally {
    if (Get-Command Exit-ManagerSingleInstance -ErrorAction SilentlyContinue) {
        Exit-ManagerSingleInstance
    }
    foreach ($name in @('common.ps1', 'menu.ps1')) {
        $path = Join-Path $script:ManagerTempDir $name
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }
}

exit $exitCode
