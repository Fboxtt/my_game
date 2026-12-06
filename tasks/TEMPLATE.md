# 任务单（模板）

总控派活时复制这份，填好放进 `tasks/<编号>-<名字>.md`。任务单是 AI 的**完整上下文**：
拿到它 + `AGENTS.md` + 对应 `MODULE.md` 就够开工，不需要扫全仓库。

---

## 任务：<一句话标题>

- **节点**：`<名字>`（分支 `agent/<名字>`）
- **可改路径**：`<照抄 ownership.json 的 owners.<名字>>`
- **契约版本**：依赖 `1.2`（当前 `core/contract.gd` 是 `1.2.0`）
- **优先级**：高 / 中 / 低

## 背景

<为什么做这件事，两三句。不要写实现细节。>

## 目标

1. <可验收的目标 1>
2. <可验收的目标 2>

## 约束

- 只改上面列出的路径。`bash tools/check.sh` 里的守卫会拦越界。
- 数值放 `data/`，不写死在代码里。
- 跨模块只走事件或 `core/services.gd` 登记的服务。
- 需要新事件 / 新服务 / 新数据字段：先在 `proposals/` 写提案，不要直接改 `core/`。
- 保持确定性：随机数只用 `game.rng`，不要用全局 `randf()` / `randomize()`。
- 模块不持有节点（Node），表现交给 `render/`。

## 参考

- 模块说明：`modules/<名字>/MODULE.md`
- 模块清单：`modules/<名字>/module.json`（provides/requires/emits/subscribes 要与源码一致）
- 相关契约：`core/events.gd` 的 `<事件名>`、`core/services.gd` 的 `<服务名>`
- 小说设定：`worldbook/<文件>.md`（只读需要的那一节）
- 可复用的假实现：`tests/fakes/`（FakeFire / FakeMonsters / FakeEconomy）

## 验收

```bash
bash tools/check.sh --fast    # 自测 + 边界契约，快速反馈
bash tools/check.sh           # 全量，必须全绿
```

<其他验收条件，例如「模拟 30 个夜晚不崩」「光圈半径变化时渲染层收到事件」>

## 提交

```bash
git add -A
git commit -m "module(<名字>): <描述>"
git push origin agent/<名字>
```

提交信息格式必须是 `<type>(<scope>): <描述>`，type 取 `module` / `fix` / `data` / `asset`，
scope 必须是自己的节点名。`global` 只有总控能用。守卫会拦不合规的提交。
