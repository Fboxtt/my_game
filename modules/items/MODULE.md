# MODULE：物品与装备（items）

## 干什么

把 `loot` 掉落的异宝收进统一库存，提供装备加成与消耗品使用。
`loot` 管“掉出来”和“卖掉”，`items` 管“怎么用”；两者职责分开。

## 对外能力

服务名：`items`（见 `core/services.gd`）

| 方法 | 作用 |
|---|---|
| `inventory() -> Array[Dictionary]` | 库存快照 `[{itemId, count}]` |
| `count_of(itemId) -> int` | 某物品数量 |
| `def_of(itemId) -> Dictionary` | 物品定义 |
| `slots() -> Array[String]` | 可用槽位（head / hand / trinket） |
| `equip(itemId, ownerId) -> bool` | 装备；同槽位自动换下旧件 |
| `unequip(slot) -> bool` | 卸下某槽位 |
| `equipped(slot) -> String` | 某槽位当前装备的 itemId |
| `use(itemId) -> bool` | 使用消耗品，发出 `item.consumed` |
| `bonus_of(key) -> float` | 已装备物品某属性加成之和 |

## 发出的事件

| 事件 | 载荷 | 什么时候 |
|---|---|---|
| `item.equipped` | `{itemId, slot, ownerId}` | 装备成功 |
| `item.unequipped` | `{itemId, slot}` | 卸下或换装顶掉旧件 |
| `item.consumed` | `{itemId, effect}` | 消耗品生效，每个效果发一次 |

## 订阅的事件

| 事件 | 做什么 |
|---|---|
| `loot.dropped` | 按 `itemId` 把掉落物收进库存（同名堆叠） |

## 数据依赖

- `data/items/definitions.json`：`kinds` / `slots` / `items`（每件物品的 kind、slot、effects）
- 不取用任何服务

## 关键规则

1. 装备不消耗库存；同一槽位只能装一件，换装时旧件自动卸下。
2. 同一件物品已装在同槽位时 `equip()` 幂等返回 false，不发事件。
3. 消耗品使用后立即从库存扣除，效果通过事件广播，由监听方（player / fire）自行处理。
4. `bonus_of()` 只统计已装备物品；没有 `items` 服务的模块按无加成处理。

## 常见改动在哪

| 想做什么 | 改哪里 |
|---|---|
| 加新物品 | `data/items/definitions.json` 的 `items` |
| 加新槽位 | `definitions.json` 的 `slots` |
| 让某模块吃加成 | 该模块取 `items.bonus_of(key)`，并把 `items` 加进 `requires` |
| 让消耗品生效 | 订阅 `item.consumed`，按 `effect` 处理 |

## 边界

- 只改 `modules/items/**`；数据文件由 `data` 负责人改。
- 清单 `module.json` 要和源码对上：源码用到的事件/服务必须声明。
