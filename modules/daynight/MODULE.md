# 昼夜模块（daynight）

> 负责人：节点 `daynight`（分支 `agent/daynight`，可改路径 `modules/daynight/**`）

## 职责

按数据层配置把一天切成白昼 / 黄昏 / 永夜三个时段，切换时发出 `time.phaseChanged`。时段长度不写死在代码里。

## 对外接口

- **订阅事件** `time.tick`（core 每次推进都会发）。
- **发出事件** `time.phaseChanged`。
- **不注册服务**。其他模块想知道当前时段，读 `game.currentPhase()` 即可。

## 数据依赖

读 `data.config.daynight`：`dayLength`（一天的秒数）、`duskStart`、`nightStart`、`dawnStart`（一天内的进度分界点）。

## 常见改动位置

| 想改什么 | 改哪里 |
|---|---|
| 时段长度、分界点 | `data/config/daynight.json`（归 `data` 节点，改动要提申请） |
| 新增时段（比如"黎明"） | 先在 `contracts` 的 `DayPhase` 加枚举值（总控负责），再改 `src/daynight.ts` |
| 天气、雨季 | 新建独立模块 `weather`，不要塞进这里 |

## 边界（机器会检查，不要越过）

- 只改 `modules/daynight/**`。越界改动会被 `npm run check` 拦下，总控也不会合并。
- 不 import 其他模块，跨模块只走事件。
- 需要改 `contracts/`、`core/`、`data/`、`assets/` 或别的模块时，写一份 `proposals/<日期>-daynight-<主题>.md` 交给总控。

## 验证

```bash
npx vitest run modules/daynight   # 只跑本模块
npm run check                     # 提交前全量校验
```

## 提交

```bash
git commit -m "module(daynight): 描述"   # 模块修改
git commit -m "fix(daynight): 描述"      # 修 bug
```
