# 任务：建造与升级树

- **节点**：`build`（分支 `agent/build`）
- **可改路径**：`modules/build/**`、`data/buildings/**`
- **契约版本**：依赖 `1.2`
- **优先级**：高（阶段一首要任务）

## 背景

契约层已经登记了 `build` 服务和 `building.placed` / `building.upgraded` /
`building.removed` 三个事件，`data/buildings/arrow_tower.json` 也已备好，
但**没有模块实现它**。现在诡火是主场景直接发 `building.placed` 事件放置的，
没有统一的建造入口，也没有升级路径。

没有建造就没有塔防——这是当前循环最大的缺口。

## 目标

1. 实现 `build` 服务：放置建筑、升级建筑、移除建筑、查询建筑。
2. 诡火与箭塔都走 `build` 放置，不再由主场景直接发事件。
3. 升级消耗诡石，余额不足时拒绝。
4. 放置有合法性校验：位置在地图内、格子可通行、不与已有建筑重叠。

## 约束

- 只改上面列出的路径。守卫会拦越界。
- 数值放 `data/buildings/*.json` 与 `data/config/build.json`（新建），
  不写死在代码里。
- 跨模块只走事件或登记过的服务：取用 `fire`、`economy`。
- 需要新事件或新服务，先在 `proposals/` 写提案。
- 随机数只用 `game.rng`。
- 模块不持有节点，表现交给 `render/`。

## 参考

- 模块说明：`modules/build/MODULE.md`（先跑 `bash tools/new_module.sh build 建造 70` 建骨架）
- 契约：`core/services.gd` 的 `BUILD`；`core/events.gd` 的
  `building.placed` / `building.upgraded` / `building.removed`
- 数据：`data/buildings/fire.json`（等级与 stats 结构）、`data/buildings/arrow_tower.json`
- 小说设定：`worldbook/05-建造与基地.md`（建筑表、升级树）
- **设计定稿**：`docs/BUILDING_UPGRADE.md`（升级树数值、词条作用域、形态变化、放置拆除规则）
- 已有实现参考：`modules/fire/fire.gd` 的 `_on_building_placed` 与 `upgrade()`

## 建议的服务接口

契约层只登记了服务名，方法签名由你定，但请保持和 `fire` 一致的风格：

| 方法 | 作用 |
|---|---|
| `place(def_id, pos, level := 1) -> String` | 放置建筑，返回建筑 id；失败返回 `""` |
| `can_place(def_id, pos) -> bool` | 能否放置（给 UI 做按钮可用性） |
| `upgrade(building_id, new_level) -> bool` | 升级，扣诡石 |
| `upgrade_cost(building_id, new_level) -> float` | 升级要多少钱（给 UI 显示） |
| `remove(building_id) -> bool` | 拆除 |
| `ids() -> Array[String]` | 所有建筑 id |
| `def_of(building_id) -> String` | 建筑类型 |
| `pos_of(building_id) -> Vector3` | 位置 |
| `level_of(building_id) -> int` | 等级 |

## 关键规则

1. **放置要发 `building.placed` 事件**，载荷按契约：
   `{id, defId, pos, level}`。`fire` 模块靠这个事件建诡火。
2. **升级要发 `building.upgraded` 事件**，载荷 `{id, defId, level}`。
   注意 `fire` 模块自己也会发这个事件——**别造成循环**：
   `fire.upgrade()` 会发 `building.upgraded`，你的模块订阅它时要做幂等处理
   （参考 `fire.gd` 的 `_on_building_upgraded`：等级不高于当前就忽略）。
3. **扣钱走 `economy` 服务的 `spend()`**，余额不足返回 false 且不扣款。
4. **建筑 id 要唯一**，建议 `"b%d"` 自增。
5. **放置失败不扣钱、不发事件。**
6. **升级先不扣钱**：发起升级 → 进入 pending 状态 → 玩家选完词条才扣钱并生效。
   理由见 `docs/BUILDING_UPGRADE.md` 第 2.1 节（否则玩家取消升级会丢钱）。
7. **拆除返还 50%**（按当前等级总造价算）——不是 100%，防止"拆了重建"刷词条重随。
8. **`walkable` 字段要接入放置校验**：现在 `site37.json` 标了 `walkable` 但没人读。

## 验收

```bash
bash tools/check.sh --fast    # 自测 + 边界契约
bash tools/check.sh           # 全量，必须全绿
```

额外验收条件：

- `modules/build/test.gd` 覆盖：放置成功/失败的各种情况、升级扣钱、余额不足、
  重复升级、拆除、事件载荷字段齐全。
- 模拟放置 1 座诡火 + 3 座箭塔并全部升到 2 级，不崩、不重复扣钱。
- 放置失败时 `economy` 余额不变、不发 `building.placed`。
- `module.json` 的 provides/requires/emits/subscribes 与源码一致。

## 提交

```bash
git add -A
git commit -m "module(build): 实现建造与升级树"
git push origin agent/build
```

## 备注

主场景目前在 `_ready` 里直接发 `building.placed` 放初始诡火。
你的模块完成后，**告诉总控**——主场景要改成调你的 `place()`。
主场景是总控文件，你不要改。
