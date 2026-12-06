# 任务：寻路

- **节点**：`nav`（新建模块）
- **可改路径**：`modules/nav/**`、`data/maps/**`
- **契约版本**：依赖 `1.2`
- **优先级**：高（阶段一）

## 背景

现在角色和诡物都是**直线移动**，会直接穿过岩石格。地图里的 `#`（岩石）
和 `~`（裂缝）形同虚设——`data/maps/site37.json` 的 `legend` 里
已经标了 `walkable: false`，但没人读它。

这让地图设计失去意义，也让"诡物从哪来、往哪绕"没有策略性。

## 目标

1. 实现 `nav` 服务：给定起点终点，返回绕开不可通行格的路径。
2. 角色移动沿路径走（不再是直线）。
3. 诡物趋光也沿路径走。
4. 飞行诡物（`altitude > 0`，如肉虫诡）**不受地形限制**——它们会飘。

## 约束

- 只改 `modules/nav/**` 与 `data/maps/**`。
- 但要接入 `player` 和 `monsters`——**那是别人的路径**。
  做法：你的模块提供 `nav` 服务，**写提案**说明需要 `player` / `monsters`
  接入，由总控合并时协调；或者在任务单回复里说明接入点，让对应负责人改。
- 地图是字符网格（`rows` + `legend`），`cellSize` 是每格边长。
  地图中心在世界原点（与 `render/scene_builder.gd` 的摆法一致）。
- 寻路必须是确定性的：同输入同输出。**不要用随机数打破平局**，
  或者只用 `game.rng`。
- 数值（最大搜索步数、是否允许斜走）放 `data/config/nav.json`。

## 参考

- 地图格式：`data/maps/site37.json`（`rows` / `legend` / `cellSize`）
- 已有实现：`modules/waves/waves.gd` 的 `_clamp_to_map()` 演示了
  怎么把世界坐标换算成地图范围
- 场景构建：`render/scene_builder.gd`（地图中心在原点的摆法）
- 角色：`modules/player/MODULE.md`（`move_to` / `position`）
- 诡物：`modules/monsters/MODULE.md`（趋光移动逻辑）

## 建议的服务接口

| 方法 | 作用 |
|---|---|
| `find_path(from, to) -> Array[Vector3]` | 返回路径点（含终点）。不可达返回空数组 |
| `is_walkable(pos) -> bool` | 该位置是否可通行 |
| `nearest_walkable(pos) -> Vector3` | 最近的可通行点（目标落在岩石上时用） |
| `cell_of(pos) -> Vector2i` | 世界坐标 → 格子坐标 |
| `center_of(cell) -> Vector3` | 格子坐标 → 世界坐标（格子中心） |

## 关键规则

1. **服务名要先在 `core/services.gd` 登记**（写提案）。
2. **不可达时不要崩**：返回空数组，调用方决定怎么办
   （角色停在原地，诡物原地等）。
3. **目标落在不可通行格上**：用 `nearest_walkable()` 找替代点，
   不要直接返回空——玩家点岩石时角色应该走到岩石旁边。
4. **路径要平滑**：格子路径直接走会有锯齿感，可以做一次视线拉直
   （从当前点尽量直连到更远的路径点）。这是纯表现优化，不影响逻辑正确性。
5. **飞行单位绕过寻路**：`altitude > 0` 的诡物直接直线飞。
6. **性能**：地图现在 16×16，但任务 15 会做大地图。
   用 A* + 合理的启发函数，别写 O(n²) 的暴力搜索。

## 验收

```bash
bash tools/check.sh --fast
bash tools/check.sh           # 必须全绿
```

额外验收条件：

- `modules/nav/test.gd` 覆盖：直线可达、需绕行、不可达、起点在岩石上、
  终点在岩石上、地图边界外、飞行单位不受限。
- 同输入两次调用返回相同路径（确定性）。
- 现有测试全绿——注意 `monsters` 的趋光测试断言了"1 秒走 2.2 米"，
  接入寻路后路径长度会变，**那些断言需要相应调整**（这是预期内的，
  改完在任务单里说明）。

## 提交

```bash
git add -A
git commit -m "module(nav): 网格寻路服务"
git push origin agent/nav
```

## 备注

接入 `player` / `monsters` 会改变现有测试的数值断言。
建议分两步：先只做 `nav` 服务和它自己的测试（不改别人），
合并后由总控统一接入——这样冲突面最小。
