# 提案 010：完整版系统批次一（坊市 / NPC / 祭塔 / 任务 / 魅惑 / 登陆）

由总控（`integration`）在 `agent/integration` 分支实现。
依据：`worldbook/05-建造与基地.md`、`08-职业与成长.md`、`09-势力与社交.md`、
`10-任务节点.md`，以及 `docs/ROADMAP.md` 阶段四。

## 背景

阶段一~三与诡火熄灭 P0/P1/P2 已完成，核心生存循环可玩。
但"完整版"里最有辨识度的几个系统仍是空白：坊市捡漏、站点同伴、
祭塔献祭与铜管自动修复、主线任务节点、诡王魅惑、诡潮定向登陆。
本批一次性补齐这六项，让内容完成度跨过 50%。

## 契约变更（MINOR 9 → 10，版本 1.9 → 1.10，向后兼容）

### 新服务

| 服务 | 用途 |
|---|---|
| `market` | 每日货物、买卖、鉴定、声望 |
| `npc` | NPC 好感、赠礼、招募同伴 |
| `ritual` | 尸体献祭、铜管自动修复 |
| `quest` | 任务节点与奖励 |

### 新事件

| 事件 | 载荷 |
|---|---|
| `market.purchased` | `{itemId, cost}` |
| `market.sold` | `{itemId, earning}` |
| `item.appraised` | `{itemId, grade}` |
| `npc.affinityChanged` | `{npcId, affinity}` |
| `npc.recruited` | `{npcId}` |
| `ritual.sacrificed` | `{kind, reward, amount}` |
| `ritual.repaired` | `{fireId}` |
| `quest.started` | `{questId}` |
| `quest.completed` | `{questId, reward}` |
| `player.charmed` | `{duration, source}` |
| `wave.landing` | `{pos, wave}` |

既有事件载荷不变，老模块无需修改。

## 机制摘要

1. **坊市**：每天刷新 stock，买用 `economy.spend`、卖用 `economy.add`；
   鉴定师揭示异宝品级，声望随交易增长并影响价格。
2. **NPC**：赠礼提升好感，达阈值可招募；同伴提供被动加成
   （击杀额外诡石 / 箭塔伤害 / 火燃料效率）。
3. **祭塔**：击杀留下尸体，献祭换诡石/异宝/蓝图；建铜管后定期免费修复损坏的诡火。
4. **任务**：6 个节点（第一桶金 / 伪装者 / 雨季守城 / 绞肉机 / 诡王现世 / 撑过永夜），
   订阅既有事件推进，完成发奖励。
5. **Boss 魅惑**：能量弹按概率改为 `player.charmed`，玩家在持续时间内反向移动。
6. **诡潮登陆**：波次在地图边缘选登陆点，提前发 `wave.landing`，诡物从登陆点生成。

## 兼容影响

- 新模块全部自带 `module.json` 与自测，按 order 自动装配。
- 新事件/服务只增不改，契约向后兼容。
- `tools/check.sh` 必须全绿，冒烟测试补新 HUD 链路。
