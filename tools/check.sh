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
  local out
  out="$("$GODOT" --headless --path . --script "$script" 2>&1)"
  local code=$?
  echo "$out" | grep -v "^Godot Engine\|^$" || true
  if [ "$code" -ne 0 ]; then
    echo ">>> $label 失败（退出码 $code）"
    fail=1
    return 1
  fi
  # 脚本编译/运行出错时 Godot 仍可能返回 0，必须自己抓——否则坏代码会"通过"
  if echo "$out" | grep -q "SCRIPT ERROR\|Parse Error\|Failed to load script"; then
    echo ">>> $label 失败（脚本编译或运行出错）"
    fail=1
    return 1
  fi
  echo ">>> $label 通过"
  return 0
}

echo "刷新类缓存..."
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true

run_step "边界与契约" "res://tools/check.gd"
run_step "资产规格" "res://tools/check_assets.gd"
run_step "生成GLB加载" "res://tools/check_gen_models.gd"
run_step "文档一致性" "res://tools/check_docs.gd"
run_step "数值回归基线" "res://tools/baseline.gd"
run_step "核心层" "res://tests/core_test.gd"
run_step "表现层动画" "res://tests/anim_view_test.gd"
run_step "所有权与提交规范" "res://tools/guard.gd"

# 模块自测：自动发现 modules/*/test.gd。
# 模块负责人在自己目录里放 test.gd 就够了，不需要改这个脚本。
echo ""
echo "########## 模块自测"
module_fail=0
module_count=0
for test_file in modules/*/test.gd; do
  [ -f "$test_file" ] || continue
  module_name="$(basename "$(dirname "$test_file")")"
  module_count=$((module_count + 1))
  out="$("$GODOT" --headless --path . --script "res://$test_file" 2>&1)"
  code=$?
  echo "--- $module_name"
  echo "$out" | grep -E "FAIL|通过 [0-9]+ 项|SCRIPT ERROR|Parse Error" || true
  if [ "$code" -ne 0 ] || echo "$out" | grep -q "SCRIPT ERROR\|Parse Error\|Failed to load script"; then
    echo ">>> 模块 $module_name 自测失败"
    module_fail=1
    fail=1
  fi
done
if [ "$module_count" -eq 0 ]; then
  echo ">>> 没有找到任何 modules/*/test.gd"
  fail=1
elif [ "$module_fail" -eq 0 ]; then
  echo ">>> 模块自测 通过（$module_count 个模块）"
fi

if [ "$FAST" -eq 0 ]; then
  run_step "集成" "res://tests/integration_test.gd"
fi

# 主场景冒烟：真跑一整夜（--fixed-fps 60 快进，不等真实时间）。
# 测试脚本覆盖不到 _process / _unhandled_input / 真实场景树，这里补上。
echo ""
echo "########## 主场景冒烟"
smoke_out="$("$GODOT" --headless --path . --fixed-fps 60 res://tests/main_smoke.tscn 2>&1)"
smoke_code=$?
echo "$smoke_out" | grep -v "^Godot Engine\|^$" || true
if [ "$smoke_code" -ne 0 ] || echo "$smoke_out" | grep -q "SCRIPT ERROR\|Parse Error\|Failed to load script"; then
  echo ">>> 主场景冒烟 失败"
  fail=1
else
  echo ">>> 主场景冒烟 通过"
fi

echo ""
if [ "$fail" -eq 0 ]; then
  echo "全部通过"
  exit 0
else
  echo "有步骤失败"
  exit 1
fi
