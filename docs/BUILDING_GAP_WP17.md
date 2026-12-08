# WP-17 建筑差异清单（BD-01）

> 对照 `docs/ART_ASSET_LIST.md` 第 2 节（规划 34 个建筑 ID）、
> `assets/manifest.json`（38 个 building_* 资产）、`data/buildings/*.json`（25 个定义）。
> 生成于 2026-12-08，随 WP-17 更新。

## 1. 结论

**模型不缺，接线缺。** 规划里的 34 个建筑资产全部有 GLB 并已登记 manifest
（manifest 额外 4 个是箭塔参考件 `_ref` 系列，不计入游戏建筑）。

真正的缺口是：**12 个升级形态模型存在，但主场景永远只用 `building_<defId>` 这一级模型**，
玩家升级箭塔/诡火/农田/城墙后外观不变。这正是「模型不会动、升级无反馈」的一部分。

## 2. 定义与规划差异

`data/buildings/*.json` 里的 defId 不带 `building_` 前缀，共 25 个。

| 类别 | 数量 | 说明 |
|---|---|---|
| 规划 34 个建筑 ID | 34 | 全部有 GLB |
| 已有 defId | 25 | 其中 3 个（grinder / meat_farm / trap_building）是规划外新增 |
| 规划有模型但无独立 defId | 12 | **全是升级形态**，走 `levels[]` 派生，不需要独立 defId |

12 个升级形态（按 defId 归类）：

| defId | 1 级 | 2 级 | 3 级 |
|---|---|---|---|
| `fire` | `building_fire` | `building_fire_lv2` | `building_fire_lv3` |
| `arrow_tower` | `building_arrow_tower` | `building_arrow_tower_lv2` | `building_arrow_tower_lv3` |
| `farm` | `building_farm` | `building_farm_stage2` | `building_farm_stage3` |
| `house` | `building_house` | `building_house_lv2` | `building_house_lv3` |
| `wall` | `building_wall` | `building_wall_lv2` | — |
| `wall_corner` | `building_wall_corner` | `building_wall_lv2_corner` | — |
| `wall_gate` | `building_wall_gate` | `building_wall_lv2_gate` | — |

**另 3 个形态模型没有对应等级数据**：`building_arrow_fort` / `building_cannon_tower` /
`building_eye_tower`（箭塔 4~6 级）。`data/buildings/arrow_tower.json` 只到 3 级，
所以这 3 个模型暂时无法接入——需要先把 `levels[]` 扩到 6 级（属 PL 数值平衡，不在 WP-17 范围）。

## 3. 修复方案（BD-02~15）

1. 在 `ui/` 之外建一个纯表现层映射（`render/building_forms.gd` 或直接放 main.gd 常量）：
   `defId + level -> assetId`，只覆盖有 GLB 且有 `levels[]` 的形态。
2. `main.gd` 订阅 `building.upgraded`（事件已由 build 模块发出，载荷 `id/defId/level`），
   替换 `building_nodes[id]` 的模型节点，保持位置与动画部件挂载。
3. 冒烟测试断言：升级后节点用的 assetId 变了，且位置不变、旧节点被释放。

## 4. 不是缺口的部分

- **`building_trap` vs `trap_building`**：ART_ASSET_LIST 写 `building_trap`（捕兽夹道具），
  实际 defId 是 `trap_building`。两者语义不同——前者是抛掷道具的模型，
  后者是可建造的捕兽夹建筑，**不是缺定义**。
- **3 个规划外 defId**（grinder / meat_farm / trap_building）：WP-02/16 新增，已实现并有测试。
