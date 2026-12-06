# 永夜庇护所（yongye-shelter）

《我在永夜打造庇护所》同人 3D 生存游戏。逻辑是真 3D，相机角度固定（2.5D 观感）。

> ## ⚠️ 技术栈已变更：迁移到 Godot
>
> **本项目已决定改用 Godot 开发。** 下面这份文档描述的是**已废弃的 TypeScript + Three.js 方案**，其中的 `npm` 命令、目录结构、工具链均已删除，**不要照着执行**。
>
> 保留它只是为了留存设计思路：数据驱动、契约冻结、目录即上下文边界、模块只走事件通信——这些原则与引擎无关，迁移到 Godot 时应当沿用。
>
> **仍然有效的部分**：`worldbook/`（小说设定）、`data/**/*.json`（数值与内容）、`assets/manifest.json` + `assets/style.json`（资产清单与风格参数）。
>
> 待办：按 Godot 的目录与资源体系重写本文件与 `AGENTS.md`。

## 开发目的

这个项目要**长期迭代**，并且由**多个 AI 并行开发**。所以架构优先解决三件事：

1. **省 token**：目录即上下文边界。每个模块一份 `MODULE.md`，契约层极短且稳定，小说设定拆成 `worldbook/` 小文件，AI 只读它需要的那几十行。
2. **多 AI 并行不打架**：一个仓库、一套代码，每个 AI 拿一个完整副本 + 独立分支；谁能改哪些路径由 `ownership.json` 声明，机器强制检查，越界就拒绝合并。
3. **换内容不碰代码**：建筑、诡物、物品、地图是纯 JSON；美术靠 `assets/manifest.json` 映射，缺模型自动用占位体；数值不写死在逻辑里。

## 技术栈

TypeScript（严格模式）+ Three.js + Vite，浏览器运行；Zod 做数据校验，Vitest 跑无头测试。逻辑按固定步长推进，和渲染帧率解耦，所以模拟是确定性的——AI 改完能自己跑测试和数值模拟验证，不用截图看。

## 快速开始

```bash
npm ci               # 按 lock 安装依赖（不要用 npm install，它可能重写 lock）
npm run dev          # 打开 http://localhost:5173/
npm run check        # 全量校验：越界 + 提交规范 + 边界 + 契约 + 类型 + 测试
npm run dashboard -- --serve    # 协同看板：http://localhost:4173/
```

## 仓库结构

```
contracts/     契约层：共享类型、事件定义、服务接口、数据 Schema（冻结，仅总控可改）
core/          核心层：事件总线、世界、时钟、随机数、模块调度（冻结）
modules/       玩法模块，一个模块一个 AI，各自带 MODULE.md 与自测
  fire/          诡火安全圈、燃料、熄灭
  daynight/      昼夜时段切换
data/          纯内容 JSON：建筑、诡物、物品、地图、配置（自动发现，加文件即生效）
assets/        美术：manifest 清单、style 风格参数、模型、占位体
render/        Three.js 渲染层：只读世界状态，不写游戏数据
app/           入口：组装数据、核心、模块、渲染
tests/         集成测试：跨模块对不对得上
tools/         总控脚本：校验、合并、看板、运行节点
worldbook/     小说设定，按主题拆成小文件
tasks/         任务单（总控派活用）
proposals/     冻结区改动提案
```

模块之间**只通过事件总线通信**，事件清单在 `contracts/src/events.ts`；需要同步调用时用契约层登记的服务（`contracts/src/services.ts`）。

## 多 AI 协同

### 一个仓库，多个完整副本

```
H:\game_self\
├── integration\      main 分支 · 总控 AI：合并各分支、跑总测试、发布
├── ai-fire\          agent/fire 分支 · 完整代码副本，可独立安装、测试、运行
├── ai-daynight\      agent/daynight 分支
├── ai-render\        agent/render 分支
├── ai-assets\        agent/assets 分支
└── ai-data\          agent/data 分支
```

所有副本共用同一个远程仓库。每个副本都是完整一套代码，所以任何节点都能单独跑起来看效果。

### 边界靠机器强制

`ownership.json` 声明每个节点能改的路径（默认拒绝）。三条自动检查：

- **越界检查**：`npm run check:ownership`，改到别人的路径直接报错
- **提交规范**：`npm run verify:commits`，每条提交必须标注类型
- **架构边界**：模块不许 import 别的模块，只许走事件和契约服务

### 提交类型（强制）

| 格式 | 用途 | 谁能提 |
|---|---|---|
| `module(<模块名>): 描述` | 模块修改：功能或内容 | 该模块节点 |
| `fix(<模块名>): 描述` | 修 bug | 该模块节点；总控可代修 |
| `global(<范围>): 描述` | 总体修改：契约、核心、工具、配置、入口 | 只有总控 |

### 合并流程（总控）

```bash
npm run sync            # 拉取所有分支
npm run status          # 看每个节点领先多少、有没有越界和提交问题
npm run merge -- --all  # 逐个合并 + 跑总测试，失败自动回滚该分支
npm run publish         # 把 main 推到远端
```

各节点 `git fetch origin main && git rebase origin/main` 拿到合并结果，继续开发。没有远程推送权限时（本机多副本），节点可以用 `git fetch local main && git rebase FETCH_HEAD`——`local` 远端指向本机的 integration 副本。

## 可视化看板

```bash
npm run dashboard              # 生成静态快照 dashboard/index.html
npm run dashboard -- --serve   # 可交互：http://localhost:4173/
```

看板内容：节点状态（领先提交、改动文件、越界、提交问题、冲突风险）、模块功能（职责、发出/监听的事件、服务、契约兼容性、测试数）、兼容性问题汇总（事件断链、契约不兼容、资产缺失、合并冲突风险），以及事件与服务图谱。`--serve` 模式下可以直接在页面上运行任意节点、触发同步与合并。

## 常用命令

| 命令 | 作用 |
|---|---|
| `npm run check` | 全量校验，提交前必跑 |
| `npm run check:fast` | 只查规则，跳过类型与测试 |
| `npx vitest run modules/fire` | 只跑某个模块的测试 |
| `npm run run -- fire dev` | 一键运行某个节点的副本（多节点可同时跑，端口自动分配） |
| `npm run new-agent -- waves --paths "modules/waves/**"` | 新建一个节点 |
| `npm run status` | 各节点状态与合并建议 |

## 新增东西怎么加

| 想加 | 做法 |
|---|---|
| 一个新模块 | 建 `modules/<名字>/`（`src/index.ts`、`tests/`、`MODULE.md`、`package.json`），别名自动扫描；在 `ownership.json` 登记所有权；`npm run new-agent -- <名字>` |
| 一个新建筑 / 诡物 / 物品 | 往 `data/buildings` 等目录丢一个 JSON，自动发现并校验；资产 ID 要在 `assets/manifest.json` 登记 |
| 换美术模型 | 改 `assets/manifest.json` 里对应 ID 的 `path`；规格（尺寸、朝向、锚点、动画名）也在那里，缺模型时自动用占位体 |
| 整体换风格 | 改 `assets/style.json`（调色板、光照、雾、相机角度） |
| 新事件 / 新服务 | 写 `proposals/` 提案，总控改契约并升版本号 |

## 路线图

小说前 20 章的最小闭环优先，之后按模块铺开：

1. **已就绪**：诡火安全圈 + 燃料 + 熄灭；昼夜时段；固定相机 3D 渲染（占位体）；地图字符画生成地形
2. **下一步**：诡石经济与捕兽夹、建造与升级树、诡潮波次与诡物 AI、农田与异宝
3. **之后**：绞肉机立体防线（高打低）、养殖与工坊、NPC 站点与坊市、势力与战争

设定细节查 `worldbook/`；完整剧情与游戏化提取见 `worldbook/00-总览.md`。

## 参与开发

先读 `AGENTS.md`（全局规则，一页读完），再读你要负责的 `MODULE.md`。

给 AI 用的上手包在 `skills/yongye-game-dev/`：项目定位、三条硬规则、日常循环、常见任务、报错排查，加一份模块脚手架。也可以直接装到 WorkBuddy 里用（`H:/game_self/yongye-game-dev.zip`）。
