#!/usr/bin/env bash
# 模块脚手架：一条命令建出合规的模块骨架。
#
# 用法：
#   bash tools/new_module.sh <模块名> [中文名] [装配顺序]
#
# 例：
#   bash tools/new_module.sh build 建造 70
#
# 生成：
#   modules/<名字>/module.json   清单（provides/requires/emits/subscribes 先留空）
#   modules/<名字>/<名字>.gd      模块骨架（继承 Module，setup/tick 已就位）
#   modules/<名字>/test.gd       自测骨架（继承 testkit）
#   modules/<名字>/MODULE.md      模块说明骨架
#
# 不会自动改 ownership.json——那是总控的活。脚本会打印需要登记的那一行。
#
# 边界：只在自己目录里写文件，不动别人的东西。

set -uo pipefail

cd "$(dirname "$0")/.." || exit 2

NAME="${1:-}"
TITLE="${2:-$NAME}"
ORDER="${3:-100}"

if [ -z "$NAME" ]; then
  echo "用法：bash tools/new_module.sh <模块名> [中文名] [装配顺序]"
  echo "模块名只能用小写字母、数字、下划线，例如 build / arrow_tower"
  exit 2
fi

if ! echo "$NAME" | grep -qE '^[a-z][a-z0-9_]*$'; then
  echo "模块名不合法：$NAME"
  echo "只能用小写字母开头，后面跟小写字母、数字或下划线"
  exit 2
fi

DIR="modules/$NAME"
if [ -d "$DIR" ]; then
  echo "模块已存在：$DIR"
  exit 2
fi

mkdir -p "$DIR" || exit 2

# 类名：build -> BuildModule，arrow_tower -> ArrowTowerModule
CLASS="$(echo "$NAME" | awk -F_ '{for(i=1;i<=NF;i++){printf toupper(substr($i,1,1)) substr($i,2)}}')Module"

cat > "$DIR/module.json" <<EOF
{
  "id": "$NAME",
  "name": "$TITLE",
  "entry": "$NAME.gd",
  "order": $ORDER,
  "contract": "1.2",
  "provides": [],
  "requires": [],
  "emits": [],
  "subscribes": [],
  "data": []
}
EOF

cat > "$DIR/$NAME.gd" <<EOF
class_name $CLASS
extends Module
## $TITLE 模块。
##
## 生命周期：setup() 里订阅事件、注册服务；tick(dt) 每个逻辑步推进状态。
##
## 铁律：
##   - 不持有节点（Node），纯逻辑——表现由 render/ 订阅事件去做
##   - 不引用别的模块的内部文件，跨模块只走事件或 core/services.gd 登记的服务
##   - 不用 autoload 全局名（Bus/Data/Game），统一用 game.bus() / game.data() / game.service()
##   - 数值放 data/，不写死在代码里
##   - 随机数只用 game.rng，保证模拟可复现

func _init() -> void:
	module_name = "$NAME"


func setup(game: Object) -> void:
	super.setup(game)
	# 需要对外提供服务时，先在 core/services.gd 登记名字（走提案），
	# 再在这里 game.register_service(Services.XXX, self)
	# 订阅事件：game.bus().call("on", Events.XXX, _on_xxx)


func tick(_dt: float) -> void:
	pass


# ---------- 内部 ----------
EOF

cat > "$DIR/test.gd" <<EOF
extends "res://tests/testkit.gd"
## $TITLE 模块自测。
##
## 规则：不 import 别的模块。需要别的模块的能力时，
## 用 tests/fakes/ 里的假实现（FakeFire / FakeMonsters / FakeEconomy），
## 通过 make_game 的第二个参数注册成同名服务。
##
## 运行：bash tools/check.sh   （会自动发现这个文件）

func _run() -> void:
	_test_placeholder()


func _test_placeholder() -> void:
	print("=== $TITLE：骨架自检 ===")
	var game := make_game([$CLASS.new()])
	check(game != null, "模块能装进 Game")
EOF

cat > "$DIR/MODULE.md" <<EOF
# MODULE：$TITLE（$NAME）

## 干什么

<一两句话说明这个模块负责什么。>

## 对外能力

服务名（见 \`core/services.gd\`）：

| 方法 | 作用 |
|---|---|
| <方法签名> | <作用> |

## 发出的事件

| 事件 | 载荷 | 什么时候 |
|---|---|---|
| <事件名> | <字段> | <时机> |

## 订阅的事件

| 事件 | 做什么 |
|---|---|
| <事件名> | <反应> |

## 数据依赖

- \`data/<文件>.json\`：<用到哪些字段>
- 取用服务：<服务名>

## 关键规则

1. <规则 1>

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| <需求> | <文件> |

## 边界

- 只改 \`modules/$NAME/**\`。越界会被 \`tools/check.gd\` 拦下。
- 清单 \`module.json\` 要和源码对上：源码用到的事件/服务必须在这里声明，
  否则校验报错。
- 改了 \`provides\` / \`requires\` / \`emits\` / \`subscribes\` 记得同步更新 \`module.json\`。
EOF

echo "已创建模块骨架：$DIR"
echo ""
echo "文件："
ls -1 "$DIR" | sed 's/^/  /'
echo ""
echo "接下来："
echo "  1. 读 AGENTS.md（全局规则）"
echo "  2. 填 $DIR/MODULE.md 和 $DIR/module.json"
echo "  3. 写实现，跑 bash tools/check.sh"
echo ""
echo "需要总控在 ownership.json 的 owners 里加一行："
echo "    \"$NAME\": [\"modules/$NAME/**\"],"
echo ""
echo "如果模块要对外提供服务或发新事件，先在 proposals/ 写提案。"
