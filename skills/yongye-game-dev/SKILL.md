---
name: yongye-game-dev
description: 在《我在永夜打造庇护所》同人 3D 生存游戏仓库（H:/game_self，单仓多副本、多 AI 并行开发）里工作时使用。覆盖开发目的与架构、节点与所有权、提交类型规范、校验与合并流程、可视化看板、常见任务（加模块 / 加数据 / 换美术 / 加事件）、报错排查。触发词：永夜庇护所、yongye-shelter、game_self、诡火、诡潮、诡石、节点、agent/fire、模块开发、提交类型、npm run check、合并分支、协同看板。
agent_created: true
---

# 永夜庇护所 · 协同开发

## 这个项目是什么

《我在永夜打造庇护所》同人 3D 生存游戏：逻辑是真 3D，相机角度固定（2.5D 观感）。核心玩法是「诡火光圈内安全、圈外死域」——守诡火、攒诡石、建防线、扛诡潮。

技术栈：TypeScript 严格模式 + Three.js + Vite，浏览器运行；Zod 校验数据，Vitest 无头测试。逻辑按固定步长推进，与渲染解耦，所以模拟是确定性的，改完可以自己跑测试和数值模拟验证。

**开发目的有三条，架构都是围绕它们设计的：**

1. **省 token**：目录即上下文边界。每个模块一份 `MODULE.md`，契约层极短且稳定，小说设定拆成 `worldbook/` 小文件——只读需要的那几十行。
2. **多 AI 并行不打架**：一个仓库、一套代码，每个 AI 拿一个完整副本 + 独立分支；可改路径由 `ownership.json` 声明，机器强制检查，越界就拒绝合并。
3. **换内容不碰代码**：建筑、诡物、物品、地图是纯 JSON（自动发现）；美术靠 `assets/manifest.json` 映射，缺模型自动用占位体；数值不写死在逻辑里。

## 开工前先做三件事

1. **定位仓库**：默认在 `H:/game_self`。`integration/` 是总控副本（`main` 分支），`ai-<名字>/` 是各节点副本（`agent/<名字>` 分支）。找不到就先问用户路径。
2. **读 `AGENTS.md`**（仓库根，一页）：全局规则、目录与负责人、提交类型、命令速查。
3. **确认自己的身份**：在节点副本里看 `.agent.json` 的 `name`；在 `ownership.json` 的 `owners.<name>` 里确认可改路径。**不确定自己是谁就先问，不要猜。**

## 日常循环

```bash
git fetch origin main && git rebase origin/main   # 拿合并后的最新结果
# 没有远程推送权限时（本机多副本）：git fetch local main && git rebase FETCH_HEAD
# 读 modules/<你>/MODULE.md，按需读契约里相关的那几行
# 改代码或数据
npx vitest run modules/<你>     # 快速自测，只跑自己
npm run check                   # 全量：越界 + 提交规范 + 边界 + 契约 + 事件 + 资产 + 类型 + 测试
git add -A
git commit -m "module(<你>): 描述"
git push origin agent/<你>
```

装依赖用 `npm ci`，不要用 `npm install`（后者可能重写 `package-lock.json`，而它只有总控能改）。

**新建模块后要跑一次安装才能过类型检查**：tsc 靠 `node_modules/@game/<名字>` 软链解析包名，链接在安装时建立。脚手架生成完新模块，tsc 会报 `Cannot find module '@game/<名字>'`——这不是代码错误，跑一次 `npm ci` 就好。

## 三条硬规则

1. **只改自己的路径**（`ownership.json` → `owners.<你的名字>`）。越界会被 `npm run check` 拦下，总控也不会合并。
2. **提交必须标注类型**：

   | 格式 | 用途 | 谁能提 |
   |---|---|---|
   | `module(<模块名>): 描述` | 模块修改：功能或内容 | 该模块节点 |
   | `fix(<模块名>): 描述` | 修 bug，不引入新功能 | 该模块节点；总控可代修 |
   | `global(<范围>): 描述` | 总体修改：契约、核心、工具、配置、入口、集成测试 | 只有总控 |

   `global` 的范围：`contracts` `core` `tools` `config` `app` `tests` `worldbook` `docs` `deps` `build`。
3. **跨模块只走事件**。不 import 别的模块；需要别人的能力就监听它发出的事件，或取用 `contracts/src/services.ts` 里登记的服务。需要新事件、新服务、新共享字段时写提案到 `proposals/`，不要自己改契约。

## 常见任务

| 任务 | 做法 |
|---|---|
| 加一个新模块 | `node skills/yongye-game-dev/scripts/scaffold-module.mjs <名字> "<一句话职责>"` 生成骨架（源码入口、自测、MODULE.md、package.json），再让总控在 `ownership.json` 登记所有权 |
| 加建筑 / 诡物 / 物品 | 往 `data/buildings`、`data/monsters`、`data/items` 丢一个 JSON，字段按 `contracts/src/schemas.ts`；文件自动发现，不用改代码 |
| 换美术模型 | 改 `assets/manifest.json` 里对应 ID 的 `path`；尺寸、朝向、锚点、动画名在同一条目的 `spec` 里；缺模型自动用占位体 |
| 整体换风格 | 改 `assets/style.json`（调色板、光照、雾、相机角度） |
| 改数值 | 改 `data/` 下的 JSON，不改逻辑代码 |
| 加事件 / 服务 / 共享字段 | 写 `proposals/<日期>-<你>-<主题>.md`，总控改契约并升版本号 |
| 查小说设定 | 读 `worldbook/README.md` 索引，按主题只读那一节 |

## 报错排查

| 报错 | 原因 | 修法 |
|---|---|---|
| `越界改动：xxx` | 改了不属于自己的路径 | 挪回自己目录；确实要改就写提案 |
| `提交格式不符` | 首行没按 `module/fix/global` 标注 | `git commit --amend` 改首行 |
| `global 提交只能由总控发起` | 节点提了 `global(...)` | 改成 `module(<你>):` 或写提案 |
| `禁止跨模块引用 @game/xxx` | import 了别的模块 | 改成监听事件或取用契约服务 |
| `契约版本不兼容` | 契约升版了，声明没跟上 | 改 `peerDependencies["@game/contracts"]` 或找总控 |
| `有模块监听 X，但没有任何模块发出它` | 事件断链 | 看 `ownership.json` 的 `eventOwners` 谁负责发出 |
| `资产未登记：xxx` | 数据引用了清单里没有的资产 | 在 `assets/manifest.json` 登记，或找 `assets` 节点 |

## 省 token 清单

- 先读 `MODULE.md` 再读代码；只读契约里相关的那几行，不要通读 `contracts/`。
- 改内容优先改 `data/*.json`，不用读逻辑代码。
- 小说设定查 `worldbook/` 的单个小文件，不要读原文（490 章、333 万字）。
- 自测用 `npx vitest run modules/<你>`，不要每次跑全量。
- 报错信息自带修复线索（类型错误、Schema 校验错误会指出字段和文件）。

## 总控（integration）专属

```bash
npm run sync              # 抓取各节点最新提交（本机副本 + 远端）
npm run status            # 每个节点领先多少、越界、提交问题、冲突风险
npm run merge -- --all    # 逐个合并 + 跑总测试，失败自动回滚该分支
npm run publish           # 把 main 推到远端
npm run dashboard -- --serve   # 可视化看板：http://localhost:4173/
npm run run -- <节点> dev      # 一键运行某个节点的副本
```

合并是逐个分支独立处理的：预检（越界、提交规范）不过就跳过该分支；合并后跑全量校验，失败则硬回滚到合并前的提交，继续下一个。

## 参考文件

- `references/architecture.md`：分层、契约层、事件总线、数据驱动、渲染只读、资产与占位体、确定性模拟。
- `references/workflow.md`：节点与副本、ownership 字段、提交类型、校验项、合并算法、看板、提案流程、契约版本规则。
- 仓库内：`AGENTS.md`（全局规则）、`README.md`（项目总览与路线图）、`worldbook/README.md`（小说设定索引）、各模块 `MODULE.md`。
