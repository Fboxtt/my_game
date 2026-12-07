# MODULE：诡物（monsters）

## 干什么

诡物的生成、趋光移动、光圈灼烧、攻击诡火、死亡结算、天亮撤退。

核心规则（来自原著）：**诡物怕光**。夜里从圈外扑向诡火，进光圈被灼烧，
贴上诡火就抽它的燃料。

## 对外能力

服务名 `monsters`（见 `core/services.gd`）：

| 方法 | 作用 |
|---|---|
| `spawn(kind, pos) -> String` | 生成一只，返回 id。种类不存在返回 `""`。y 会换成该种类的 `altitude` |
| `count() -> int` | 当前存活数量 |
| `ids() -> Array[String]` | 所有存活 id |
| `pos_of(id) -> Vector3` | 位置（不存在返回原点） |
| `kind_of(id) -> String` | 种类（不存在返回 `""`） |
| `state_of(id) -> String` | `walk` / `attack`（不存在返回 `""`） |
| `hp_of(id) -> float` | 当前生命（不存在返回 0） |
| `light_suppress_of(id) -> float` | 当前受诡火压制强度 0~1；熄火或离开光圈归 0 |
| `attack_mul_of(id) -> float` | 当前攻击伤害倍率 |
| `move_mul_of(id) -> float` | 当前移动速度倍率 |
| `attack_interval_of(id) -> float` | 当前攻击间隔（秒），越大攻频越低 |
| `clear(reason)` | 清场，不算击杀、不给诡石 |

## 发出的事件

| 事件 | 载荷 | 什么时候 |
|---|---|---|
| `monster.spawned` | id, kind, pos | 生成时 |
| `monster.killed` | id, kind, pos, guishi | 被光圈烧死。经济模块据此入账 |
| `monster.removed` | id, reason | 天亮撤退（`dawn`）或清场，不给诡石 |

## 订阅的事件

| 事件 | 做什么 |
|---|---|
| `phase.changed` | 阶段变成白昼时全部撤退（`clear("dawn")`） |

## 数据依赖

- `data/config/combat.json`：`lightBurnPerSec`（光圈每秒灼烧）、`attackRange`（贴上诡火的距离）、`fireDrainPerSec`（每秒抽多少燃料）
- `data/monsters/*.json`：`hp` / `speed` / `guishi` / `altitude`
- 取用服务：`fire`（安全判定、诡火位置、抽燃料）

## 关键规则

1. **先灼烧再移动**：每步先判是否在光圈内，掉血致死就结算，否则再走。
2. **贴上诡火就抽燃料**：水平距离 ≤ `attackRange` 时进入 `attack` 状态，
   每秒抽 `fireDrainPerSec` 燃料，同时继续被灼烧。
3. **诡火压制**：光圈内按 `亮度 / 品级` 削弱怪的攻击伤害、移速、攻频，抽燃料/扑火也按同一倍率下降；
   这是削弱而不是秒杀，熄火后压制立刻归零、怪仍活着。`attackInterval` 与三个 `lightSuppress*Mul`
   在 `data/config/combat.json` 配置。
4. **选最近且亮着的诡火**：目标火熄灭后下一轮自动改选。
5. **光圈太小时烧不到贴身的诡物**：半径随燃料线性收缩，一旦缩到比 `attackRange` 还小，
   贴上来的诡物就站在圈外抽燃料、不掉血。**所以入夜前必须把火喂饱**——这是核心压迫感来源。
6. **天亮撤退不给诡石**：只有被烧死才结算。
7. **不寻路**：直线走向目标，会穿过岩石格。

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| 调灼烧/攻击距离/抽燃料速度 | `data/config/combat.json` |
| 加新诡物 | `data/monsters/` 加 JSON + `assets/manifest.json` 加资产 |
| 让某种诡物更怕光/更耐烧 | `monsters.gd` 读 `lightBurnMul`（目前未做） |
| 加诡物攻击玩家 | 新事件 + `tick()` 里加分支（要写提案） |

## 边界

- 只改 `modules/monsters/**`。越界会被 `tools/check.gd` 拦下。
- 不引用别的模块的内部文件。跨模块只走事件或 `core/services.gd` 登记的服务。
- **不用 autoload 全局名（`Bus`/`Data`）**——`--script` 模式下编译期不认。用 `game.bus()` / `game.data()`。
