#!/usr/bin/env bash
# Codex 接口管理 - menu.sh（统一入口，Debian 13）
#
# 编排 provider.sh（原 401：CPA / DeepSeek 供应商切换，只改 config.toml）
# 与 account.sh（原 402：账号导入/切换，只改 auth.json）两个模块，提供
# 一个持续运行的统一菜单（选一项、做完、回到菜单，直到选 0 退出）。
#
# 因为整个菜单是常驻循环，而 common.sh/provider.sh/account.sh 里的
# die() 会直接 exit，这里对每个会触达 die() 的分支都用 ( 子shell ) 包一层：
# 子 shell 里的 exit 只会结束这一次操作，不会带崩整个菜单循环
# （效果上等价于 Windows 版 menu.ps1 里的 try/catch）。
#
# 调用约定：bootstrap 脚本（403-Codex-Interface-Manager.sh）把 common.sh 和
# 本文件拉到临时目录后 source，再调用 main_menu。provider.sh / account.sh
# 不预先加载，而是在选中对应功能时才从 GitHub 拉取到临时目录，在子 shell
# 里 source 并执行，执行后立即删除（见 run_with_modules）。

show_account_switch_submenu() {
  while true; do
    echo ""
    echo "---- 官方登录 / 账号切换 ----"
    echo "1) 粘贴 JSON 并立即切换（推荐；粘贴完成后单独一行输入 EOF 结束）"
    echo "2) 切换到已保存账号"
    echo "3) 删除已保存账号"
    echo "0) 返回上级菜单"
    local choice
    read -r -p "请选择：" choice
    case "$choice" in
      1) ( import_from_stdin_paste ) || warn "本次导入未成功。" ; return ;;
      2) ( switch_to_saved_account ) || warn "本次切换未成功。" ; return ;;
      3) ( delete_saved_account ) || true ; return ;;
      0) return ;;
      *) warn "无效选项：$choice" ;;
    esac
  done
}

show_backup_management_submenu() {
  while true; do
    echo ""
    echo "---- 备份管理 ----"
    echo "1) 恢复账号（auth.json）时间戳备份"
    echo "2) 恢复首次运行前的 auth.json"
    echo "3) 恢复首次运行前的 config.toml（账号模块视角，即 cli_auth_credentials_store 相关备份）"
    echo "4) 恢复供应商（config.toml）配置时间戳备份"
    echo "5) 手动同步当前 auth.json 到账号保险库"
    echo "0) 返回上级菜单"
    local choice
    read -r -p "请选择：" choice
    case "$choice" in
      1) ( restore_account_timestamp_backup ) || true ; return ;;
      2) ( restore_original_auth ) || true ; return ;;
      3) ( restore_original_config ) || true ; return ;;
      4) ( restore_provider_timestamp_backup ) || true ; return ;;
      5)
        (
          get_account_common_settings
          assert_codex_not_running "$ACCOUNT_REFUSE_IF_RUNNING"
          sync_current_auth "manual-sync" false || { warn "没有可同步的有效 auth.json。"; exit 0; }
        ) || true
        return
        ;;
      0) return ;;
      *) warn "无效选项：$choice" ;;
    esac
  done
}

show_unified_status() {
  ( show_account_current_status ) || true
  ( show_provider_status_and_test ) || true
}

# 把一个远端模块拉到本次运行的临时目录；已存在就直接复用。
download_manager_module() {
  local name="$1" dest="$2"
  [[ -s "$dest" ]] && return 0
  # 时间戳参数绕过 raw.githubusercontent.com 的 CDN 缓存，确保拿到 main 最新模块。
  curl -fsSL --retry 4 --retry-all-errors --connect-timeout 10 --max-time 30 \
    -o "$dest" "${MANAGER_REPO_RAW_BASE}/${name}.sh?v=$(date +%s)" || return 1
  [[ -s "$dest" ]]
}

# 按需拉取并执行一个功能模块：
# 1. 只下载本次功能需要的模块（provider / account）；
# 2. 在一个子 shell 里 source 模块、初始化、执行操作；
# 3. 无论成功失败都删除刚下载的模块文件，保持临时目录干净。
# 子 shell 同时隔离模块里的 die()，不会带崩常驻菜单循环。
run_with_modules() {
  local modules="$1" fn="$2"
  shift 2

  local -a files=()
  local m f rc=0
  for m in $modules; do
    f="$MANAGER_TEMP_DIR/${m}.sh"
    if ! download_manager_module "$m" "$f"; then
      warn "无法从 GitHub 拉取模块 ${m}.sh，请检查网络后重试。"
      rm -f -- "${files[@]}"
      return 1
    fi
    files+=("$f")
  done

  (
    for f in "${files[@]}"; do
      # shellcheck disable=SC1090
      source "$f" || exit 1
    done
    for m in $modules; do
      case "$m" in
        provider) init_provider_dirs ;;
        account) init_account_module ;;
      esac
    done
    "$fn" "$@"
  )
  rc=$?

  rm -f -- "${files[@]}"
  return $rc
}

main_menu() {
  echo ""
  echo "========================================================"
  echo " Codex 接口管理（Debian 13）"
  echo " CODEX_HOME: $CODEX_DIR"
  echo " 运行模式：临时目录 + 按需拉取脚本（退出时自动清理）"
  echo " 每次启动都会从 GitHub main 拉取最新脚本，无需手动检查更新。"
  echo "========================================================"

  while true; do
    echo ""
    echo "1) 官方登录 / 账号切换"
    echo "2) 切换到 CPA 接口"
    echo "3) 切换到 DeepSeek V4 Flash"
    echo "4) 恢复官方订阅（还原 config.toml 到切换前状态，不影响账号）"
    echo "5) 修改供应商参数（CPA / DeepSeek 的地址、模型、推理强度）"
    echo "6) 状态总览（当前账号 + 当前供应商 + 连通性测试）"
    echo "7) 备份管理"
    echo "0) 退出"

    [[ -t 0 ]] || { info "非交互式终端，已退出。"; return 0; }
    local choice
    read -r -p "请选择 [0-7]：" choice || { echo ""; info "已退出。"; return 0; }

    case "$choice" in
      1) run_with_modules account show_account_switch_submenu || warn "本次账号操作未成功。" ;;
      2) run_with_modules provider switch_to_provider_mode cpa || warn "切换到 CPA 未成功。" ;;
      3) run_with_modules provider switch_to_provider_mode deepseek || warn "切换到 DeepSeek 未成功。" ;;
      4) run_with_modules provider restore_provider_original || warn "恢复官方订阅未成功。" ;;
      5)
        local mode_choice
        read -r -p "修改哪个供应商的参数？[1=CPA / 2=DeepSeek]：" mode_choice
        case "$mode_choice" in
          1) run_with_modules provider edit_provider_settings cpa || true ;;
          2) run_with_modules provider edit_provider_settings deepseek || true ;;
          *) warn "无效选择。" ;;
        esac
        ;;
      6) run_with_modules "account provider" show_unified_status || true ;;
      7) run_with_modules "account provider" show_backup_management_submenu || true ;;
      0) info "已退出。"; return 0 ;;
      *) warn "无效选项：$choice" ;;
    esac
  done
}
