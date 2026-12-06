#!/usr/bin/env bash
# 快速运行任意 git 节点：把某个分支/提交检出到临时目录，跑校验或启动游戏。
#
# 用法：
#   bash tools/node.sh <分支或提交> [check|fast|run|smoke]
#
# 例：
#   bash tools/node.sh agent/fire check     # 全量校验 fire 节点
#   bash tools/node.sh agent/fire fast      # 快速校验
#   bash tools/node.sh agent/fire run       # 启动游戏（需要图形环境）
#   bash tools/node.sh 86cc7e8 smoke        # 跑某个历史提交的主场景冒烟
#   bash tools/node.sh agent/fire shell     # 只检出，不跑任何东西
#
# 节点放在 <仓库>/.nodes/<名字>/ 下（已在 .gitignore 里）。
# 不会动你当前的工作区——用的是 git worktree。
#
# 常用：
#   bash tools/node.sh --list               # 列出所有节点与状态
#   bash tools/node.sh --clean              # 清掉所有节点目录

set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
REPO="$(pwd)"
NODES_DIR="$REPO/.nodes"

find_godot() {
  if [ -n "${GODOT:-}" ]; then
    echo "$GODOT"
    return 0
  fi
  for candidate in \
    "/h/tools/godot/Godot_v4.5.1-stable_win64_console.exe" \
    "$HOME/tools/godot/Godot_v4.5.1-stable_win64_console.exe" \
    "godot" \
    "godot4"; do
    if command -v "$candidate" >/dev/null 2>&1 || [ -x "$candidate" ]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

if [ "${1:-}" = "--list" ]; then
  echo "=== 远程分支 ==="
  # %(refname:short) 对 origin/HEAD 会输出 "origin"，过滤掉
  git branch -r --format='  %(refname:short)' | grep -vE '^\s+origin$|HEAD' || true
  echo ""
  echo "=== 已检出的节点 ==="
  if [ -d "$NODES_DIR" ]; then
    for d in "$NODES_DIR"/*/; do
      [ -d "$d" ] || continue
      name="$(basename "$d")"
      ref="$(git -C "$d" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
      sha="$(git -C "$d" rev-parse --short HEAD 2>/dev/null || echo '?')"
      echo "  $name  →  $ref @ $sha"
    done
  else
    echo "  （还没有检出过节点）"
  fi
  exit 0
fi

if [ "${1:-}" = "--clean" ]; then
  if [ -d "$NODES_DIR" ]; then
    for d in "$NODES_DIR"/*/; do
      [ -d "$d" ] || continue
      git worktree remove --force "$d" 2>/dev/null || rm -rf "$d"
    done
    rmdir "$NODES_DIR" 2>/dev/null || true
    git worktree prune
    echo "已清理所有节点目录"
  else
    echo "没有节点目录，无需清理"
  fi
  exit 0
fi

REF="${1:-}"
ACTION="${2:-check}"

if [ -z "$REF" ]; then
  echo "用法：bash tools/node.sh <分支或提交> [check|fast|run|smoke|shell]"
  echo "      bash tools/node.sh --list"
  echo "      bash tools/node.sh --clean"
  exit 2
fi

# 节点目录名：把 / 和其他特殊字符换成 -
NODE_NAME="$(echo "$REF" | tr '/\\:' '---')"
NODE_PATH="$NODES_DIR/$NODE_NAME"

mkdir -p "$NODES_DIR" || exit 2

# 检出或更新节点
if [ -d "$NODE_PATH" ]; then
  echo "节点已存在，更新到 $REF ..."
  git -C "$NODE_PATH" fetch --all --quiet 2>/dev/null || true
  git -C "$NODE_PATH" checkout --detach "$REF" 2>/dev/null || git -C "$NODE_PATH" checkout "$REF" || exit 2
else
  echo "检出 $REF 到 $NODE_PATH ..."
  git fetch --all --quiet 2>/dev/null || true
  git worktree add --detach "$NODE_PATH" "$REF" 2>/dev/null || git worktree add "$NODE_PATH" "$REF" || exit 2
fi

SHA="$(git -C "$NODE_PATH" rev-parse --short HEAD 2>/dev/null || echo '?')"
echo "节点就绪：$REF @ $SHA"
echo ""

if [ "$ACTION" = "shell" ]; then
  echo "目录：$NODE_PATH"
  echo "自己进去跑：cd \"$NODE_PATH\" && bash tools/check.sh"
  exit 0
fi

GODOT_BIN="$(find_godot)" || {
  echo "找不到 Godot。请设置环境变量 GODOT 指向可执行文件。"
  exit 2
}

cd "$NODE_PATH" || exit 2

case "$ACTION" in
  check)
    echo "########## 全量校验 $REF"
    GODOT="$GODOT_BIN" bash tools/check.sh
    ;;
  fast)
    echo "########## 快速校验 $REF"
    GODOT="$GODOT_BIN" bash tools/check.sh --fast
    ;;
  smoke)
    echo "########## 主场景冒烟 $REF"
    "$GODOT_BIN" --headless --path . --fixed-fps 60 res://tests/main_smoke.tscn 2>&1 \
      | grep -v "^Godot Engine\|^$" || true
    ;;
  run)
    echo "########## 启动游戏 $REF"
    "$GODOT_BIN" --path .
    ;;
  *)
    echo "未知动作：$ACTION（可用：check / fast / run / smoke / shell）"
    exit 2
    ;;
esac
