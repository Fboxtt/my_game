# 任务单（模板）

总控派活时复制这份，填好放进 `tasks/<编号>-<名字>.md`。任务单是 AI 的**完整上下文**：拿到它 + `AGENTS.md` + 对应 `MODULE.md` 就够开工。

---

## 任务：<一句话标题>

- **节点**：`<名字>`（分支 `agent/<名字>`）
- **可改路径**：`<照抄 ownership.json>`
- **契约版本**：依赖 `^1.0.0`
- **优先级**：高 / 中 / 低

## 背景

<为什么做这件事，两三句。不要写实现细节。>

## 目标

1. <可验收的目标 1>
2. <可验收的目标 2>

## 约束

- 只改上面列出的路径。
- 数值放 `data/`，不写死在代码里。
- 跨模块只走事件；需要新事件或新服务先写提案。
- 保持确定性：随机数只用 `ctx.rng`，不要用 `Math.random()`。

## 参考

- 模块说明：`modules/<名字>/MODULE.md`
- 相关契约：`contracts/src/events.ts` 的 `<事件名>`、`contracts/src/services.ts` 的 `<服务名>`
- 小说设定：`worldbook/<文件>.md`
- 相关章节：<原文位置，可选>

## 验收

```bash
npx vitest run modules/<名字>   # 模块自测必须通过
npm run check                   # 全量校验必须通过
```

<其他验收条件，例如「模拟 30 个夜晚不崩」「光圈半径变化时渲染层收到事件」>

## 提交

```bash
git commit -m "module(<名字>): <描述>"
git push origin agent/<名字>
```
