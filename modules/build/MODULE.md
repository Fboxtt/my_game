# build · 建造与防线

统一建造入口、升级树、箭塔射击、地刺，以及升级三选一词条。

## 服务接口

- `place(def_id, pos, level := 1, charge := true) -> String`：放置，成功返回 id。
- `place_with_id(id, def_id, pos, level, charge) -> bool`：指定 id 放置（主场景初始诡火用）。
- `can_place(def_id, pos, level := 1) -> bool`：地图边界、格子可通行、不重叠、余额足够。
- `upgrade(building_id, new_level) -> bool`：扣钱后发三选一；玩家选完才真正升级。
- `upgrade_cost(building_id, new_level) -> float`
- `remove(building_id) -> bool`
- `ids() / def_of(id) / pos_of(id) / level_of(id)`
- `roll_perks(def_id, count)` / `pending_perks()` / `choose_perk(perk_id)` / `active_perks()`
- `stat_modifiers(def_id)`：词条倍率汇总，fire 模块也用它。
- `ammo_of(id)` / `refuel(id)`：箭塔剩余供能与花诡石补满（造价见 `build.json` 的 `towerRefuelCost`）。

## 关键规则

- 放置与升级按 `data/buildings/*.json` 的 `cost` 扣诡石，走 `economy.spend()`；失败不扣钱不发事件。
  **地刺是免费人力机械**（1/2 级 cost 均为 0），只有诡火、箭塔、农田这类设施才消耗诡石。
- `building.placed` 载荷 `{id, defId, pos, level}`；`building.upgraded` 载荷 `{id, defId, level}`。
- 升级流程：扣钱 → `perk.offered` → `choose_perk()` → 应用等级与效果 → `perk.chosen` + `building.upgraded`。
- 词条定义在 `data/config/perks.json`，代码只认 `*Mul` / `*Add` 后缀，不为单个词条写 if-else。
- 箭塔索敌只看水平距离，射程/射速/伤害数据驱动；每塔自带供能池（弹药），每发扣 1，
  打空停火；`refuel()` 花诡石补满。供能不直接扣钱包，所以开局把钱全用来建塔也能开火。
- 地刺可反复触发、不耗诡石；击杀由 `monsters.damage()` 发 `monster.killed`，本模块不入账。

## 数据

`data/config/build.json`、`data/config/perks.json`、`data/buildings/*.json`。
