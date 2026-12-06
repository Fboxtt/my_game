# MODULE：诡王与天灾（boss）

## 干什么

按夜数投放诡王（Boss）：远程能量弹打玩家、死亡时分裂小怪；雨天放弹更快。
诡王本体走 `monsters.spawn()`，本模块只持有 id 与计时，不改诡物核心。

## 对外能力

服务名：`boss`

| 方法 | 作用 |
|---|---|
| `alive_count() -> int` | 当前存活诡王数 |
| `boss_ids() -> Array[String]` | 存活诡王 id 列表 |
| `current_night() -> int` | 当前夜数 |
| `is_boss(id) -> bool` | 某 id 是否是诡王 |

## 发出的事件

| 事件 | 载荷 | 什么时候 |
|---|---|---|
| `boss.spawned` | `{id, kind, pos, night}` | 诡王登场 |
| `boss.bolt` | `{id, targetId, pos, damage}` | 能量弹命中玩家 |
| `boss.split` | `{id, childIds, pos}` | 诡王死亡分裂 |

## 订阅的事件

| 事件 | 做什么 |
|---|---|
| `night.started` | 按 `firstNight` / `intervalNights` 决定是否投放诡王 |
| `monster.killed` | 若死者是诡王，分裂小怪 |
| `phase.changed` | 天亮清空诡王列表 |

## 数据依赖

- `data/config/boss.json`：登场夜数、放弹间隔/伤害/射程、分裂数量、雨天倍率
- `data/monsters/ghost_king.json`：诡王本体属性（tier 5，需高阶诡火才挡得住）
- 取用服务：`monsters`（spawn / ids / pos_of）、`player`（position / is_dead / damage）、
  `fire`（pos_of）、`weather`（kind_of）

## 关键规则

1. 第 `firstNight` 夜起，每隔 `intervalNights` 夜出一只；同一夜不重复生成。
2. 能量弹有射程限制，超范围不放；雨天按 `rainFireRateMul` 加快放弹。
3. 诡王死亡时分裂 `splitCount` 只 `splitKind` 小怪，围绕死亡位置散开。
4. 天亮后诡王列表清空（本体撤退由 monsters 模块处理）。

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| 改登场夜数/放弹频率 | `data/config/boss.json` |
| 改诡王血量与品级 | `data/monsters/ghost_king.json` |
| 加新技能 | 本模块 `tick()` + 新事件（走提案升契约） |
