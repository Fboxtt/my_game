#!/usr/bin/env bash
# 协作看板：把节点、模块、兼容性、任务单、提案汇总成一屏。
#
# 用法：
#   bash tools/board.sh          # 终端输出
#   bash tools/board.sh --md     # 输出 Markdown（可贴到 issue 或文档里）
#
# 只读，不改任何文件。

set -uo pipefail

cd "$(dirname "$0")/.." || exit 2

GODOT="${GODOT:-}"
if [ -z "$GODOT" ]; then
  for candidate in \
    "/h/tools/godot/Godot_v4.5.1-stable_win64_console.exe" \
    "$HOME/tools/godot/Godot_v4.5.1-stable_win64_console.exe" \
    "godot" \
    "godot4"; do
    if command -v "$candidate" >/dev/null 2>&1 || [ -x "$candidate" ]; then
      GODOT="$candidate"
      break
    fi
  done
fi

if [ -z "$GODOT" ]; then
  echo "找不到 Godot，无法生成看板。请设置环境变量 GODOT。"
  exit 2
fi

MD=0
[ "${1:-}" = "--md" ] && MD=1

"$GODOT" --headless --path . --script res://tools/board.gd -- $MD 2>&1 \
  | grep -v "^Godot Engine\|^$"
