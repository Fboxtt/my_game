# 提案 002：异宝掉落与品级（任务 08）

由总控（`integration`）在 `agent/integration` 分支实现，对应路线图任务 08。

## 背景

`worldbook/06-资源与物品.md` 给出了现成的稀有度体系：白→绿→蓝→黄→紫→红→七彩。
击杀目前只产出诡石，缺少"掉落—鉴定—变现"的战利品循环。新增独立的 `loot` 模块，
只订阅 `monster.killed`，不修改 monsters / economy 的内部逻辑。

## 新增事件（向后兼容 → 契约 MINOR 升至 1.4）

| 事件 | 载荷 | 归属 | 用途 |
|---|---|---|---|
| `loot.dropped` | `{id, itemId, name, grade, monsterKind, pos}` | loot | 掉落播报与表现层反馈 |

## 新增服务（向后兼容）

| 服务 | 归属 | 提供方 | 用途 |
|---|---|---|---|
| `loot` | loot | `modules/loot` | 背包查询、出售异宝换诡石 |

## 接口约定

- `loot`：`items()` / `count()` / `count_by_grade(grade)` / `best_grade()` / `sell(item_id)`。
- 掉落概率与品级权重来自 `data/config/loot.json`，用 `game.rng` 抽取，同种子可复现。
- `sell()` 按品级基础价入账，走 `economy.add()`；不直接改经济模块字段。

## 兼容影响

现有模块声明 `1.3`，新模块声明 `1.4`；MAJOR 相同且要求 MINOR 不高于当前，
旧模块无需改动。主场景新增一行 HUD 与一条掉落提示，订阅 `loot.dropped`。
