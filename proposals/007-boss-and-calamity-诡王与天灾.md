# 提案 007：Boss 与天灾（任务 13）

由总控（`integration`）在 `agent/integration` 分支实现。

## 新增事件与服务（向后兼容 → 契约 MINOR 升至 1.8）

| 类别 | 名称 | 载荷 / 用途 |
|---|---|---|
| 事件 | `boss.spawned` | `{id, kind, pos, night}`，诡王登场 |
| 事件 | `boss.bolt` | `{id, targetId, pos, damage}`，能量弹命中玩家 |
| 事件 | `boss.split` | `{id, childIds, pos}`，诡王死后分裂 |
| 服务 | `boss` | 查询诡王状态、存活数量、当前夜数 |

## 规则

- `boss` 模块订阅 `night.started`：达到 `data/config/boss.json` 的 `firstNight` 后，
  每 `intervalNights` 夜生成一只诡王，走 `monsters.spawn()`，不自己持有诡物。
- 诡王是独立怪物种类（`data/monsters/ghost_king.json`），品级高（tier 5），
  只有 5 级诡火（或 3 级火 + 装备加成）的亮度才挡得住——给高阶火一个存在的理由。
- 诡王每 `boltInterval` 秒对玩家放一次能量弹，走 `player.damage()`；
  天灾联动：雨天按 `weather.speed_mul` 加快放弹频率。
- 诡王死亡（`monster.killed`）时分裂出 `splitCount` 只小诡物，仍走 `monsters.spawn()`。
- 天亮（`phase.changed` 到白天）时清场，由 monsters 模块既有的撤退逻辑处理。
- 数值全部数据驱动：`data/config/boss.json` + `data/monsters/*.json`。

## 兼容影响

- 新增事件与服务向后兼容，1.7 模块无需改动。
- 诡物核心不改，Boss 用现有 `monsters.spawn` / `player.damage` 服务接口。
- 主场景 HUD 增加诡王数量显示（总控负责）。
