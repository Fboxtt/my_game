# MODULE：玩家角色（player）

## 干什么

只管"人在哪、往哪走"。不做寻路、不碰节点、不发事件——位置是高频状态，
渲染层每帧读 `position()` 画出来就行。

## 对外能力

服务名 `player`（见 `core/services.gd`）：

| 方法 | 作用 |
|---|---|
| `position() -> Vector3` | 当前位置 |
| `move_to(target) -> bool` | 设移动目标。已在该点返回 false |
| `stop()` | 立刻停下 |
| `is_moving() -> bool` | 是否在走 |
| `target_pos() -> Vector3` | 当前移动目标 |
| `is_safe() -> bool` | 是否在诡火光圈内（取用 `fire` 服务） |
| `place(pos)` | 直接摆位（开局用），会清掉移动状态 |
| `move_speed() -> float` / `get_asset_id() -> String` | 配置查询 |

## 发出的事件

无。位置每帧都变，走事件总线没有意义。

## 订阅的事件

无。

## 数据依赖

- `data/config/player.json`：`speed`（米/秒）、`assetId`（角色模型）
- 通过 `game.data().call("cfg", "player")` 读，不写死数值

## 关键规则

1. **只在水平面移动**：目标点的 y 会被忽略，角色贴地。
2. **不会走过头**：一步比剩余距离大时，正好停在目标点上，不来回抖。
3. **不寻路**：直线走向目标，会穿过岩石格。寻路是以后的事。

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| 调移动速度 | `data/config/player.json` 的 `speed` |
| 换角色模型 | `data/config/player.json` 的 `assetId` + `assets/manifest.json` |
| 加体力/负重 | 新字段进 `player.json`，逻辑加在 `tick()` |
| 加寻路 | `tick()` 里把"直线插值"换成寻路结果 |

## 边界

- 只改 `modules/player/**`。越界会被 `tools/check.gd` 拦下。
- 不引用别的模块的内部文件。跨模块只走事件或 `core/services.gd` 登记的服务。
- **不用 autoload 全局名（`Bus`/`Data`）**——`--script` 模式下编译期不认。用 `game.bus()` / `game.data()`。
