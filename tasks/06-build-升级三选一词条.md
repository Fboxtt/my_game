# 任务：升级三选一词条

- **节点**：`build`
- **可改路径**：`modules/build/**`、`data/buildings/**`、`data/config/perks.json`（新建）
- **契约版本**：依赖 `1.2`
- **优先级**：中（阶段二，但阶段一完成后立刻做）

## 背景

小说里每次升级弹出三个方向词条，稀有"质变"选项（如"暴风吸入""万里长城"）。
主角心得是"遇见质变方向，无脑选就是了"。

这是现成的 **Roguelite build 系统**：每局从 3 个词条选 1，质变词条作惊喜节点。
**它决定玩家有没有理由再来一局**——没有 build 差异，每局都是同一套最优解。

## 前置

**先完成任务 01（建造与升级树）。**

## 目标

1. 建筑升级时弹出三个随机词条，玩家选一个。
2. 词条有稀有度，normal / rare / mutation 三档（**用 `normal`，与现有 `data/buildings/*.json` 一致**）。
3. 词条效果可叠加、可查询，表现层能读到当前已选词条。

## 约束

- 只改上面列出的路径。
- 词条定义放 `data/config/perks.json`，效果参数也在数据里——
  **不要在代码里写 if-else 硬编码每个词条**。
- 随机数只用 `game.rng`，保证同种子可复现。
- 需要新事件（比如 `perk.offered` / `perk.chosen`）：写提案。
- 词条效果如果要改别的模块的状态（比如"箭塔射程 +20%"），
  通过服务接口或事件，别直接改别人模块的内部字段。

## 参考

- 模块说明：`modules/build/MODULE.md`
- 契约：`core/events.gd` 的 `building.upgraded`
- 小说设定：`worldbook/05-建造与基地.md`（升级三选一 + 质变）
- 数据结构参考：`data/buildings/fire.json`（`levels` + `stats`）

## 建议的词条数据结构

```json
{
  "perks": [
    {
      "id": "arrow_range_up",
      "name": "强弩",
      "rarity": "normal",
      "weight": 10,
      "target": "arrow_tower",
      "effects": { "rangeMul": 1.2 }
    },
    {
      "id": "storm_suck",
      "name": "暴风吸入",
      "rarity": "mutation",
      "weight": 1,
      "target": "wind_tower",
      "effects": { "pullRadius": 6.0 }
    }
  ]
}
```

`weight` 是抽取权重，`rarity` 决定档位，`effects` 是效果参数。
代码只认 `effects` 里的字段名，词条内容完全由数据决定。

## 关键规则

1. **三个词条不重复**，且不能是已选过的。
2. **抽取按 weight 加权**，质变档权重低但存在。
   **词条要加 `target` 字段**（`self` / `global` / `buildings`）——现有 JSON 缺这个字段，
   不加无法区分"只影响这座建筑"和"影响所有城防建筑"。详见 `docs/BUILDING_UPGRADE.md` 第 2.3 节。
3. **选项要发事件**，表现层才知道弹界面；玩家选择也要发事件。
4. **选之前不能升级生效**：升级流程是"发起升级 → 发词条选项 →
   玩家选 → 应用词条 → 完成升级"。中间状态要能查询
   （比如 `pending_perks()`）。
5. **效果可叠加**：同一个词条选两次，倍率累乘还是相加，
   在数据里用字段名区分（`*Mul` 累乘、`*Add` 累加），并在 MODULE.md 写明。
6. **同种子同结果**：测试里固定种子，断言抽到的三个词条 id 稳定。

## 验收

```bash
bash tools/check.sh --fast
bash tools/check.sh           # 必须全绿
```

额外验收条件：

- `modules/build/test.gd` 新增用例：
  - 升级时发出三个不重复的词条。
  - 固定种子下抽到的词条 id 稳定。
  - 质变档在足够多次抽取后会出现（跑 200 次抽样）。
  - 选一个后另外两个消失，效果生效。
  - 已选词条不会被再次抽到。
- `data/config/perks.json` 至少 8 个词条，覆盖三个稀有度档。
- 词条效果能被表现层读到（提供 `active_perks()` 之类的查询）。

## 提交

```bash
git add -A
git commit -m "module(build): 升级三选一词条系统"
git push origin agent/build
```

## 备注

词条系统的价值在于"每局不一样"，所以词条数量比词条复杂度更重要。
先做 8 个简单词条跑通机制，比做 2 个复杂词条更有用。
