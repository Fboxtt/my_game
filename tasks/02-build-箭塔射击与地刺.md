# 任务：箭塔射击与地刺

- **节点**：`build`（分支 `agent/build`）
- **可改路径**：`modules/build/**`、`data/buildings/**`、`data/config/combat.json`
- **契约版本**：依赖 `1.2`
- **优先级**：高（阶段一）

## 背景

现在诡物只会被光圈灼烧致死。诡潮收入完全依赖"诡物走进光圈走得够久"，
这让防守策略很单一——只能把火升大。

小说里箭塔是核心防线（1 级 10 诡石，需镶诡石供能；2 级 20；3 级 50；
4 级箭堡 100；5 级炮塔 300；6 级诡眼炮塔 2000）。有了箭塔，
玩家才需要在"火大一点"和"多造几座塔"之间做取舍。

## 目标

1. 箭塔自动索敌并射击，击杀诡物产出诡石。
2. 地刺（捕兽夹的 2 级形态）可多次触发、免费。
3. 箭塔有射程、射速、伤害、供能消耗，全部数据驱动。

## 前置

**先完成任务 01（建造与升级树）**——本任务在它的基础上加射击逻辑。

## 约束

- 只改上面列出的路径。
- 数值放 `data/buildings/arrow_tower.json` 与 `data/config/combat.json`。
- 击杀诡物要走 `monsters` 服务，不要自己算诡石入账——
  诡石入账由 `economy` 订阅 `monster.killed` 完成。
- **需要新事件**（比如 `tower.fired`）：先在 `proposals/` 写提案。
- 索敌要用 `monsters` 服务查存活诡物与位置。

## 参考

- 模块说明：`modules/build/MODULE.md`
- 契约：`core/services.gd` 的 `MONSTERS`、`BUILD`；
  `core/events.gd` 的 `monster.killed`（载荷 `{id, kind, pos, guishi}`）
- 数据：`data/buildings/arrow_tower.json`、`data/config/combat.json`
- 小说设定：`worldbook/05-建造与基地.md`（箭塔→箭堡→炮塔→诡眼炮塔的数值阶梯）
- 诡物查询接口：`modules/monsters/MODULE.md` 的 `ids()` / `pos_of()` / `hp_of()`

## 关键规则

1. **击杀必须发 `monster.killed` 事件**，载荷带 `guishi`，
   这样 `economy` 才会入账、表现层才会移除节点。
   诡石数额取自 `data/monsters/<种类>.json` 的 `guishi`，不要写死。
2. **诡物当前没有"受伤"接口**——只有光圈灼烧直接改 `hp`。
   你需要给 `monsters` 加一个 `damage(id, amount)` 方法。
   但 `modules/monsters/` 是别人的路径：**写提案**，或在任务单里说明，
   由总控合并时协调。
   （如果 `monsters` 负责人已经加了，直接用。）
3. **箭塔供能**：小说里箭塔"需镶诡石供能"。可以简化为
   每级每秒消耗少量诡石，余额不足时停火——这会形成"防守也要花钱"的取舍。
   如果觉得太复杂，可以先做成不耗能，在 MODULE.md 里注明留待后续。
4. **射程判定只看水平距离**（和光圈一致，地面圆）。
5. **同一只诡物同一时刻只被一座塔打**（避免重复伤害溢出），
   或者允许多塔集火——但要保证不会重复发 `monster.killed`。

## 验收

```bash
bash tools/check.sh --fast
bash tools/check.sh           # 必须全绿
```

额外验收条件：

- 放置 3 座 1 级箭塔，推进一整夜，诡物被箭塔击杀数 > 0。
- 箭塔击杀的诡石正确入账（对比 `economy.get_guishi()` 前后差值）。
- 射程外的诡物不被攻击。
- 诡物死亡后只发一次 `monster.killed`。
- 余额不足（如果做了供能）时箭塔停火，恢复后继续。

## 提交

```bash
git add -A
git commit -m "module(build): 箭塔射击与地刺"
git push origin agent/build
```

## 备注

这条任务会改数值结构（箭塔伤害、射速），跑完请在任务单回复里贴一下
"3 座 1 级塔 + 1 级火 vs 1 座 3 级塔"哪个更划算的模拟结果——
这会影响后续数值方向。
