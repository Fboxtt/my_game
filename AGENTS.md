# AGENTS.md —— 所有参与开发的 AI 必读

这个文件是**全局规则**。开工前读完这一页，再读你要负责的 `MODULE.md`，
就够了——不需要扫全仓库。

## 1. 项目是什么

《我在永夜打造庇护所》同人 3D 生存游戏（**Godot 4.5 + GDScript**）：逻辑是真 3D，
相机角度固定（2.5D 观感）。核心玩法是「诡火光圈内安全、圈外死域」：
守诡火、攒诡石、建防线、扛诡潮。

开发目标是**长期迭代、多 AI 协作**。为了省 token 和避免互相踩踏，仓库定了几条硬规则，
全部由 `bash tools/check.sh` 强制检查，不靠自觉。

## 2. 铁律

1. **只改自己的路径。** 可改范围写在 `ownership.json` 的 `owners.<你的名字>` 里。
   守卫会按你的身份校验改动文件，越界直接拦。
2. **提交必须标注类型。** 见第 4 节，守卫会校验。
3. **跨模块只走事件或服务。** 不引用别的模块的内部文件。需要别人的能力：
   监听它发出的事件，或取用 `core/services.gd` 里登记的服务。
4. **契约层与核心层只读。** `core/`、`tools/`、根配置、`scenes/`、
   `tests/`（除 `tests/fakes/` 可用）只有总控能改。需要改动就写提案（`proposals/`）。
5. **数值不写死在代码里。** 半径、容量、伤害、波次这类内容放 `data/**/*.json`。
6. **改动要带测试。** 测试写在**你自己模块目录的 `test.gd`** 里，
   `bash tools/check.sh` 会自动发现并运行。
7. **模块清单要和源码一致。** `modules/<你>/module.json` 里声明的
   provides / requires / emits / subscribes 必须覆盖源码实际用到的，
   漏声明会报错。
8. **不要危险操作。** 不 `git push --force`、不删别人的分支、不改别人的目录。

## 3. 目录与负责人

| 路径 | 内容 | 谁能改 |
|---|---|---|
| `core/` | 事件/服务契约、总线、数据加载、主控、时钟、随机数、模块装载。**冻结区** | 总控 |
| `modules/<名字>/` | 一个玩法模块（实现 + `module.json` + `test.gd` + `MODULE.md`） | 该模块负责人 |
| `render/` | 3D 表现：占位体、场景构建、相机、光照 | 表现层负责人 |
| `scenes/` | 主场景与 HUD | 总控 |
| `data/` | 建筑、诡物、物品、地图、配置 JSON | 内容负责人 |
| `assets/` | 资产清单、风格参数、模型文件 | 美术负责人 |
| `worldbook/` | 小说设定速查 | 任何人（只增不改） |
| `tests/` | 总控的跨模块测试 + `testkit.gd` + `fakes/` | 总控 |
| `tools/` | 校验、守卫、脚手架、看板 | 总控 |
| `proposals/` | 契约变更提案 | 任何人 |
| `tasks/` | 任务单 | 总控 |

**模块目录是自包含的**：实现、清单、自测、说明都在 `modules/<名字>/` 里。
新增模块**不需要改 `scenes/`**——主场景通过 `ModuleLoader` 自动发现并装配。

## 4. 提交规范

```
<type>(<scope>): <描述>
```

| type | 用途 | scope 要求 |
|---|---|---|
| `module` | 模块功能改动 | 自己的节点名 |
| `fix` | 修 bug | 自己的节点名 |
| `data` | 只改数值与内容 | 自己的节点名 |
| `asset` | 只换美术资产 | 自己的节点名 |
| `global` | 总体修改（契约、核心、工具、文档） | **仅总控** |

例：`module(fire): 支持诡火熄灭后重新点燃`

## 5. 日常循环

```bash
# 读 AGENTS.md（这份）+ modules/<你>/MODULE.md + 你的任务单
bash tools/check.sh --fast     # 改之前先跑一遍，确认起点是绿的

# 改代码 / 改数据 / 补 test.gd / 同步 module.json

bash tools/check.sh --fast     # 快速自检
bash tools/check.sh            # 全量校验，必须全绿
git add -A
git commit -m "module(<你>): 描述"
git push origin agent/<你>
```

新增 `class_name` 脚本后要刷新类缓存（`check.sh` 会自动做）：
`godot --headless --path . --import`

## 6. 模块清单（module.json）

每个模块目录必须有 `module.json`，它是模块的"对外声明"：

```json
{
  "id": "fire",
  "name": "诡火",
  "entry": "fire.gd",
  "order": 20,
  "contract": "1.2",
  "provides": ["fire"],
  "requires": [],
  "emits": ["fire.fuelChanged", "fire.radiusChanged"],
  "subscribes": ["building.placed", "building.upgraded"],
  "data": ["data/buildings/fire.json"]
}
```

| 字段 | 含义 |
|---|---|
| `id` | 必须等于目录名 |
| `entry` | 模块主脚本（相对本目录） |
| `order` | 装配顺序，小的先装（被依赖的先装） |
| `contract` | 依赖的契约版本，见第 7 节 |
| `provides` | 你注册的服务（`core/services.gd` 里的名字） |
| `requires` | 你取用的服务 |
| `emits` / `subscribes` | 你发出 / 订阅的事件 |
| `data` | 你读的数据文件 |

**改了源码里的事件或服务，必须同步改这里。** 校验规则：
源码用到但没声明 → **报错**（别人可能因此踩坑）；
声明了但源码没用 → 警告（可能还没实现完）。

## 7. 契约版本

契约 = `core/events.gd` + `core/services.gd`，版本号在 `core/contract.gd`。

- 新增事件 / 服务 / 字段（向后兼容）→ 升 MINOR
- 删除或改字段含义（破坏性）→ 升 MAJOR

模块在 `module.json` 写 `"contract": "1.2"`，意思是"我需要 1.2 及以上，
且主版本必须相同"。别的 AI 升契约时，不兼容的模块会被立刻指出来。

## 8. 写测试

测试写在 `modules/<你>/test.gd`，第一行继承 testkit：

```gdscript
extends "res://tests/testkit.gd"

func _run() -> void:
	_test_xxx()

func _test_xxx() -> void:
	var game := make_game([FireModule.new()])
	check(game != null, "模块能装进 Game")
```

`make_game(mods, fakes, seed, cfg_overrides)` 构造一个干净的 Game：
- `mods`：要装的模块实例数组
- `fakes`：假服务 `{服务名: 对象}`，需要别的模块的能力时用
- `seed`：随机种子，固定它保证可复现
- `cfg_overrides`：覆盖配置 `{配置名: 内容}`

**测试不 import 别的模块。** 需要别的模块的能力就用 `tests/fakes/` 里的假实现：
`FakeFire` / `FakeMonsters` / `FakeEconomy`。

## 9. GDScript 的坑（都是实测踩出来的）

这几条不遵守会直接报错或静默出错，务必记住：

1. **读 JSON 必须显式声明类型。** `JSON.parse_string()` 返回 Variant，用 `:=` 推断会报
   `The variable type is being inferred from a Variant value`。
   正确：`var d: Dictionary = JSON.parse_string(raw)`

2. **JSON 里所有数字都是 float。** `1` 解析后是 `1.0`，`typeof()` 返回 `TYPE_FLOAT`。
   校验时用"是不是数值"判断，不要断言 int；取值后用 `float()` / `int()` 转换。

3. **lambda 按值捕获局部变量。** 回调里 `count += 1` 改的是副本，外部不变。
   要累积状态就用数组/字典（引用类型）：`var n: Array = [0]` 然后 `n[0] += 1`。

4. **lambda 不能用 `Array.has()` / `erase()` 找。** 循环里 `==` 有效，但 `has()` 找不到。
   事件总线的去重和取消订阅都手写遍历比较。

5. **lambda 里不能引用自己。** `var self_off: Callable` 再在回调里用它，拿到的不是同一个 Callable。
   要在回调里取消自己，用数组间接持有：`holder.append(h)`，回调里用 `holder[0]`。

6. **`--script` 模式下 autoload 全局名在编译期不可见。** `Bus` / `Data` / `Game` 这些名字在
   `--script` 跑测试时会报 `Identifier not found`。
   所以**模块里不要用 autoload 全局名**，统一走 `game.bus()` / `game.data()` / `game.service()`。

7. **节点进场景树之前不能调 `look_at()`。** 用 `look_at_from_position()`。

8. **浮点比较用 `is_equal_approx()`**，不要用 `==`。

9. **`game` 是 `Object` 类型，从它身上取东西必须显式写类型。**
   `var angle := game.rng.range_f(0.0, TAU)` 会报 `Cannot infer the type`。
   正确：`var angle: float = game.rng.range_f(0.0, TAU)`。
   同理 `game.call(...)` 的返回值也是 Variant，赋给变量要写类型。

10. **`step(dt)` 只推进一个逻辑步。** 想模拟 10 秒要循环调 100 次 `step(0.1)`，
    一次 `step(10.0)` 不是"推进 10 秒"。

11. **测试里不要在装配后调 `bus().reset()`。** 那会把模块自己注册的订阅一起清掉。
    要换干净环境就重新 `make_game()`。

12. **`--script` 模式的 `_initialize` 阶段场景树还没激活。**
    这时 `root.add_child(node)` 之后 `node.is_inside_tree()` 仍是 `false`，
    `get_tree()` 返回 null、主场景的 `_ready` 也不会被引擎调用。
    **所以主场景不能放进 `--script` 测试里。**

13. **`String.join()` 要的是 `PackedStringArray`。** 传 `Array[String]` 会被当成
    "是否为空"的判断，返回 bool 而不是字符串。

14. **`or` 对非布尔值返回 bool。** `name or "-"` 不会得到"空则取默认"，
    要显式写 `name if not name.is_empty() else "-"`。

## 10. 架构约定

- **模块不持有节点。** 纯逻辑，表现由 `render/` 订阅事件去做。这样模块能无头跑测试。
- **渲染只读。** `render/` 订阅事件、读世界状态，不写回任何游戏数据。
- **固定步长。** 逻辑按 10 Hz 推进（`project.godot` 的 `physics_ticks_per_second`），
  和渲染帧率解耦。模拟是确定性的，同种子同结果。
- **契约冻结。** 新事件/新服务要改 `core/events.gd` / `core/services.gd`，写提案。

## 11. 工具

| 命令 | 作用 |
|---|---|
| `bash tools/check.sh` | 全量校验（边界契约 + 核心 + 守卫 + 模块自测 + 集成 + 主场景冒烟） |
| `bash tools/check.sh --fast` | 快速校验（跳过集成与冒烟） |
| `bash tools/board.sh` | 协作看板：模块、兼容性、节点、任务单、提案 |
| `bash tools/board.sh --md` | 看板输出 Markdown |
| `bash tools/node.sh <分支> [check\|fast\|run\|smoke]` | 在独立工作区跑任意 git 节点 |
| `bash tools/node.sh --list` | 列出远程分支与已检出节点 |
| `bash tools/new_module.sh <名字> [中文名] [顺序]` | 模块脚手架（总控用） |

找不到 `godot` 时用环境变量指定：
`GODOT=/h/tools/godot/Godot_v4.5.1-stable_win64_console.exe bash tools/check.sh`

## 12. 遇到问题先看

- 想了解小说设定 → `worldbook/README.md`（按需只读一节，不要读原文）
- 想加数值 → `data/` 下对应 JSON + `core/data.gd` 的校验规则
- 想换模型 → `assets/manifest.json`（代码不用改）
- 校验失败 → 报错信息会指出具体文件与原因
- 不知道该改哪 → `bash tools/board.sh` 看模块与依赖关系
