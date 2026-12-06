#!/usr/bin/env bash
# 全量校验：边界/契约 + 核心层 + 模块 + 集成。
# 用法：bash tools/check.sh [--fast]
#   --fast  只跑边界/契约校验与模块自测，跳过集成测试
#
# 退出码 0 表示全部通过。任何一步失败都会中止并返回非零。

set -uo pipefail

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
  echo "找不到 Godot。请设置环境变量 GODOT 指向可执行文件，例如："
  echo "  GODOT=/h/tools/godot/Godot_v4.5.1-stable_win64_console.exe bash tools/check.sh"
  exit 2
fi

cd "$(dirname "$0")/.." || exit 2
FAST=0
[ "${1:-}" = "--fast" ] && FAST=1

fail=0

run_step() {
  local label="$1"
  local script="$2"
  echo ""
  echo "########## $label"
  "$GODOT" --headless --path . --script "$script" 2>&1 | grep -v "^Godot Engine\|^$" || true
  local code=${PIPESTATUS[0]}
  if [ "$code" -ne 0 ]; then
    echo ">>> $label 失败（退出码 $code）"
    fail=1
    return 1
  fi
  echo ">>> $label 通过"
  return 0
}

echo "刷新类缓存..."
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true

run_step "边界与契约" "res://tools/check.gd"
run_step "核心层" "res://tests/core_test.gd"
run_step "模块" "res://tests/modules_test.gd"
if [ "$FAST" -eq 0 ]; then
  run_step "集成" "res://tests/integration_test.gd"
fi

echo ""
if [ "$fail" -eq 0 ]; then
  echo "全部通过"
  exit 0
else
  echo "有步骤失败"
  exit 1
fi
