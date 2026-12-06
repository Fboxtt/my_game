# 任务：诡物攻击玩家

- **节点**：`monsters`
- **可改路径**：`modules/monsters/**`、`data/config/combat.json`、`data/monsters/*.json`
- **契约版本**：依赖 `1.2`
- **优先级**：高（阶段一）

## 背景

现在诡物只攻击诡火（抽燃料），**完全不碰玩家**。角色走出光圈没有任何代价，
"圈外是死域"这个核心设定对玩家不成立——玩家可以站在圈外看戏。

## 目标

1. 诡物在趋光路上如果遇到玩家，转而追击玩家。
2. 玩家有生命值，被攻击会掉血，死亡时发事件。
3. 玩家在光圈内时诡物不敢靠近（怕光），所以光圈仍是安全区——
   **这条不能破坏**：圈内的玩家不该被打。

## 约束

- 只改上面列出的路径。玩家模块 `modules/player/` 是别人的——
  **需要玩家有生命值和受伤接口，写提案**或在任务单里说明，由总控协调。
- 数值放 `data/config/combat.json`（玩家伤害、诡物攻击力）与
  `data/monsters/*.json`（每种诡物的 `attack`）。
- 随机数只用 `game.rng`。
- 需要新事件（比如 `player.hurt` / `player.died`）：写提案。

## 参考

- 模块说明：`modules/monsters/MODULE.md`
- 契约：`core/services.gd` 的 `PLAYER`、`FIRE`；
  `core/events.gd` 的 `monster.killed` / `monster.removed`
- 诡物数据：`data/monsters/monkey_ghost.json`、`data/monsters/flesh_worm.json`
- 战斗配置：`data/config/combat.json`（`lightBurnPerSec` / `attackRange` / `fireDrainPerSec`）
- 玩家：`modules/player/MODULE.md`（`position()` / `is_safe()`）
- 小说设定：`worldbook/07-敌人与生态.md`（行为 AI 分层：低级趋光怕光、中级冲墙）

## 关键规则

1. **光圈内玩家免疫。** 诡物怕光——进了光圈就在掉血，
   不会主动攻击圈内的玩家。这条是核心设定，别破坏。
2. **追击判定**：诡物在圈外时，如果玩家在圈外且距离够近（比如 8 米内），
   优先追玩家；否则继续趋光。距离阈值放配置里。
3. **攻击需要贴上**：和抽燃料一样有攻击距离，贴上后每秒扣血。
4. **玩家死亡发事件**，载荷带 `reason`。失败结算（任务 03）会监听它。
5. **诡物状态要能区分**：`walk` / `attack`（打火）/ `chase`（追人）/ `hit`（打人）。
   现有 `state_of()` 只返回 `walk` / `attack`，扩展它。
6. **别让诡物卡死**：追玩家时如果玩家躲进光圈，诡物应该改回趋光，
   而不是停在圈外发呆。

## 验收

```bash
bash tools/check.sh --fast
bash tools/check.sh           # 必须全绿
```

额外验收条件：

- `modules/monsters/test.gd` 新增用例：
  - 玩家在圈外、诡物在附近 → 诡物状态变 `chase`，玩家掉血。
  - 玩家在圈内 → 诡物不追，继续趋光，玩家不掉血。
  - 玩家从圈外走进圈内 → 诡物改回趋光。
  - 玩家死亡 → 发事件，只发一次。
- 现有断言"1 秒走 2.2 米（朝诡火）"在没有玩家干扰时仍然成立。
- 整夜冒烟测试（`tests/main_smoke.tscn`）仍然全绿——
  主场景开局角色在圈内，不该被攻击。

## 提交

```bash
git add -A
git commit -m "module(monsters): 诡物追击并攻击圈外玩家"
git push origin agent/monsters
```

## 备注

玩家生命值在 `modules/player/`，需要那个模块配合。
建议：先在任务单回复里写清楚你需要 `player` 提供什么接口
（比如 `hp()` / `damage(amount)` / `is_dead()`），
让 `player` 负责人加，或者由总控统一加。
