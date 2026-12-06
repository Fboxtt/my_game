# MODULE：诡火（fire）

## 干什么

诡火是玩法的中心：**光圈内安全，圈外死域**。管安全圈、燃料消耗、升级。

## 对外能力

服务名 `fire`（见 `core/services.gd`）：

| 方法 | 作用 |
|---|---|
| `is_safe(pos) -> bool` | 某位置是否在任意光圈内（只比水平距离，光圈是地面圆） |
| `add_fuel(fire_id, amount) -> float` | 加燃料，超出容量丢弃，返回实际加入量。能重新点燃已熄灭的 |
| `drain_fuel(fire_id, amount) -> float` | 抽走燃料（诡物攻击用），归零则熄灭，返回实际抽走的量 |
| `radius_of(fire_id) -> float` | 当前安全半径，熄灭返回 0 |
| `fuel_of` / `capacity_of` / `is_alive` / `level_of` / `pos_of` | 状态查询 |
| `upgrade(fire_id, new_level) -> bool` | 升级。等级不高于当前则无效 |
| `fire_ids() -> Array[String]` | 所有诡火 id |

## 发出的事件

| 事件 | 载荷 | 什么时候 |
|---|---|---|
| `fire.fuelChanged` | fireId, fuel, capacity | 燃料变化 |
| `fire.radiusChanged` | fireId, radius | 半径变化超过 0.01 米 |
| `fire.extinguished` | fireId | 燃料耗尽熄灭 |
| `building.upgraded` | id, defId, level | 升级成功（自己发，别的模块可监听） |

## 订阅的事件

| 事件 | 做什么 |
|---|---|
| `building.placed` | defId 是 `fire` 时放置一座 |
| `building.upgraded` | defId 是 `fire` 时升级（等级低于当前则忽略，防回退） |

## 数据依赖

- `data/buildings/fire.json`：各级 `radius` / `capacity` / `burnPerSec` / `cost`，以及 3 个升级词条
- 通过 `game.data().call("building_stats", "fire", level)` 读，不写死数值

## 关键规则

1. **半径随燃料线性收缩**：`radius = fullRadius × (fuel / capacity)`。燃料越少光圈越小，制造压迫感。
   副作用：光圈缩到比诡物攻击距离（`combat.json` 的 `attackRange`）还小时，贴上来的诡物烧不掉——
   所以入夜前要把火喂饱。
2. **升级保留燃料比例**：避免升级瞬间光圈跳变。
3. **熄灭后可重燃**：`add_fuel` 会把 `alive` 置回 true。
4. **`drain_fuel` 与 `add_fuel` 相对**：前者是诡物破坏，后者是玩家续命。已熄灭时抽不动。

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| 调半径/容量/燃烧速度 | `data/buildings/fire.json` |
| 加一级诡火 | `data/buildings/fire.json` 的 `levels` 加一项 |
| 加升级词条 | `data/buildings/fire.json` 的 `upgradeOptions`（词条效果的执行还没做） |
| 改收缩曲线 | `fire.gd` 的 `tick()` |

## 边界

- 只改 `modules/fire/**`。越界会被 `tools/check.gd` 拦下。
- 不引用别的模块的内部文件。跨模块只走事件或 `core/services.gd` 登记的服务。
- **不用 autoload 全局名（`Bus`/`Data`）**——`--script` 模式下编译期不认。用 `game.bus()` / `game.data()`。
