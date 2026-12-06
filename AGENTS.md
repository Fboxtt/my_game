# AGENTS.md —— 所有参与开发的 AI 必读

这个文件是**全局规则**。开工前读完这一页，再读你要负责的 `MODULE.md`，就够你干活了——不需要扫全仓库。

## 1. 项目是什么

《我在永夜打造庇护所》同人 3D 生存游戏（**Godot 4.5 + GDScript**）：逻辑是真 3D，相机角度固定（2.5D 观感）。核心玩法是「诡火光圈内安全、圈外死域」：守诡火、攒诡石、建防线、扛诡潮。

开发目标是**长期迭代**。为了省 token 和避免互相踩踏，仓库定了几条硬规则，都由 `bash tools/check.sh` 强制检查，不靠自觉。

## 2. 铁律

1. **只改自己的路径。** 可改范围写在 `ownership.json` 的 `owners.<你的名字>` 里。
2. **提交必须标注类型。** 见第 4 节。
3. **跨模块只走事件或服务。** 不引用别的模块的内部文件。需要别人的能力：监听它发出的事件，或取用 `core/services.gd` 里登记的服务。
4. **契约层与核心层只读。** `core/`、`tools/`、根配置、`scenes/`、`tests/` 只有总控能改。需要改动就写提案（`proposals/`）。
5. **数值不写死在代码里。** 半径、容量、伤害、波次这类内容放 `data/**/*.json`。
6. **改动要带测试。** 在 `tests/` 里补断言，跑 `bash tools/check.sh` 必须全绿。
7. **不要危险操作。** 不 `git push --force`、不删别人的分支、不改别人的目录。

## 3. 目录与负责人

| 路径 | 内容 | 谁能改 |
|---|---|---|
| `core/` | 事件/服务契约、总线、数据加载、主控、时钟、随机数。**冻结区** | 总控 |
| `modules/<名字>/` | 一个玩法模块 | 该模块负责人 |
| `render/` | 3D 表现：占位体、场景构建、相机、光照 | 表现层负责人 |
| `scenes/` | 主场景与 HUD | 总控 |
| `data/` | 建筑、诡物、物品、地图、配置 JSON | 内容负责人 |
| `assets/` | 资产清单、风格参数、模型文件 | 美术负责人 |
| `worldbook/` | 小说设定速查 | 任何人（只增不改） |
| `tests/` `tools/` | 测试与校验脚本 | 总控 |
| `proposals/` | 契约变更提案 | 任何人 |

## 4. 提交规范

```
<type>(<scope>): <描述>
```

| type | 用途 | 谁能用 |
|---|---|---|
| `module` | 模块功能改动 | 模块负责人 |
| `fix` | 修 bug | 任何人 |
| `global` | 总体修改（契约、核心、工具、文档） | **仅总控** |
| `data` | 只改数值与内容 | 内容负责人 |
| `asset` | 只换美术资产 | 美术负责人 |

例：`module(fire): 支持诡火熄灭后重新点燃`

## 5. 日常循环

```bash
godot --headless --path . --import   # 新增 class_name 脚本后必须先跑，生成类缓存
# 读 MODULE.md，按需读契约里相关的那几行
# 改代码 / 改数据
bash tools/check.sh --fast           # 快速自检
bash tools/check.sh                  # 全量校验
git add -A
git commit -m "module(<你>): 描述"
```

## 6. GDScript 的坑（都是实测踩出来的）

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

6. **`--script` 模式下 autoload 全局名在编译期不可见。** `Bus` / `Data` 这些名字在
   `--script` 跑测试时会报 `Identifier not found`。
   所以**模块里不要用 autoload 全局名**，统一走 `game.bus()` / `game.data()`。
   （`_initialize()` 阶段节点已挂载，但编译期不认名字。）

7. **节点进场景树之前不能调 `look_at()`。** 用 `look_at_from_position()`。

8. **浮点比较用 `is_equal_approx()`**，不要用 `==`。

9. **测试里不 import 别的模块。** 需要别的模块的能力，就在测试里写个假实现注册同名服务
   （见 `tests/modules_test.gd` 的 `FakeFire`）。

10. **测试里不要在装配后调 `bus().reset()`。** 那会把模块自己注册的订阅一起清掉。

11. **`game` 是 `Object` 类型，从它身上取东西必须显式写类型。**
    `var angle := game.rng.range_f(0, TAU)` 会报 `Cannot infer the type`。
    正确：`var angle: float = game.rng.range_f(0, TAU)`。
    同理 `game.call(...)` 的返回值也是 Variant，赋给变量要写类型。

12. **`--script` 模式的 `_initialize` 阶段场景树还没激活。**
    这时 `root.add_child(node)` 之后 `node.is_inside_tree()` 仍是 `false`，
    `get_node("/root/Bus")` 会报错、`get_tree()` 返回 null、主场景的 `_ready` 也不会被引擎调用。
    **所以主场景不能放进 `--script` 测试里。** 要测真实场景树，写成 `.tscn` 用
    `godot --headless --path . --fixed-fps 60 res://tests/main_smoke.tscn` 跑
    （`--fixed-fps` 让游戏时间快进，不等真实时间）。

13. **`check.sh` 会抓 `SCRIPT ERROR` / `Parse Error`。** Godot 遇到脚本编译错误时
    退出码仍可能是 0，只看退出码会让坏代码"通过"。别绕过这一步。

## 7. 架构约定

- **模块不持有节点。** 纯逻辑，表现由 `render/` 订阅事件去做。这样模块能无头跑测试。
- **渲染只读。** `render/` 订阅事件、读世界状态，不写回任何游戏数据。
- **固定步长。** 逻辑按 10 Hz 推进（`project.godot` 的 `physics_ticks_per_second`），
  和渲染帧率解耦。模拟是确定性的，同种子同结果。
- **契约冻结。** 新事件/新服务要改 `core/events.gd` / `core/services.gd`，写提案。

## 8. 遇到问题先看

- 想了解小说设定 → `worldbook/README.md`（按需只读一节，不要读原文）
- 想加数值 → `data/` 下对应 JSON + `core/data.gd` 的校验规则
- 想换模型 → `assets/manifest.json`（代码不用改）
- 校验失败 → 报错信息会指出具体文件与原因
