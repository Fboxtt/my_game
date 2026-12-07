# 提案 012：人物属性与成长系统改写（契约 1.12）

## 背景

`docs/CHARACTER_STATS.md`（新分支规划）要求把第 19 项从临时方案
「花钱买永久属性 + 3 职能」改写成 **等级 + 经验 + 职业 + 元素 + 法则 + 理智**，
并明确 `docs/WORLD_AND_ROADMAP.md` 2.1「不做人类等级」的判断作废。

## 硬约束

1. **属性全为 0 时，最终值严格等于现有 JSON 基础值**，1618 项既有断言不得回退。
2. 新分支的规划文档（`CHARACTER_STATS.md` / `PLAYER_AND_NPC.md` / `EXTENDED_MECHANICS.md` /
   `MONSTER_DESIGN.md` / `UI_STANDARDS.md` / `ART_ASSET_LIST.md`）**不改**。
3. 新分支只提交代码、数据、测试与最小状态同步，避免与其文档改动冲突。
4. `progression` 保留服务名作兼容层，内部委托给新模块，旧 HUD/存档不失效。
5. 诡物理智固定 0、精神攻击对诡物无效；属性全 0 时不改怪物 HP（尤其 `ghost_king` 300）。

## 新增服务

| 服务 | 职责 |
|---|---|
| `growth` | 五属性叠加层、派生公式、经验/等级/自由属性点、境界、主副职业 |
| `mind` | 理智状态与阈值、疯狂后果、群体士气 |
| `power` | 五元素亲和/抗性、元素反应、法则序列与代价 |

## 新增事件（13）

`attr.changed` / `level.up` / `exp.gained` /
`sanity.changed` / `sanity.threshold` / `sanity.broken` / `morale.changed` /
`class.changed` / `element.applied` / `element.reacted` / `law.unlocked` /
`reputation.changed` / `reputation.tagged`

载荷字段沿用 `docs/CHARACTER_STATS.md` 10.4，全部登记到 `core/events.gd`。

## 落地顺序

1. `data/config/attrs.json`、`data/config/classes.json` + `modules/growth/`；
   属性全 0 跑全量校验（硬门槛）。
2. `modules/mind/`：理智与士气。
3. `modules/power/`：元素与法则。
4. `progression` 改写为委托层；HUD 接线与冒烟测试。
