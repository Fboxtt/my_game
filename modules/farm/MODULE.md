# 农田与作物 `farm`

诡火圈外的后勤：白天种地、用诡物尸体施肥、收获换诡石。
农田本身由 `build` 服务放置（3×3 格，1 级 2 诡石），本模块只管地块里的作物。

## 服务方法

| 方法 | 说明 |
|---|---|
| `plant(buildingId, cropId = "")` | 在空地块播种，扣种子费；不传作物 id 用默认作物 |
| `harvest(buildingId)` | 收获第一块成熟作物，返回 `{cropId, yield}`，没有成熟返回 `{}` |
| `fertilize(buildingId)` | 消耗 1 具尸体，让一块生长中的作物进度 +40% |
| `plots(buildingId)` | 地块状态副本 `[{cropId, progress, ready}]` |
| `ready_count(buildingId)` | 成熟地块数 |
| `corpse_count()` | 可用尸体数（每次 `monster.killed` +1） |
| `crops()` | 可用作物定义 |

## 事件

- `crop.ready {buildingId, cropId}`：作物成熟，HUD 提示可以收。
- `crop.harvested {buildingId, cropId, yield}`：收获入账。

## 数据

- `data/buildings/farm.json`：各级地块数、生长倍率、产量倍率、造价。
- `data/config/farm.json`：作物种子费/生长秒数/产量，默认作物，施肥比例。

升级农田时保留已有作物，只扩充地块数量并更新倍率。
