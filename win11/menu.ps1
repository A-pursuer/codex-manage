#requires -Version 5.1
<#
Codex 接口管理 - menu.ps1（统一入口）

编排 provider.ps1（原 401：CPA / DeepSeek 供应商切换，只改 config.toml）
与 account.ps1（原 402：账号导入/切换，只改 auth.json）两个模块，
提供一个统一菜单。本文件业务逻辑很薄，主要做参数初始化和菜单调度，
真正的业务函数都在 provider.ps1 / account.ps1 里。

调用约定：bootstrap 脚本（403-Codex-Interface-Manager.ps1）把 common.ps1 和
本文件拉到临时目录后 dot-source，再调用 Show-UnifiedMenu。provider.ps1 /
account.ps1 不预先加载，而是在选中对应功能时按需从 GitHub 拉取到临时目录、
dot-source、执行，执行后立即删除该模块文件（见 Invoke-ManagerModules）。

安全边界（沿用原 401/402 的既有约定，未改变）：
- provider 相关操作只碰 config.toml 的 provider 字段 + cpa-switcher-401-win11 状态目录
- account 相关操作只碰 auth.json + account-switcher-402-win11 状态目录
- 两者互不覆盖对方的备份/快照
#>

Set-StrictMode -Version 2.0

function Enter-ManagerSingleInstance {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $nameMaterial = ($identity + '|' + $script:CodexHome).ToLowerInvariant()
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($nameMaterial))
        $hex = (($hash | ForEach-Object { $_.ToString('x2') }) -join '')
    } finally {
        $sha.Dispose()
    }
    $createdNew = $false
    $script:ManagerMutex = [Threading.Mutex]::new($true, ('Local\CodexInterfaceManagerWin11_' + $hex.Substring(0, 24)), [ref]$createdNew)
    if (-not $createdNew) { Stop-WithError '检测到另一个 Codex 接口管理实例正在运行。' }
}

function Exit-ManagerSingleInstance {
    if ($null -ne $script:ManagerMutex) {
        try { $script:ManagerMutex.ReleaseMutex() } catch {}
        try { $script:ManagerMutex.Dispose() } catch {}
        $script:ManagerMutex = $null
    }
}

# 由 bootstrap 脚本在 dot-source 完 common.ps1 和 menu.ps1 之后调用一次。
function Initialize-UnifiedManager {
    if ($env:OS -ne 'Windows_NT') { Stop-WithError '本工具仅支持 Windows 11。' }
    if ([string]::IsNullOrWhiteSpace($env:USERPROFILE)) { Stop-WithError 'USERPROFILE 环境变量为空。' }

    try {
        [Console]::OutputEncoding = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
        [Console]::InputEncoding = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
    } catch {}
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    } catch {}

    $script:CodexHome = Get-CodexHomePath
    $script:ConfigFile = Join-Path $script:CodexHome 'config.toml'
    $script:AuthFile = Join-Path $script:CodexHome 'auth.json'
    $script:ManagerStateRoot = Join-Path $script:CodexHome 'codex-interface-manager'

    if (-not (Test-Path -LiteralPath $script:ManagerStateRoot -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $script:ManagerStateRoot -Force)
    }
    Set-RestrictedDirectoryAcl $script:ManagerStateRoot

    # 临时目录由 bootstrap 提供（一般是 %TEMP%\codex-interface-manager-xxxx）；
    # 直接 dot-source 本文件调试时退化为自建一个并在退出时清理。
    if ([string]::IsNullOrWhiteSpace($script:ManagerTempDir)) {
        $script:ManagerTempDir = Join-Path ([IO.Path]::GetTempPath()) ('codex-interface-manager-' + [Guid]::NewGuid().ToString('N'))
        $script:ManagerOwnsTempDir = $true
    }
    if (-not (Test-Path -LiteralPath $script:ManagerTempDir -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $script:ManagerTempDir -Force)
    }
    if ([string]::IsNullOrWhiteSpace($script:ManagerRepoRawBase)) {
        $script:ManagerRepoRawBase = 'https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11'
    }
    $script:ManagerLoadedModules = @{}

    Import-LocalSettings
    Enter-ManagerSingleInstance
}

# 把远端模块拉到本次运行的临时目录；调用方负责在用完后删除。
function Get-ManagerModuleFile([string]$Name) {
    $path = Join-Path $script:ManagerTempDir ($Name + '.ps1')
    if ((Test-Path -LiteralPath $path -PathType Leaf) -and ((Get-Item -LiteralPath $path).Length -gt 0)) {
        return $path
    }

    # 加时间戳参数绕过 raw.githubusercontent.com 的 CDN 缓存（否则刚推送的
    # 修复可能要等几分钟才生效，甚至菜单和模块版本不一致）。
    $cacheBust = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $uri = $script:ManagerRepoRawBase.TrimEnd('/') + '/' + $Name + '.ps1?v=' + $cacheBust
    $lastError = ''
    try {
        Invoke-WebRequest -Uri $uri -OutFile $path -UseBasicParsing -TimeoutSec 30 -Headers @{ 'User-Agent' = 'Codex-Interface-Manager-Win11/2.0' }
        if ((Test-Path -LiteralPath $path -PathType Leaf) -and ((Get-Item -LiteralPath $path).Length -gt 0)) { return $path }
    } catch {
        $lastError = $_.Exception.Message
    }
    try {
        & curl.exe -fsSL --retry 4 --retry-all-errors --max-time 30 -o $path $uri 2>$null
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $path -PathType Leaf) -and ((Get-Item -LiteralPath $path).Length -gt 0)) { return $path }
    } catch {}

    $detail = if ($lastError) { "：$lastError" } else { '' }
    Stop-WithError "无法从 GitHub 拉取模块 $Name.ps1$detail"
}

# 按需拉取并执行一个功能模块：
# 1. 只下载本次功能需要的模块文件（provider / account）；
# 2. dot-source 后立即初始化，再执行传入的操作；
# 3. 无论成功失败，finally 都删除刚下载的模块文件，保持临时目录干净。
# 注意：dot-source 发生在函数作用域内，模块函数只在这一层可见，
# 传给 -Action 的脚本块通过 & 调用，能正常解析到这些函数。
function Invoke-ManagerModules {
    param(
        [Parameter(Mandatory = $true)][string[]]$Names,
        [Parameter(Mandatory = $true)][scriptblock]$Action
    )

    $paths = [System.Collections.Generic.List[string]]::new()
    try {
        foreach ($name in $Names) {
            $path = Get-ManagerModuleFile $name
            $paths.Add($path)
            . $path
        }
        foreach ($name in $Names) {
            if ($name -eq 'provider') { Initialize-ProviderModule }
            elseif ($name -eq 'account') { Initialize-AccountModule }
        }
        & $Action
    } finally {
        foreach ($path in $paths) {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }
}

function Show-AccountSwitchSubmenu {
    while ($true) {
        Write-Host ''
        Write-Host '---- 官方登录 / 账号切换 ----'
        Write-Host '1) 从剪贴板导入 JSON 并立即切换（推荐：先在网页/App 复制完整登录导出 JSON）'
        Write-Host '2) 从 JSON 文件导入并立即切换'
        Write-Host '3) 切换到已保存账号'
        Write-Host '4) 删除已保存账号'
        Write-Host '0) 返回上级菜单'
        $choice = Read-Host '请选择'
        if ([Console]::IsInputRedirected -and [string]::IsNullOrWhiteSpace([string]$choice)) { Write-Info '输入已结束。'; return }
        switch ($choice) {
            '1' { Import-FromClipboard; return }
            '2' { Import-FromJsonFile; return }
            '3' { Switch-ToSavedAccount; return }
            '4' { Delete-SavedAccount; return }
            '0' { return }
            default { Write-Warn "无效选项：$choice" }
        }
    }
}

function Show-BackupManagementSubmenu {
    while ($true) {
        Write-Host ''
        Write-Host '---- 备份管理 ----'
        Write-Host '1) 恢复账号（auth.json）时间戳备份'
        Write-Host '2) 恢复首次运行前的 auth.json'
        Write-Host '3) 恢复首次运行前的 config.toml（账号模块视角，即 cli_auth_credentials_store 相关备份）'
        Write-Host '4) 恢复供应商（config.toml）配置时间戳备份'
        Write-Host '5) 手动同步当前 auth.json 到账号保险库'
        Write-Host '0) 返回上级菜单'
        $choice = Read-Host '请选择'
        if ([Console]::IsInputRedirected -and [string]::IsNullOrWhiteSpace([string]$choice)) { Write-Info '输入已结束。'; return }
        switch ($choice) {
            '1' { Restore-AccountTimestampBackup; return }
            '2' { Restore-OriginalAuth; return }
            '3' { Restore-OriginalConfig; return }
            '4' { Restore-ProviderTimestampBackup; return }
            '5' {
                $settings = Get-AccountSettings
                Assert-CodexNotRunning $settings.RefuseIfRunning
                if (-not (Sync-CurrentAuth -Reason 'manual-sync')) { Write-Warn '没有可同步的有效 auth.json。' }
                return
            }
            '0' { return }
            default { Write-Warn "无效选项：$choice" }
        }
    }
}

function Show-UnifiedStatus {
    Show-AccountCurrentStatus
    Show-ProviderStatusAndTest
}

function Show-UnifiedMenu {
    Write-Host ''
    Write-Host '========================================================' -ForegroundColor White
    Write-Host ' Codex 接口管理（Windows 11）' -ForegroundColor White
    Write-Host " CODEX_HOME: $script:CodexHome"
    Write-Host ' 运行模式：临时目录 + 按需拉取脚本（退出时自动清理）'
    Write-Host ' 每次启动都会从 GitHub main 拉取最新脚本，无需手动检查更新。'
    Write-Host '========================================================' -ForegroundColor White

    while ($true) {
        Write-Host ''
        Write-Host '1) 官方登录 / 账号切换'
        Write-Host '2) 切换到 CPA 接口'
        Write-Host '3) 切换到 DeepSeek V4 Flash'
        Write-Host '4) 恢复官方订阅（还原 config.toml 到切换前状态，不影响账号）'
        Write-Host '5) 修改供应商参数（CPA / DeepSeek 的地址、模型、推理强度）'
        Write-Host '6) 状态总览（当前账号 + 当前供应商 + 连通性测试）'
        Write-Host '7) 备份管理'
        Write-Host '0) 退出'
        $choice = Read-Host '请选择 [0-7]'
        if ([Console]::IsInputRedirected -and [string]::IsNullOrWhiteSpace([string]$choice)) {
            Write-Info '输入已结束，已退出。'
            return
        }

        try {
            switch ($choice) {
                '1' { Invoke-ManagerModules 'account' { Show-AccountSwitchSubmenu } }
                '2' { Invoke-ManagerModules 'provider' { Switch-ToProviderMode 'cpa' } }
                '3' { Invoke-ManagerModules 'provider' { Switch-ToProviderMode 'deepseek' } }
                '4' { Invoke-ManagerModules 'provider' { Restore-ProviderOriginal } }
                '5' {
                    $modeChoice = Read-Host '修改哪个供应商的参数？[1=CPA / 2=DeepSeek]'
                    if ($modeChoice -eq '1') { Invoke-ManagerModules 'provider' { Edit-ProviderSettings 'cpa' } }
                    elseif ($modeChoice -eq '2') { Invoke-ManagerModules 'provider' { Edit-ProviderSettings 'deepseek' } }
                    else { Write-Warn '无效选择。' }
                }
                '6' { Invoke-ManagerModules 'account', 'provider' { Show-UnifiedStatus } }
                '7' { Invoke-ManagerModules 'account', 'provider' { Show-BackupManagementSubmenu } }
                '0' { Write-Info '已退出。'; return }
                default { Write-Warn "无效选项：$choice" }
            }
        } catch {
            Write-Err $_.Exception.Message
        }
    }
}
