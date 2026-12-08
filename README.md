# codex-manage

Codex CLI 的"接口管理"模块脚本仓库：账号切换（auth.json）+ 供应商切换（CPA / DeepSeek V4 Flash，config.toml）统一菜单。

这个仓库本身**不包含任何密钥**。所有 API Key、refresh_token 等敏感信息都只保存在使用者本机（Windows 用 DPAPI 加密），从不提交到这里。

## 一行命令使用

**Windows 11（cmd）**

```bat
curl -fsSL -o "%TEMP%\codex-403.cmd" "https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11/403-Codex-Interface-Manager.cmd?v=%RANDOM%" && call "%TEMP%\codex-403.cmd" & del /f /q "%TEMP%\codex-403.cmd"
```

**Windows 11（PowerShell）**

```powershell
$p = "$env:TEMP\codex-403.cmd"; iwr "https://raw.githubusercontent.com/A-pursuer/codex-manage/main/win11/403-Codex-Interface-Manager.cmd?v=$(Get-Random)" -OutFile $p; & $p; Remove-Item $p -Force
```

**Debian 13（Linux）**

```bash
d=$(mktemp -d) && curl -fsSL -o "$d/403.sh" "https://raw.githubusercontent.com/A-pursuer/codex-manage/main/debian13/403-Codex-Interface-Manager.sh?v=$(date +%s)" && bash "$d/403.sh"; rm -rf "$d"
```

> `?v=...` 只是为了绕过 `raw.githubusercontent.com` 的 CDN 缓存，保证每次运行拿到的是 main 最新脚本；不影响文件内容。

运行流程（和 `bash <(curl -Ls ...)` 类安装器一致）：

1. 入口脚本先建一个本次运行专用的临时目录；
2. 从本仓库 `main` 分支拉取 `common` / `menu`；
3. 进入统一菜单；
4. 选中某个功能（如"切换到 CPA"）时，才拉取该功能需要的模块（`provider` / `account`），
   执行完立即删除模块文件；
5. 退出时删除整个工作临时目录。入口文件本身由推荐命令末尾的清理步骤删除：
   Windows 用 `& del /f /q "%TEMP%\codex-403.cmd"`（不能放在批处理里自删，cmd 会按字节偏移继续读取已删除的文件），Linux 用 `rm -rf "$d"`。

因为脚本不落地缓存，**每次运行都会拉到 main 最新版本**，所以没有"检查更新"菜单项。
如果当前网络访问不了 GitHub，脚本会在下载阶段直接报错，不会带着旧缓存继续跑。

## 目录结构

```
win11/
  403-Codex-Interface-Manager.cmd   入口（Windows 一行命令下载并运行的文件）
  403-Codex-Interface-Manager.ps1   bootstrap：拉取 common/menu，进入菜单
  common.ps1                       公共基础设施（日志、ACL、DPAPI、原子写入、本地设置读写等）
  provider.ps1                     CPA / DeepSeek 供应商切换（只改 config.toml）
  account.ps1                      账号导入/切换（只改 auth.json）
  menu.ps1                         统一菜单 + 按需拉取 provider/account
debian13/
  403-Codex-Interface-Manager.sh   入口（POSIX sh 兼容，自动转 bash）
  common.sh / provider.sh / account.sh / menu.sh   对应的 bash 实现
PROVIDERS.md                       供应商接入规划文档
```

## 配置保留（重要）

切换供应商时**不再整份重写** `config.toml`，而是只替换本工具管理的部分：

- 根级：`model` / `model_provider` / `model_reasoning_effort` / `plan_mode_reasoning_effort` / `model_catalog_json`
- provider 表：`[model_providers.cliproxyapi]` 和 `[model_providers.deepseek]` 及其子表

其余内容（`mcp_servers`、`notify`、`developer_instructions`、`agents`、`env`、`features`、
`projects`、`tui`、`windows`、`service_tier`、用户自定义的其他 `[model_providers.*]` 等）
会原样保留。账号模块设置 `cli_auth_credentials_store` 时也只改这一项。

## 会话连续性（codex resume）

Codex 的 `codex resume <session-id>` 会按会话记录里的 `model_provider` id 去**当前**
`config.toml` 查定义；查不到就报 `Model provider 'X' not found`。本工具的处理方式：

- 切换 CPA / DeepSeek 时，除了当前激活 provider 的正常定义，还会为"之前配置过"的另一个
  provider 补一份只读占位 `[model_providers.X]`，只用于 resume，不改变当前选中项。
- "恢复官方订阅"和时间戳备份恢复之后，也会自动补写缺失的占位定义。
- 因此切换 官方 ↔ CPA ↔ DeepSeek 之后，用任意一种模式生成的历史会话都还能在同一个
  session 下继续工作。

## 安全边界

- `provider` 模块只碰 `config.toml` 里的 provider 相关字段和 `cpa-switcher-401-win11` / `termius-cpa-state` 状态目录，**从不**读取/修改/恢复 `auth.json`。
- `account` 模块只碰 `auth.json`（以及为保证切换生效而管理的 `cli_auth_credentials_store` 这一项）和账号保险库目录，**从不**修改 provider 相关字段。
- 两个模块各自的时间戳备份、首次原始快照互不覆盖。
- 个性化配置（base_url / model / 推理强度）保存在本机 `<CODEX_HOME>/codex-interface-manager/local.settings.json`，不会出现在本仓库。

## 参考

- Codex 官方文档：https://learn.chatgpt.com/docs
- DeepSeek × Codex 接入文档：https://api-docs.deepseek.com/zh-cn/quick_start/agent_integrations/codex/
- 供应商接入规划：见 [PROVIDERS.md](./PROVIDERS.md)
