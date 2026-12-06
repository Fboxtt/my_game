# MODULE：诡石经济与捕兽夹（economy）

## 干什么

两件事：**诡石账本**（唯一的货币）和**捕兽夹**（原著里最有画面感的操作）。

## 对外能力

### 服务 `economy`

| 方法 | 作用 |
|---|---|
| `get_guishi() -> float` | 当前诡石 |
| `add(amount)` | 增加（负数无效） |
| `spend(amount) -> bool` | 花费。余额不足返回 false 且不扣 |
| `can_afford(amount) -> bool` | 是否买得起 |

### 服务 `trap`

| 方法 | 作用 |
|---|---|
| `state() -> String` | `idle` / `waiting` / `sprung` / `reeled` |
| `durability() -> int` | 剩余耐久 |
| `throw_trap(from, to) -> bool` | 抛夹。from 须在光圈内，to 须在光圈外。免费 |
| `replace() -> void` | 免费换新夹子（补满耐久） |
| `reel() -> bool` | 拉回。只能在咬钩后 |
| `finish() -> bool` | 补刀刨尸。只能在拉回完成后，与光圈无关 |

## 捕兽夹状态机

```
idle →(throw_trap) waiting →(咬钩) sprung →(reel) reeled →(finish) idle
```

- **抛夹**：人必须在光圈内、落点必须在光圈外（往圈里抛没意义）、距离在 1~8 米内；**免费**，不扣诡石
- **咬钩**：随机延迟 6~14 秒，从 `trappable` 里随机挑一种诡物
- **超时**：从抛夹起算超过 `maxWait`（30 秒）落空，发 `trap.expired{reason:"timeout"}`
- **拉回**：诡物沿直线从落点拖向起点，耗时 `reelTime`（1.5 秒）
- **补刀**：必须拉回完成（拖到手边），与光圈无关。得诡石、耐久 -1
- **耐久**：落空不损，咬钩后补刀才损。耗尽发 `trap.expired{reason:"worn"}` 并**自动免费换新**

## 发出的事件

| 事件 | 载荷 |
|---|---|
| `resource.changed` | key, value, delta |
| `trap.thrown` | id, from, to |
| `trap.sprung` | id, monsterKind |
| `trap.reeled` | id, pos |
| `trap.cleared` | id, guishi |
| `trap.expired` | id, reason（`timeout` / `worn` / `empty`） |
| `monster.killed` | id, kind, pos, guishi（补刀时发，id 固定为 `trap_prey`） |

## 订阅的事件

| 事件 | 做什么 |
|---|---|
| `monster.killed` | 入账诡石（跳过 id 为 `trap_prey` 的，避免重复） |

## 数据依赖

- `data/config/economy.json`：`startGuishi`、`trap.*`（cost/durability/咬钩延迟/maxWait/reelTime/抛掷距离）、`trappable`
- `data/monsters/*.json` 的 `guishi`：补刀收益
- 校验规则：`trappable` 里的诡物必须存在于诡物表

## 关键规则

1. **入账由 `finish()` 直接负责**，不是靠监听自己的 `monster.killed`——否则会因 id 是 `trap_prey` 被跳过，一分钱拿不到（这个 bug 踩过）。
2. **超时判定必须在咬钩延迟之前**，独立计时 `_wait_elapsed`。否则延迟走完时必然咬钩，超时永远不触发（这个 bug 也踩过）。
3. **数值事实**：夹子免费、猴头鬼收益 1 —— 捕兽夹是小说里的普通人力机械，每轮**净赚 1**，损坏自动换新。真正的大头收入仍靠诡潮击杀和农田。这条已写进 `tests/integration_test.gd`，别误调。

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| 调造价/耐久/咬钩延迟/抛掷距离 | `data/config/economy.json` |
| 加可捕获诡物 | `data/config/economy.json` 的 `trappable` + `data/monsters/` 加定义 |
| 改收益 | `data/monsters/*.json` 的 `guishi` |
| 改状态机 | `economy.gd` 的 `tick()` / `throw_trap` / `reel` / `finish` |

## 边界

- 只改 `modules/economy/**`。
- 不引用别的模块的内部文件。取诡火能力用 `game.service(Services.FIRE)`。
- 不用 autoload 全局名，用 `game.bus()` / `game.data()`。
- **测试里不 import 真 fire 模块**——写假实现（见 `tests/modules_test.gd` 的 `FakeFire`）。
