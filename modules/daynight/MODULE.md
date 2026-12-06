# MODULE：昼夜（daynight）

## 干什么

推进游戏时钟，切换白昼 / 黄昏 / 永夜三阶段，发阶段事件。

## 对外能力

**不提供服务。** 其他模块通过两种方式感知昼夜：
1. 监听它发的事件
2. 直接读 `game.clock`（`Clock` 实例：`day`、`progress`、`phase()`、`is_night()`、`seconds_until_night()`）

## 发出的事件

| 事件 | 载荷 | 什么时候 |
|---|---|---|
| `phase.changed` | phase, day | 阶段切换（phase 是 `day`/`dusk`/`night`） |
| `day.started` | day | 跨天 |
| `night.started` | day | 进入夜晚 |

## 订阅的事件

无。纯驱动型模块。

## 数据依赖

- `data/config/daynight.json`：`dayLength`、`duskStart`、`nightStart`、`dawnStart`
- 校验规则：`duskStart < nightStart < dawnStart`（`core/data.gd` 里查）

## 关键规则

1. **阶段按进度判定**：`progress < duskStart` 是白昼，`duskStart ~ nightStart` 是黄昏，`nightStart ~ dawnStart` 是夜晚，之后到下次白昼前算白昼。
2. **跨天时进度归零**、day 加一。
3. **只发变化**：阶段没变不发事件。

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| 调一天多长、阶段分界 | `data/config/daynight.json` |
| 调夜晚光照表现 | `scenes/main.gd` 的 `_update_lighting()` |
| 加天气（雨季） | 新建 `modules/weather/`，订阅 `phase.changed` |

## 边界

- 只改 `modules/daynight/**`。
- 不引用别的模块的内部文件。
- 不用 autoload 全局名，用 `game.bus()` / `game.data()`。
