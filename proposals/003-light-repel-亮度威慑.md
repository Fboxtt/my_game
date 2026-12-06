# 提案 003：亮度威慑 —— 诡物按品级被火光挡在圈外

由总控（`integration`）在 `agent/integration` 分支实现，对应路线图任务 11 的前半部分。

## 背景

`worldbook/07-敌人与生态.md`：低级诡物"趋光但怕光（见光死）"，诡物本身是分层的；
`worldbook/05-建造与基地.md`：诡火可升到 10 级，火越大防护越强。
原实现里诡物照直走进光圈被灼烧，和"诡怪不会进入火光范围"不符。

## 规则

1. 诡火有**亮度**：由等级决定满亮度，随燃料线性衰减到 `brightnessFuelFloor`（默认 0.5），
   熄灭为 0。1/2/3 级满亮度分别是 1/2/3。
2. 诡物有**品级** `tier`（1 低级 / 2 中级 / 3 高阶），写在 `data/monsters/*.json`。
3. 亮度 >= 品级 → 该品级诡物进不了光圈：停在圈外 `repelStandOff` 米处，
   状态 `repelled`，不灼烧、不抽燃料。亮度不足 → 才能进圈灼烧、贴火抽燃料。
4. 玩家在光圈内是否免疫，也要看护着他的那座火亮度是否 >= 来袭诡物的品级。
5. 高阶诡物有 `unlockDay`，诡潮按天解锁，避免首夜就遇到打不动的东西。

## 新增服务方法（向后兼容；无新事件、契约版本不变）

| 服务 | 方法 | 用途 |
|---|---|---|
| `fire` | `brightness_of(fire_id) -> float` | 当前亮度，供 monsters 判定能否进圈 |
| `monsters` | `tier_of(id) -> float` / `repelled_count() -> int` | 品级查询与 HUD 统计 |

## 数据改动

- `data/buildings/fire.json`：每级 stats 增加 `brightness`。
- `data/config/combat.json`：增加 `brightnessFuelFloor` 与 `repelStandOff`。
- `data/monsters/*.json`：增加 `tier`，新增 3 阶伪人鬼（`unlockDay: 3`）。
- `assets/manifest.json`：给伪人鬼加占位体资产。

## 兼容影响

亮度相关的服务方法都有默认值/兼容分支：没有 `brightness_of` 的假服务按亮度 0 处理，
老测试行为不变。主场景 HUD 增加"亮度/威慑"行与"挡在圈外"计数。
