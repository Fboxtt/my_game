# 提案 001：阶段一集成所需的契约扩展

由总控（`integration`）在 `agent/integration` 分支统一实现，覆盖任务 01/02/03/04/05/06。

## 背景

六个任务单分别属于 build / monsters / nav / integration 四个节点，彼此有依赖（箭塔要打怪、怪要伤人、失败结算要读玩家死亡、寻路要被角色和诡物使用）。
单节点分支无法在不越界的前提下完成整条链路，因此由总控在同一分支实现，并按契约规则登记新增事件与服务。

## 新增事件（向后兼容 → 契约 MINOR 升至 1.3）

| 事件 | 载荷 | 归属 | 用途 |
|---|---|---|---|
| `tower.fired` | `{id, defId, pos, targetId}` | build | 箭塔/地刺开火，表现层做特效 |
| `perk.offered` | `{buildingId, options}` | build | 升级三选一弹窗 |
| `perk.chosen` | `{buildingId, perkId, effects}` | build | 玩家选完词条，表现层收起弹窗 |
| `player.hurt` | `{hp, maxHp, amount, source}` | player | 玩家掉血反馈 |
| `player.died` | `{reason}` | player | 玩家死亡，失败结算监听 |

## 新增服务（向后兼容）

| 服务 | 归属 | 提供方 | 用途 |
|---|---|---|---|
| `nav` | nav | `modules/nav` | 网格 A* 寻路、可通行判定 |
| `gameover` | gameover | `modules/gameover` | 失败状态与结算数据查询 |

## 接口约定

- `build`：`place` / `place_with_id` / `can_place` / `upgrade` / `upgrade_cost` / `remove` / `ids` / `def_of` / `pos_of` / `level_of` / `roll_perks` / `pending_perks` / `choose_perk` / `active_perks` / `stat_modifiers`。
- `monsters`：新增 `damage(id, amount)`，供箭塔与地刺使用；击杀仍由 `monsters` 发 `monster.killed`。
- `player`：新增 `hp` / `max_hp` / `damage(amount, source)` / `is_dead`。
- `nav`：`find_path` / `is_walkable` / `nearest_walkable` / `cell_of` / `center_of`。
- `gameover`：`is_over` / `reason` / `summary`。

## 重开策略

主场景重开时按 `game.shutdown()` → `bus.reset()` → `game.install(ModuleLoader.instantiate_all())` 的顺序重建模块，
再由主场景重新订阅全部事件、清掉表现层节点并重新放置初始诡火。这样旧模块订阅不会残留。

## 兼容影响

现有模块声明 `contract: 1.2`，新模块声明 `1.3`；`Contract.is_compatible()` 允许 MAJOR 相同、.MINOR 不高于当前，因此现有模块无需修改即可继续工作。
