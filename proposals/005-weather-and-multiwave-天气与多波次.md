# 提案 005：天气与多波次（任务 09 / 10）

由总控（`integration`）在 `agent/integration` 分支实现。

## 新增事件与服务（向后兼容 → 契约 MINOR 升至 1.6）

| 类别 | 名称 | 载荷 / 用途 |
|---|---|---|
| 事件 | `weather.changed` | `{kind, windX, windZ, day}`，每天开始时发一次 |
| 服务 | `weather` | `kind_of / wind / speed_mul / burn_mul / visibility_mul` |

## 天气规则

- 每天按 `data/config/weather.json` 的 `rainChance` 抽晴/雨，用 `game.rng`，同种子可复现。
- 雨天：诡物速度 ×1.25、诡火燃料消耗 ×1.3、可见度 ×0.65；飞行诡物被风吹偏。
- `fire` / `monsters` 把 `weather` 加入 `requires`，但服务缺失时按 1 倍、无风处理，
  单模块测试不受影响。主场景按可见度调光照与环境光，HUD 显示天气与风向。

## 多波次规则

- `data/config/waves.json` 新增 `wavesPerNight: 3` 与 `waveInterval: 20`。
- 每晚总量不变（仍按天数递增），拆成 3 小波均摊；本波放完进入 20 秒休整，
  期间不放怪，休整结束进入下一波并再发一次 `wave.started`。
- `wave.ended` 仍每晚只发一次。新增服务方法 `sub_wave / sub_wave_count / resting`。
- `wave.started` 载荷新增 `subWave / subWaveCount / subCount`，原字段 `wave / count` 保持兼容。

## 兼容影响

单模块测试无 weather 服务时行为与旧版一致；诡潮测试按新节奏调整。
排序、事件字段与契约版本由 `tools/check.sh` 全量校验通过。
