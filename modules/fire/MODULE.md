# 诡火模块（fire）

> 负责人：节点 `fire`（分支 `agent/fire`，可改路径 `modules/fire/**`）

## 职责

管理诡火的安全圈、燃料消耗、升级与熄灭。这是全游戏的核心机制：诡火光圈内安全，圈外是死域。

## 对外接口

- **注册服务** `fire`（接口见 `contracts/src/services.ts` 的 `IFireService`）：`isSafe(pos)`、`addFuel(id, amount)`、`radiusOf(id)`。
- **订阅事件** `building.placed`、`building.upgraded`、`building.destroyed`（`defId === 'fire'` 时接管）。
- **发出事件** `fire.fuelChanged`、`fire.radiusChanged`、`fire.extinguished`。

## 数据依赖

读 `data.buildings.fire`（建筑表里的 `fire` 条目）。等级数值来自 `levels[].stats`：

| stats 键 | 含义 |
|---|---|
| `radius` | 安全半径（米） |
| `capacity` | 燃料上限（诡石） |
| `burnPerSec` | 每秒消耗的燃料 |

## 常见改动位置

| 想改什么 | 改哪里 |
|---|---|
| 燃料消耗曲线、熄灭规则 | `src/fire.ts` 的 `tick` |
| 升级时如何应用新数值 | `src/fire.ts` 的 `applyLevel` |
| 数值本身（半径、容量、消耗） | `data/buildings/fire.json`（归 `data` 节点，改动要提申请） |
| 新增对外能力 | 先在 `contracts` 加接口（总控负责），再改 `src/index.ts` |

## 边界（机器会检查，不要越过）

- 只改 `modules/fire/**`。越界改动会被 `npm run check` 拦下，总控也不会合并。
- 不 import 其他模块。需要别的模块的能力：监听它发出的事件，或取用契约层登记的服务。
- 数值属于数据层，不在这里写死。
- 需要改 `contracts/`、`core/`、`data/`、`assets/` 或别的模块时，写一份 `proposals/<日期>-fire-<主题>.md` 交给总控。

## 验证

```bash
npx vitest run modules/fire   # 只跑本模块
npm run check                 # 提交前全量校验
```

## 提交

```bash
git commit -m "module(fire): 描述"   # 模块修改
git commit -m "fix(fire): 描述"      # 修 bug
```
