# gameover · 失败条件与结算

逻辑层判定失败，不发中文 reason（表现层负责翻译）。

## 规则

- 入夜时没有任何亮着的诡火 → `game.over("fire_out")`。
- 夜里火全灭也立即失败；白天火灭不算（可重新点燃）。
- 玩家死亡 → `game.over("player_died")`。
- `game.over` 只发一次，并把 `game.running` 置 false 停止逻辑推进。

## 查询

- `is_over() -> bool`
- `reason() -> String`
- `summary() -> {day, kills, guishi, reason}`：天数读 `game.clock.day`，击杀数订阅 `monster.killed` 累加，诡石读 `economy.get_guishi()`。

## 重开

主场景 `game.shutdown()` → `bus.reset()` → `game.install(...)` 会创建全新的 gameover 模块，状态自然归零。
