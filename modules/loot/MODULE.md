# loot · 异宝掉落与品级

按 `worldbook/06-资源与物品.md` 的白→绿→蓝→黄→紫→红→七彩体系，
在击杀时抽掉落、存进背包、可卖成诡石。

## 服务接口

- `items() -> Array[Dictionary]`：背包条目（id / itemId / name / grade / value / monsterKind / pos）。
- `count() -> int` / `count_by_grade(grade) -> int`。
- `best_grade() -> String`：背包里最高品级 id，空包返回空字符串。
- `sell(item_id) -> bool`：按品级基础价卖掉，走 `economy.add()` 入账。

## 关键规则

- 只订阅 `monster.killed`，不改 monsters / economy 内部逻辑。
- 掉落概率、品级权重、物品池全在 `data/config/loot.json`；用 `game.rng`，同种子可复现。
- 先按权重抽品级，再从该品级里优先挑该怪物专属物品，没有则用通用物品。
- `loot.dropped` 载荷 `{id, itemId, name, grade, monsterKind, pos}`，表现层做掉落播报。

## 数据

`data/config/loot.json`。
