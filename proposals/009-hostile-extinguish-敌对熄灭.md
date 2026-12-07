# 提案 009：敌对熄灭（P1 · 诡火熄灭机制第二阶段）

由总控（`integration`）在 `agent/integration` 分支实现。
配套规划：`docs/FIRE_EXTINGUISH_PLAN.md` 的 P1 阶段。

## 背景

P0 已落地"熄灭即损坏"：火灭了必须花诡石修复，加燃料不能复活。
但熄灭的原因目前只有两种（烧干 / 被抽干），而且事件载荷不带原因——
玩家分不清火是怎么没了，小说里"诡物扑火、暴雨浇灭、诡王能量弹熄火"也都没做。

P1 把"敌对熄灭"补齐：三种新的熄灭途径 + 原因进事件载荷 + 表现层提示。

## 契约变更（MINOR 7 → 8，版本 1.8 → 1.9，向后兼容）

| 类别 | 名称 | 载荷 / 用途 |
|---|---|---|
| 事件载荷扩展 | `fire.extinguished` | 新增 `reason` 字段：`burnt_out` / `drained` / `pounced` / `drowned` / `bolted` |
| 新事件 | `fire.damaged` | `{fireId, reason}` —— 火进入损坏态时发（与 extinguished 同帧，供表现层分别订阅） |
| 新事件 | `fire.repaired` | `{fireId, cost}` —— 修复成功时发 |

不新增服务；`fire` 模块已有的 `repair_fire` / `damage_reason_of` 继续用。

## 机制

### 1. 原因进事件

`fire` 模块统一熄灭入口 `_extinguish(f, id, reason)`：
- `fire.extinguished` 载荷补 `reason`
- 同帧发 `fire.damaged{fireId, reason}`
- `repair_fire` 成功后发 `fire.repaired{fireId, cost}`

### 2. 诡物扑火（monsters）

高阶诡物（tier >= 2）贴上诡火时不再只是抽燃料，同时累积"扑火值"：
- 每只贴火诡物按 dt 累积，达到 `extinguishResist`（按火等级 1/2/3）就扑灭该火
- 通过 `fire.extinguish(id, "pounced")` 触发
- 扑火值在火亮着且没怪贴时缓慢衰减，避免多只低级怪慢慢磨灭高级火

### 3. 暴雨浇灭（weather）

雨天且燃料低于阈值时，按概率浇灭主火：
- `data/config/weather.json` 增 `rainDrownThreshold`（燃料比例）与 `rainDrownChance`（每秒概率）
- 走 `fire.extinguish(id, "drowned")`
- 只在白天/夜里都生效，但概率很低，是"压迫感"不是"随机死局"

### 4. 诡王能量弹熄火（boss）

诡王能量弹现在只打玩家。加一个配置概率让弹丸改打主火：
- `data/config/boss.json` 增 `boltExtinguishChance`（命中火台的概率）
- 命中火台时走 `fire.extinguish(MAIN_FIRE_ID, "bolted")`，发 `boss.bolt` 事件（targetId 改为 "fire_main"）
- 没命中仍打玩家，行为不变

### 5. 表现层提示

主场景订阅 `fire.damaged`，按原因弹不同提示（已在 P0 的 `_extinguish_reason_label` 备好文案）；
订阅 `fire.repaired` 弹"修复成功"。光源渐灭动画属于 P2，本次不做。

## 兼容影响

- `fire.extinguished` 载荷新增字段但不删旧字段，现有订阅者不受影响。
- 三个新熄灭途径默认概率/阈值保守，不显著提升难度；可用配置关闭。
- 全部模块自测 + 集成 + 冒烟，`tools/check.sh` 需全绿。
