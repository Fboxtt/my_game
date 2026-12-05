# economy 模块

> 负责人：节点 `economy`（分支 `agent/economy`，可改路径 `modules/economy/**`）

## 职责

诡石经济与捕兽夹。两件事：

1. **资源账本**——诡石、食物、水的唯一入口。别的模块通过 `economy` 服务读写，每次变化发 `resource.changed`。
2. **捕兽夹**——原著里最有画面感的操作链：抛夹 → 等绳动 → 拉回光圈 → 补刀 → 刨尸得诡石。

这是诡石的主要来源。诡火燃料要靠它赚，所以这条链直接决定生存压力。

## 捕兽夹状态机

```
idle ──throwTrap──▶ waiting ──咬钩──▶ sprung ──reel──▶ reeled ──finish──▶ idle
                      └──超时落空──────────────────────────▶ idle
```

单向推进，每一步都发事件，UI 与渲染层据此表现。

## 对外接口

**注册服务**

- `economy`（`IEconomyService`）：`get(key)`、`add(key, amount)`、`spend(key, amount)`（余额不足返回 false 且不扣）、`canAfford(key, amount)`。
- `trap`（`ITrapService`）：`state`、`durability`、`throwTrap(origin, target)`、`reel()`、`finish()`（返回获得的诡石数）。

**订阅事件**

- `monster.killed`——击杀自动入账诡石。账本只认事件，不关心是谁杀的。

**发出事件**

- `resource.changed`——资源数量变化。
- `trap.thrown` / `trap.sprung` / `trap.reeled` / `trap.cleared` / `trap.expired`。

**取用服务**

- `fire`（`IFireService.isSafe`）——抛夹要求抛夹者在光圈内、落点在光圈外；补刀要求诡物已被拖进光圈（诡物怕光）。

## 数据依赖

读 `ctx.data.config.economy`（`data/config/economy.json`）：

| 字段 | 含义 |
|---|---|
| `startGuishi` | 开局诡石 |
| `trap.cost` | 每次抛夹消耗的诡石 |
| `trap.durability` | 夹子可捕获次数，用完即损坏 |
| `trap.minBiteDelay` / `maxBiteDelay` | 咬钩等待时间范围（秒） |
| `trap.maxWait` | 超过这个时间没咬钩就算落空 |
| `trap.reelTime` | 拉回光圈所需时间 |
| `trap.minThrowDistance` / `maxThrowDistance` | 抛掷距离范围（米） |
| `trappable` | 可被捕兽夹捕获的诡物种类 |

捕获收益读 `ctx.data.monsters[kind].guishi`。`trappable` 里列的种类必须在诡物表里存在，数据层加载时会校验。

## 常见改动位置

| 想改什么 | 改哪里 |
|---|---|
| 账本增减规则 | `src/economy.ts` 的 `economy` 对象 |
| 抛夹的合法性判定 | `src/economy.ts` 的 `throwTrap` |
| 咬钩、拉回、落空的时间逻辑 | `src/economy.ts` 的 `tick` |
| 补刀收益与耐久 | `src/economy.ts` 的 `finish` |
| 数值本身（造价、延迟、耐久） | `data/config/economy.json`（归 `data` 节点，改动要提申请） |
| 新增可捕获诡物 | `data/config/economy.json` 的 `trappable` + `data/monsters/` |
| 新增对外能力 | 先在 `contracts` 加接口（总控负责），再改 `src/index.ts` |

## 边界（机器会检查，不要越过）

- 只改 `modules/economy/**`。越界改动会被 `npm run check` 拦下，总控也不会合并。
- 不 import 其他模块，**测试里也不行**。需要别的模块的能力时，在测试里写一个假实现注册同名服务（见 `tests/economy.test.ts` 的 `createFakeFire`）。
- 数值属于数据层，不在这里写死。
- 需要改 `contracts/`、`core/`、`data/`、`assets/` 或别的模块时，写一份 `proposals/<日期>-economy-<主题>.md` 交给总控。

## 验证

```bash
npx vitest run modules/economy   # 只跑本模块
npm run check                    # 提交前全量校验
```

## 提交

```bash
git commit -m "module(economy): 描述"   # 模块修改
git commit -m "fix(economy): 描述"      # 修 bug
```
