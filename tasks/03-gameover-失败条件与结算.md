# 任务：失败条件与结算

- **节点**：`integration`（总控）
- **可改路径**：全仓库
- **契约版本**：依赖 `1.2`
- **优先级**：高（阶段一）

## 背景

现在火灭了就一片黑，没有 game over。契约层已经登记了 `game.over` 事件
（载荷 `{reason}`），但没有任何地方发它。

**生存游戏没有输赢就没有压力**——这条不做，前面所有内容都缺一个"为什么要在乎"。

## 目标

1. 诡火全灭 → 触发失败，弹结算画面，可重开。
2. 角色死亡（被诡物攻击致死）→ 触发失败。
3. 结算画面显示：存活天数、击杀数、赚到的诡石、失败原因。
4. 重开能干净地重置所有模块状态。

## 约束

- 这是总控任务，会改 `scenes/`、`core/`、`tests/`。
- 契约层已有 `game.over` 事件（载荷 `{reason}`），可以直接用。
  需要新事件就改 `core/events.gd` 并升契约 MINOR。
- **重开必须干净**：所有模块状态、事件订阅、表现层节点都要重置。
  现有 `game.shutdown()` 会清模块和服务表，但**不会**清事件总线的订阅。
  这里要小心——见下方"已知坑"。

## 参考

- 契约：`core/events.gd` 的 `GAME_OVER`（载荷 `{reason}`）、`GAME_STARTED`
- 主控：`core/game.gd` 的 `install()` / `shutdown()` / `step()`
- 主场景：`scenes/main.gd`（装配、事件订阅、HUD）
- 诡火：`modules/fire/MODULE.md` 的 `is_alive()` / `fire_ids()`
- 诡潮：`modules/waves/MODULE.md` 的 `wave.ended` 事件（`survived` 字段）

## 关键规则

1. **失败判定放逻辑层，不放表现层。** 建议新增一个 `modules/gameover/`
   模块订阅 `fire.extinguished` 与 `phase.changed`，判断"入夜时没有任何诡火亮着"
   就发 `game.over`。
2. **失败原因要具体**：`reason` 用 `"fire_out"` / `"player_dead"` 这类稳定字符串，
   不要用中文（表现层负责翻译）。
3. **失败后逻辑停止推进**：`game.step()` 在 `game.over` 之后应该不再推进，
   或者由主场景停止调用。
4. **只发一次 `game.over`**，重复触发要忽略。
5. **结算数据要从模块读**，不要自己另外记账：天数读 `game.clock.day`，
   击杀数订阅 `monster.killed` 累加，诡石读 `economy.get_guishi()`。

## 已知坑

- **`bus().reset()` 会清掉模块自己注册的订阅。** 如果重开时调了它，
  模块会变成"没订阅任何事件"的空壳。正确做法是重新 `install()` 模块
  （`install()` 内部会 `modules.clear()` + `services.clear()` 再重新 `setup()`）。
- **主场景的 `_ready` 里先订阅事件、再放初始诡火。** 顺序不能反，
  否则放置时的表现回调收不到（这个 bug 已经修过一次）。
- **`--script` 测试测不了主场景**（`_initialize` 阶段场景树没激活）。
  主场景的结算流程要在 `tests/main_smoke.tscn` 里测。

## 验收

```bash
bash tools/check.sh           # 必须全绿
```

额外验收条件：

- 新增 `modules/gameover/test.gd`：入夜时火全灭 → 发 `game.over(fire_out)`；
  重复触发只发一次；白天火灭不算失败（白天可以重新点燃）。
- `tests/main_smoke.gd` 增加：整夜不续命 → 触发失败 → 结算数据正确。
- 结算画面能显示天数、击杀数、诡石、原因。
- 重开后所有模块状态回到初始（诡石 10、耐久 5、第 1 天、场上无诡物）。

## 提交

```bash
git add -A
git commit -m "global(scenes): 失败条件与结算画面"
git push origin main
```

## 备注

这条会动主场景和核心层，**不要和其他模块任务同时做**——
其他模块改动容易和它冲突。等阶段一的其他任务合并完再做。
