# MODULE：诡潮（waves）

## 干什么

夜里按波次放出诡物，天亮收波。只管调度，不持有诡物——生成走 `monsters` 服务。

## 对外能力

服务名 `waves`（见 `core/services.gd`）：

| 方法 | 作用 |
|---|---|
| `is_active() -> bool` | 当前是否有波次在跑 |
| `current_wave() -> int` | 当前波次号（= 第几夜） |
| `total_count() -> int` | 本波计划总数 |
| `pending_count() -> int` | 还没放出来的数量 |
| `spawned_count() -> int` | 已经放出来的数量 |

## 发出的事件

| 事件 | 载荷 | 什么时候 |
|---|---|---|
| `wave.started` | wave, count | 入夜开波 |
| `wave.ended` | wave, survived | 收波。`survived` = 收波时是否还有诡火亮着 |

## 订阅的事件

| 事件 | 做什么 |
|---|---|
| `night.started` | 开波，数量按天数算 |
| `phase.changed` | 离开永夜就收波（剩下的不再放） |

## 数据依赖

- `data/config/waves.json`：`firstWaveCount` / `countPerWave` / `maxCount` / `spawnInterval` / `spawnDistance` / `spawnMargin` / `kinds` / `mapId`
- 取用服务：`monsters`（生成）、`fire`（找亮着的诡火、读半径）

## 关键规则

1. **数量随天数递增**：`firstWaveCount + countPerWave × (夜数 - 1)`，封顶 `maxCount`。
2. **第一只立刻出**，之后每 `spawnInterval` 秒一只。
3. **落点保证在光圈外**：`max(spawnDistance, 半径 + spawnMargin)`，火越大诡物来得越远。
4. **落点夹回地图内**：超出地图边界的部分按 `spawnMargin` 收回来。
   地图已扩到 64×64 米，3 级火（半径 25）落点距中心 27 米、按 `spawnMargin=2` 收到
   30 米以内，仍在光圈外——旧的"地图装不下"限制已解除。
5. **两种收波**：离开永夜；或放完且场上死光（提前收波）。
6. **诡火全灭时放不出怪**：波次挂着等天亮，收波时 `survived = false`。

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| 调每夜数量/间隔/出怪距离 | `data/config/waves.json` |
| 换出怪种类 | `data/config/waves.json` 的 `kinds` |
| 加 Boss 波 | `waves.json` 加波次表 + `_count_for()` 改成查表 |
| 加出怪预警 | 订阅 `wave.started` 在表现层做 |

## 边界

- 只改 `modules/waves/**`。越界会被 `tools/check.gd` 拦下。
- 不引用别的模块的内部文件。跨模块只走事件或 `core/services.gd` 登记的服务。
- **不用 autoload 全局名（`Bus`/`Data`）**——`--script` 模式下编译期不认。用 `game.bus()` / `game.data()`。
