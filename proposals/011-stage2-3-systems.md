# 提案 011 —— 阶段二/三系统：立体防线、多站点、成长与势力

- 状态：已登记（契约 1.11）
- 提出：integration
- 目标：把 `docs/WORLD_AND_ROADMAP.md` 第 6.2 / 6.3 节与 `docs/CONTENT_PROGRESS.md` 第 17~20 项落成可玩系统。

## 新增服务（4）

| 服务 | 模块 | 职责 |
|---|---|---|
| `defense` | `modules/defense` | 城墙阻挡寻路、绞肉机范围杀伤、塔楼贴墙高度加成 |
| `sites` | `modules/sites` | 站点切换、旅行冷却、站点倍率（诡石/怪量/燃料） |
| `progression` | `modules/progression` | 修行吸收（永久属性）、守夜人向后看（寿命代价）、职能学习 |
| `faction` | `modules/faction` | 家族上缴与监军声望、商会情报与悬赏 |

## 新增事件（9）

| 事件 | 载荷 | 归属 |
|---|---|---|
| `defense.grinder` | id, pos, count | defense |
| `site.arrived` | siteId, name, day | sites |
| `progression.cultivated` | stat, value, cost | progression |
| `progression.lookedBack` | usesLeft, hpCost | progression |
| `progression.roleLearned` | role | progression |
| `faction.tributePaid` | amount, day | faction |
| `faction.reputationChanged` | value, delta | faction |
| `faction.intelBought` | kind, cost | faction |
| `faction.bountyClaimed` | monsterKind, reward | faction |

## 既有模块的配合改动

- `nav`：`set_blocked(pos, blocked)`，寻路把城墙格视为不可通行。
- `player`：`add_bonus/bonus_of`、`drain_max_hp`，供修行与守夜人使用。
- `waves`：`preview_next(n)` 给向后看/商会情报用；放怪数量乘站点 `monsterMul`。
- `economy`：击杀诡石乘站点 `guishiMul`。
- `fire`：燃料消耗乘站点 `fuelBurnMul`。
- `build`：贴墙箭塔伤害乘 `defense.tower_bonus_at(pos)`。

## 设计取舍

1. **不做人类等级**：按 `WORLD_AND_ROADMAP.md` 2.1，成长只有词条/永久属性与职能，诡物 tier 仍是唯一"等级"。
2. **寿命 = HP 上限**：守夜人向后看永久扣 20 点 HP 上限，每局 3 次，与永久加 HP 的修行反向制衡。
3. **多站点不复制整套基地**：共享诡石/背包/蓝图，站点只提供倍率与独立访问记录；避免存档里维护多份建筑/诡火状态。
4. **城墙走 nav 阻挡而不是剧情锁**：玩家自己围出防线，绞肉机负责在墙外收人头。
5. **势力只做站点上层**：家族上缴、监军目击、商会情报与悬赏；大陆战争/多文明仍属纯背景，不写码。
