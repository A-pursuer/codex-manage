#!/usr/bin/env bash
# 403. Codex 接口管理（Debian 13）- bootstrap
#
# 推荐入口（一行命令）：
#   d=$(mktemp -d) && curl -fsSL -o "$d/403.sh" https://raw.githubusercontent.com/A-pursuer/codex-manage/main/debian13/403-Codex-Interface-Manager.sh && bash "$d/403.sh"; rm -rf "$d"
#
# 也可以用 Termius Snippet 整段粘贴，或者保存后 `bash 403-Codex-Interface-Manager.sh`。
#
# 本文件只负责：
# 1. 建一个本次运行的临时目录；
# 2. 从 GitHub main 拉取 common.sh 和 menu.sh；
# 3. 进入统一菜单。provider.sh / account.sh 在选中对应功能时才按需拉取，
#    用完后立即删除；退出时临时目录会被清理。
#
# 每次启动都会拉取最新脚本，因此不再保留本地模块缓存、也不需要"检查更新"。
# 入口脚本本身不会被删除（推荐的一行命令会在脚本退出后 rm -rf 自己下载它的临时目录）。

# 允许被 sh 调用：自动切换到 bash 重新执行
if [ -z "${BASH_VERSION:-}" ]; then
  exec bash "$0" "$@"
fi

set -euo pipefail
umask 077

REPO_RAW_BASE="https://raw.githubusercontent.com/A-pursuer/codex-manage/main/debian13"

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || { echo "[ERROR] 未检测到必需命令：$1" >&2; exit 1; }
}
for _c in curl python3 sha256sum grep sed mktemp cp mv rm chmod mkdir date find wc head tail sort timeout flock; do
  need_cmd "$_c"
done
unset _c

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/codex-interface-manager.XXXXXX")"

cleanup() {
  rm -rf -- "$WORKDIR"
}
trap cleanup EXIT INT TERM

echo "[INFO] 正在从 GitHub 拉取 Codex 接口管理脚本..."
STAMP="$(date +%s)"
for _f in common.sh menu.sh; do
  if ! curl -fsSL --retry 5 --retry-all-errors --connect-timeout 10 --max-time 60 -o "$WORKDIR/$_f" "$REPO_RAW_BASE/$_f?v=$STAMP"; then
    echo "[ERROR] 无法下载 $_f，请检查网络后重试。" >&2
    exit 1
  fi
done
unset _f

MANAGER_TEMP_DIR="$WORKDIR"
MANAGER_REPO_RAW_BASE="$REPO_RAW_BASE"
export MANAGER_TEMP_DIR MANAGER_REPO_RAW_BASE

# shellcheck disable=SC1090
source "$WORKDIR/common.sh"
# shellcheck disable=SC1090
source "$WORKDIR/menu.sh"

init_manager_paths
main_menu
