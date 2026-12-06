# 提案 006：物品与装备（任务 12）

由总控（`integration`）在 `agent/integration` 分支实现。

## 新增事件与服务（向后兼容 → 契约 MINOR 升至 1.7）

| 类别 | 名称 | 载荷 / 用途 |
|---|---|---|
| 事件 | `item.equipped` | `{itemId, slot, ownerId}`，异宝装上时发一次 |
| 事件 | `item.unequipped` | `{itemId, slot}`，卸下时发一次 |
| 事件 | `item.consumed` | `{itemId, effect}`，消耗品生效时发一次 |
| 服务 | `items` | 背包、装备、使用、属性加成查询 |

## 规则

- `loot` 负责"掉落进背包"，`items` 负责"背包里怎么用"：两者分开，
  `items` 订阅 `loot.dropped` 把新异宝收进统一库存，不碰 `loot` 的出售逻辑。
- 每件掉落物按 `data/items/*.json` 的定义归类：材料 / 消耗品 / 装备 / 蓝图。
- 装备有 `slot`（如 `head` / `hand` / `trinket`）与 `effects`（如 `radiusMul` / `damageMul`）。
  同一槽位只能装一件，换装自动卸下旧件。
- 消耗品使用后立即消失并按 `effects` 生效（如 `heal` 回血、`fuel` 加油）。
- 属性加成通过服务 `items.bonus_of(key)` 暴露，其他模块按需取用；
  没有 `items` 服务时它们按无加成处理，单模块测试不受影响。
- 数值全部数据驱动：品级→槽位映射、每件物品的效果都在 `data/items/` 下。

## 兼容影响

- 新增事件与服务都是向后兼容的，契约 1.6 模块无需改动即可继续运行。
- 主场景 HUD 增加背包/装备入口（总控负责）。
- `tools/check.sh` 全量校验通过后再合并。
