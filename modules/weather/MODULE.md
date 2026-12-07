# 天气与风向 `weather`

每天抽一次晴/雨和风向，其他模块通过服务读倍率，不需要订阅事件。

## 服务方法

| 方法 | 说明 |
|---|---|
| `kind_of()` | `clear` / `rain` |
| `wind()` | 风向向量 `Vector2`（长度 = windStrength） |
| `speed_mul()` | 诡物速度倍率（雨天 1.25） |
| `burn_mul()` | 诡火燃料消耗倍率（雨天 1.3） |
| `visibility_mul()` | 可见度倍率（雨天 0.65），表现层用来调光/雾 |

## 事件

`weather.changed {kind, windX, windZ, day}`：每天开始时发一次。

## 数据

`data/config/weather.json`：降雨概率、风力、三种倍率。用 `game.rng`，同种子可复现。
