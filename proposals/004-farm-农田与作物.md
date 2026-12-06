# 提案 004：农田与作物（任务 07）

由总控（`integration`）在 `agent/integration` 分支实现，对应路线图任务 07。

## 背景

`worldbook/05-建造与基地.md`：农田 2 诡石、5×5 米，缩短普通作物成熟期；
诡物尸体可作肥料。原循环只有战斗收入，白天缺少明确目标。

## 新增事件（向后兼容 → 契约 MINOR 升至 1.5）

| 事件 | 载荷 | 归属 | 用途 |
|---|---|---|---|
| `crop.ready` | `{buildingId, cropId}` | farm | 成熟提示 |
| `crop.harvested` | `{buildingId, cropId, yield}` | farm | 收获入账反馈 |

## 新增服务

| 服务 | 归属 | 提供方 | 用途 |
|---|---|---|---|
| `farm` | farm | `modules/farm` | 种植、收获、施肥、地块查询 |

## 接口约定

- 农田由 `build` 服务放置（`data/buildings/farm.json`，3×3 格，1 级 2 诡石）。
- `farm` 只订阅建筑事件和 `monster.killed`，不改 build / economy / monsters 内部。
- `plant()` 按 `data/config/farm.json` 扣种子费；`harvest()` 走 `economy.add()`；
  `fertilize()` 消耗 1 具尸体，加速生长；升级保留已有作物并扩充地块。
- 主场景 HUD 增加农田行，建筑列表对农田额外显示种植/收获/施肥按钮。

## 兼容影响

无破坏性改动；旧模块声明 1.3/1.4，MAJOR 相同且 MINOR 不高于 1.5，无需改动。
