# AGENTS.md —— 所有参与开发的 AI 必读

> ## ⚠️ 本文件待重写（技术栈已改为 Godot）
>
> **项目已决定改用 Godot 开发。** 下面这些规则是为**已废弃的 TypeScript 方案**写的，提及的 `npm run check`、`contracts/`、`core/`、`tools/`、`app/`、`tests/`、各模块 `MODULE.md` **均已删除**，照做必然失败。
>
> 保留本文件是为了留存**与引擎无关的协作原则**，迁移时应当沿用：
> 1. 只改自己负责的路径，边界由机器强制检查（`ownership.json` 思路）
> 2. 提交必须标注类型：模块修改 / 修 bug / 总体修改
> 3. 跨模块只走事件或登记过的服务，不直接依赖别人的内部实现
> 4. 共享接口与核心层冻结，改动走提案
> 5. 数值与内容放数据文件，不写死在逻辑里
> 6. 改动要带测试
>
> **仍然有效的文件**：`worldbook/`、`data/**/*.json`、`assets/manifest.json`、`assets/style.json`、`ownership.json`、`tasks/TEMPLATE.md`、`proposals/README.md`。

这个文件是**全局规则**，只有总控（integration）能改。开工前读完这一页，再读你自己模块的 `MODULE.md`，就够你干活了——不需要扫全仓库。

## 1. 项目是什么

《我在永夜打造庇护所》同人 3D 生存游戏：逻辑是真 3D，相机角度固定（2.5D 观感）。核心玩法是「诡火光圈内安全、圈外死域」：守诡火、攒诡石、建防线、扛诡潮。

开发目标是**长期迭代 + 多个 AI 并行**。为了省 token 和避免互相踩踏，仓库定了几条硬规则，下面这些都由脚本强制检查，不靠自觉。

## 2. 铁律

1. **只改自己的路径。** 你的可改范围写在 `ownership.json` 的 `owners.<你的名字>` 里。越界改动会被 `npm run check` 拦下，总控也不会合并。
2. **提交必须标注类型。** 见第 4 节，格式不对会被拒绝合并。
3. **跨模块只走事件。** 不 import 别的模块。需要别人的能力：监听它发出的事件，或取用 `contracts/src/services.ts` 里登记的服务。
4. **契约层与核心层只读。** `contracts/`、`core/`、`tools/`、根配置、`app/`、`tests/` 只有总控能改。需要改动就写提案（`proposals/`），别自己动手。
5. **数值不写死在代码里。** 半径、容量、伤害、波次这类内容放 `data/*.json`。
6. **改动要带测试。** 每个模块必须有 `tests/*.test.ts`，新功能补测试。
7. **不要危险操作。** 不 `git push --force`、不删别人的分支、不改别人的目录、不改 `.agent.json` 以外的本机文件。

## 3. 目录与负责人

| 路径 | 内容 | 谁能改 |
|---|---|---|
| `contracts/` | 共享类型、事件定义、服务接口、数据 Schema。**冻结区** | 总控 |
| `core/` | 事件总线、世界、时钟、随机数、模块调度。**冻结区** | 总控 |
| `tools/` | 校验、合并、看板脚本 | 总控 |
| `app/` | 入口：组装数据、核心、模块、渲染 | 总控 |
| `tests/` | 集成测试（跨模块对不对得上） | 总控 |
| `data/` | 纯内容 JSON：建筑、诡物、物品、地图、配置 | `data` 节点 |
| `assets/` | 美术清单、风格参数、模型、占位体 | `assets` 节点 |
| `render/` | Three.js 渲染层，只读世界状态 | `render` 节点 |
| `modules/<名字>/` | 玩法模块，一个模块一个 AI | 对应节点 |
| `worldbook/` | 小说设定小文件，按主题查 | 总控 |
| `proposals/` | 契约/跨模块改动提案 | 任何人 |

模块之间的唯一通信方式是**事件总线**。事件清单在 `contracts/src/events.ts`。

## 4. 提交类型（强制）

每条提交的首行必须是下面三种之一：

| 格式 | 用途 | 谁能提 |
|---|---|---|
| `module(<模块名>): 描述` | 模块修改：新增或调整功能、内容 | 该模块的节点（范围必须是自己） |
| `fix(<模块名>): 描述` | 修 bug：不引入新功能 | 该模块的节点；总控可替任何模块修 |
| `global(<范围>): 描述` | 总体修改：契约、核心、工具、配置、入口、集成测试 | 只有总控 |

`global` 的范围取自：`contracts` `core` `tools` `config` `app` `tests` `worldbook` `docs` `deps` `build`。

例子：

```
module(fire): 燃料低于两成时发出预警事件
fix(daynight): 修复跨天时时段判断错位
global(contracts): 新增 wave.spawned 事件，契约升到 1.1.0
```

另外：每条提交改动的文件必须落在该范围的所有权内，混在一起就会被拦。

## 5. 你的日常循环

```bash
git fetch origin main && git rebase origin/main   # 先拿总控合并后的最新结果
# 没有远程推送权限时（本机多副本）：git fetch local main && git rebase FETCH_HEAD
# 读 MODULE.md，按需读契约里相关的那几行
# 改代码 / 改数据
npx vitest run modules/<你>       # 快速自测（只跑自己）
npm run check                     # 全量：越界 + 提交规范 + 边界 + 契约 + 类型 + 测试
git add -A
git commit -m "module(<你>): 描述"
git push origin agent/<你>
```

推上去之后不用管合并——总控会跑 `npm run status` 看到你的分支，合并并跑总测试。

**装依赖用 `npm ci`，不要用 `npm install`。** `npm ci` 严格按 `package-lock.json` 安装，不会改动它；`npm install` 可能重写 lock，而 lock 只有总控能改。如果你加了新依赖导致 lock 需要更新，不要提交 lock，在提案里说明。

**新建模块后必须先跑一次 `npm install`（或 `npm ci`）才能过类型检查。** tsc 靠 `node_modules/@game/<名字>` 软链解析包名，链接在安装时建立。脚手架生成完新模块，`@game/<名字>` 还没链接，tsc 会报 `Cannot find module`——这不是代码错误，跑一次安装就好。`package-lock.json` 若被改动，不要提交。

## 6. 命令速查

| 命令 | 作用 |
|---|---|
| `npm run check` | 全量校验，提交前必跑 |
| `npm run check:fast` | 跳过类型检查与测试，只查规则 |
| `npm run check:ownership` | 只查有没有越界 |
| `npm run verify:commits` | 只查提交类型与改动范围 |
| `npm run check:assets` | 数据引用的资产是否登记、模型是否就位 |
| `npx vitest run modules/<你>` | 只跑自己模块的测试 |
| `npm run dev` | 起游戏（默认 5173 端口） |
| `npm run dashboard -- --serve` | 可视化看板：节点、模块、兼容性问题，还能直接在页面上运行节点 |
| `npm run run -- <节点> dev` | 在总控这里一键运行某个节点的副本 |

## 7. 省 token 的做法

- **先读 `MODULE.md`，再读代码。** 模块说明只有几十行，足够定位改动点。
- **只读契约里相关的那几行**，不要通读 `contracts/`。
- **改内容优先改 `data/*.json`**：加一个诡物、物品、建筑只是填一张表，不用读逻辑代码。
- **换美术只改 `assets/manifest.json`**：资产 ID 到文件的映射，代码里只有 ID。
- **小说设定查 `worldbook/`**：按主题分成小文件，需要哪节读哪节，不要读原文。
- **用 `npx vitest run modules/<你>` 而不是全量测试**，改完先跑小的。
- **报错信息里有修复线索**：类型错误、Schema 校验错误都直接指出字段和文件。

## 8. 需要别人的东西怎么办

| 你需要 | 做法 |
|---|---|
| 新事件 / 新服务 / 新共享字段 | 写 `proposals/<日期>-<你>-<主题>.md`，说明要加什么、为什么、影响哪些模块 |
| 新的数据条目（建筑、诡物…） | 同样写提案给 `data` 节点；总控可能把某个数据子目录划给你 |
| 新依赖 | 写提案；模块自己的 `package.json` 可以加依赖，但根 `package.json` 只有总控能改 |
| 别的模块修 bug | 写提案或在任务单里留言，不要自己改 |

## 9. 契约版本

`contracts/package.json` 的版本号是全体模块的共同基准，模块在 `peerDependencies["@game/contracts"]` 里声明自己依赖的范围。规则：

- 新增字段、新增事件、新增可选属性 → 升次版本号（1.0.0 → 1.1.0）
- 删字段、改语义、改类型 → 升主版本号（1.x.x → 2.0.0），且必须通知所有节点
- 契约升了版本，模块要同步改自己的声明，否则 `npm run check` 会报不兼容

## 10. 常见报错对照

| 报错 | 原因 | 修法 |
|---|---|---|
| `越界改动：xxx` | 改了不属于自己的路径 | 挪回自己的目录；确实要改就写提案 |
| `提交格式不符` | 首行没按 `module/fix/global` 标注 | `git commit --amend` 改首行 |
| `禁止跨模块引用 @game/xxx` | import 了别的模块 | 改成监听事件或取用契约服务 |
| `契约版本不兼容` | 契约升版了，你的声明没跟上 | 改 `peerDependencies` 或找总控 |
| `有模块监听 X，但没有任何模块发出它` | 事件断链 | 检查谁该发这个事件 |
| `资产未登记：xxx` | 数据里引用了清单里没有的资产 | 在 `assets/manifest.json` 登记，或找 `assets` 节点 |
