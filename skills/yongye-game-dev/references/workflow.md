# 协同流程参考

## 节点与副本

一个仓库、一套代码，多个完整副本：

```
H:/game_self/
├── integration/    main 分支 · 总控 AI：合并、跑总测试、发布
├── ai-fire/        agent/fire 分支 · 完整代码副本
├── ai-daynight/    agent/daynight 分支
└── workspace.json  本机清单（不入库）：节点名 → 目录、分支
```

- 每个副本都能独立 `npm ci`、测试、运行（`npm run dev`）。
- 节点副本有两个远端：`origin`（GitHub 仓库）和 `local`（本机 integration 目录）。没有远程推送权限时用 `local` 拿最新 main。
- 总控抓取节点提交时优先本机副本（`refs/nodes/<名字>`），其次远端 `origin/agent/<名字>`——所以**没有网络凭据也能合并**。

## ownership.json 字段

| 字段 | 含义 |
|---|---|
| `mainBranch` / `branchPrefix` | 主分支名（`main`）与节点分支前缀（`agent/`） |
| `owners` | 节点名 → 可改路径的 glob。`integration` 是 `**`（全部）。**默认拒绝**：没列出的路径只有总控能改 |
| `anyone` | 任何节点都能改的路径（目前只有 `proposals/**`） |
| `generated` | 工具生成的文件（`package-lock.json`）：工作区里的改动不算越界，但提交里带上会被拦 |
| `eventOwners` | 事件名 → 负责发出的节点。用来区分「预留事件」和「真的断链」 |
| `commits` | 提交规范：正则、三种类型各自的约束 |

## 提交类型

正则：`^(module|global|fix)\(([a-z0-9_-]+)\): .{4,}$`

| 类型 | 范围要求 | 谁能提 |
|---|---|---|
| `module` | 范围必须是 `owners` 里的节点名；非总控只能写自己 | 该模块节点 |
| `fix` | 同上 | 该模块节点；总控可替任何模块修 |
| `global` | 范围取自 `contracts core tools config app tests worldbook docs deps build` | 只有 `integration` |

另外：每条提交改动的文件必须落在该范围的所有权内，混在一起会被拦。合并提交（`merge(...)`）不校验。

## 校验项（`npm run check`）

| 序号 | 校验 | 实现 |
|---|---|---|
| 1 | 所有权：已提交 + 未提交的改动是否越界 | `tools/check-ownership.mjs` |
| 2 | 提交规范：类型标注与改动范围 | `tools/verify-commits.mjs` |
| 3 | 架构边界：跨模块引用、深引用、相对路径越界、外部包白名单 | `tools/checks/boundaries.mjs` |
| 4 | 契约：版本一致性与兼容声明；模块必须有 MODULE.md、自测、唯一出口 | `tools/checks/contracts.mjs` |
| 5 | 事件与服务图谱：死监听、空事件、没人注册的服务、契约里没有的事件名 | `tools/checks/events.mjs` |
| 6 | 资产与数据：规格字段、引用登记、模型文件存在 | `tools/checks/assets.mjs` |
| 7 | 类型检查 `tsc --noEmit` | — |
| 8 | 测试 `vitest run`（全仓） | — |

`--fast` 跳过 7、8；`--module <名字>` 只跑该模块测试；`--no-git` 跳过 1、2。

对比基准用 `mainRef()` 自动挑最新的 main 引用（`local/main` → `origin/main` → `main`，取提交时间最新的），避免节点因为 origin 快照过期而误报。

## 合并算法（`tools/merge.mjs`）

对每个分支独立处理，互不影响：

1. **同步**：`sync()` 抓本机节点到 `refs/nodes/*`，并尝试抓远端。
2. **预检**：越界改动、提交不合规、没有改动 → 跳过该分支，不污染 main。
3. **合并**：`git merge --no-ff`，冲突则 `merge --abort` + `reset --hard` 回到合并前。
4. **依赖**：本次改动涉及 `package.json` / `package-lock.json` 就先 `npm install`。
5. **总测试**：跑 `tools/check.mjs`，失败则硬回滚到合并前的提交，继续下一个分支。
6. 全部处理完打印结果；`npm run publish` 再推远端。

`--batch` 先全部合并再跑一次总测试，失败整体回滚；`--dry-run` 只预检；`--no-test` 只做预检与合并。

## 可视化看板（`tools/dashboard.mjs`）

- 静态快照：`npm run dashboard` → `dashboard/index.html`（已 gitignore）。
- 可交互：`npm run dashboard -- --serve [--port 4173]`，页面可：
  - 看节点状态（领先提交、改动文件、越界、提交问题、冲突风险、最后提交）
  - 看模块功能（职责、发出/监听的事件、服务、契约兼容性、测试数、代码行数）
  - 看兼容性问题汇总与事件/服务图谱
  - 直接**运行任意节点**（dev / test / check），**触发同步、全量校验、合并全部**
- 接口：`GET /`、`GET /api/data`、`POST /api/run`、`GET /api/job?id=`、`POST /api/stop`、`POST /api/tool`（只允许 `sync` `status` `merge` `check`，且仅总控身份）。

## 提案流程

需要改冻结区（`contracts/`、`core/`、`tools/`、根配置、`app/`、`tests/`）或别人的路径时：

1. 写 `proposals/<日期>-<节点名>-<主题>.md`（模板见 `proposals/README.md`），提交到自己分支。
2. 总控合并时评估：批准并自己改契约 / 拒绝并说明 / 转给对应节点。
3. 契约改动会升版本号，各节点同步改自己的 `peerDependencies` 声明。

## 新建节点（`tools/new-agent.mjs`）

```bash
npm run new-agent -- <名字>                                  # 已在 ownership.json 登记过的节点
npm run new-agent -- waves --paths "modules/waves/**"        # 新模块：同时登记所有权
```

做四件事：从本机 integration 克隆到 `ai-<名字>`；把 `origin` 指向远程仓库并加 `local` 远端；创建 `agent/<名字>` 分支；写 `.agent.json` 并更新容器目录的 `workspace.json`。
