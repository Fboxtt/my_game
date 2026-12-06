# 永夜庇护所（yongye-shelter）

《我在永夜打造庇护所》同人 3D 生存游戏。逻辑是真 3D，相机角度固定（2.5D 观感）。

**核心一句话**：黑夜降临，诡物肆虐，只有诡火的光圈内是安全的——守住火、攒诡石、建防线、扛过诡潮。

## 技术栈

**Godot 4.5 + GDScript**，3D 渲染（Forward+）。数据驱动 + 固定步长模拟。

之前用过 TypeScript + Three.js，代码已全部移除（见文末"历史"）。当前只有 Godot。

## 开发目的

这个项目要**长期迭代、多 AI 协作**。架构优先解决四件事：

1. **省 token**：目录即上下文边界。每个模块一份 `MODULE.md`，契约层极短且稳定，小说设定拆成 `worldbook/` 小文件，AI 只读它需要的那几十行。
2. **改内容不碰代码**：建筑、诡物、物品、地图是纯 JSON；美术靠 `assets/manifest.json` 映射，缺模型自动用占位体；数值不写死在逻辑里。
3. **AI 能自己验证**：逻辑按固定步长推进、与渲染解耦，所以能无头跑测试和数值模拟——AI 改完自己跑，不用截图看。
4. **多 AI 不互相踩**：每个模块自包含（实现 + 清单 + 自测 + 说明），新增模块不用改主场景；路径越界和提交规范由工具强制拦截。

## 快速开始

```bash
# 全量校验（边界契约 + 核心 + 守卫 + 模块自测 + 集成 + 主场景冒烟）
bash tools/check.sh

# 快速校验（跳过集成与冒烟）
bash tools/check.sh --fast

# 协作看板：模块、兼容性、节点、任务单、提案
bash tools/board.sh

# 在独立工作区跑任意 git 节点
bash tools/node.sh agent/fire check

# 运行游戏
godot --path .
```

找不到 `godot` 时用环境变量指定：

```bash
GODOT=/h/tools/godot/Godot_v4.5.1-stable_win64_console.exe bash tools/check.sh
```

## 目录

```
project.godot            Godot 项目配置（autoload：Bus / Data / Game）
core/                    核心层 · 冻结区
  events.gd              事件登记表（契约）
  services.gd            服务登记表（契约）
  contract.gd            契约版本号
  module.gd              模块基类
  module_loader.gd       按 module.json 自动发现并装配模块
  event_bus.gd           事件总线（autoload）
  data.gd                数据加载与校验（autoload）
  game.gd                主控：装配模块、推进固定步长、服务登记（autoload）
  clock.gd  rng.gd       时钟与确定性随机数
modules/                 玩法模块 · 一个目录一个负责人
  <名字>/
    <名字>.gd            实现
    module.json          清单：provides/requires/emits/subscribes/data
    test.gd              自测（check.sh 自动发现）
    MODULE.md            模块说明
  fire/ daynight/ economy/ player/ monsters/ waves/ build/ nav/ gameover/ loot/   已实现
render/                  3D 表现层：占位体工厂、场景构建、角色与诡物节点（只读状态）
scenes/                  主场景与 HUD
data/                    纯 JSON 内容：建筑、诡物、物品、地图、配置
assets/                  manifest.json（ID→规格）、style.json（相机/光照）
worldbook/               小说设定，按主题拆成 13 个小文件
tests/                   testkit.gd（测试基类）、fakes/（假服务）、
                         core_test / integration_test / main_smoke
tools/                   check.gd（边界契约）、guard.gd（所有权守卫）、
                         board.gd（看板）、check.sh / board.sh / node.sh / new_module.sh
docs/ROADMAP.md          内容路线图：到底要做什么、交给谁
ownership.json           路径所有权（谁能改哪些目录）
proposals/               契约变更提案
tasks/                   任务单（其他 AI 的完整上下文）
```

## 怎么玩

```bash
godot --path .
```

- **方向键 / WASD**：按住持续移动角色，松开停下（会绕开岩石）
- **鼠标左键点地面**：角色走过去
- **鼠标右键点地面**：朝那一点抛捕兽夹（人要在光圈内、落点在圈外、距离 1~8 米）
- **左上面板按钮**：投入诡石续命（1 诡石 = +10 燃料）、抛夹、拉回、补刀刨尸
- **建造箭塔/地刺**：点"建造"按钮进入放置模式（地面光圈绿=可放、红=不可放），
  左键点地面落建筑，右键或 Esc 取消；下方建筑列表可逐座升级（弹三选一词条）或拆除

一个循环：白天抛夹赚点诡石 → 入夜前把火喂饱、沿路布塔 → 夜里诡物从圈外扑向诡火，
进光圈被烧死（给你诡石）、贴上火就抽燃料 → 天亮收波。

## 核心设计

**数据是唯一事实源。** `data/**/*.json` 保留 JSON，**不转成 Godot Resource（.tres）**。理由：数值改动 diff 清晰、AI 填表成本最低、多人并行时冲突好解。校验在加载时做一次。

**模块自包含。** 每个模块目录里实现、清单、自测、说明齐全。模块之间不 import，只走事件或 `core/services.gd` 登记的服务。**新增模块不用改 `scenes/`**——主场景通过 `ModuleLoader` 自动发现并装配。

**模块清单是对外声明。** `module.json` 声明 provides / requires / emits / subscribes，校验器会对照源码：源码用到但没声明 → 报错（别人可能因此踩坑）；声明了但没实现 → 警告。

**逻辑不依赖渲染。** 模块只持有状态、不碰节点；`render/` 订阅事件、读世界状态，不写回游戏数据。所以能无头测试。

**契约冻结且有版本。** `core/events.gd` 与 `core/services.gd` 只有总控能改，版本号在 `core/contract.gd`。模块在 `module.json` 声明需要的版本，不兼容会被立刻指出。

**规则由工具强制，不靠自觉。** 路径越界、提交信息不合规、清单与源码不一致、契约版本不兼容——全部由 `bash tools/check.sh` 拦下。

## 已实现

| 模块 | 状态 | 说明 |
|---|---|---|
| 诡火 | ✅ | 安全圈随燃料线性收缩、熄灭与重燃、被诡物抽燃料、3 级升级（保留燃料比例） |
| 昼夜 | ✅ | 白昼/黄昏/永夜三阶段，跨天事件 |
| 诡石经济 | ✅ | 账本、击杀入账、余额守卫 |
| 捕兽夹 | ✅ | 完整状态机：抛夹→咬钩→拉回→补刀，含超时落空、耐久损坏 |
| 玩家角色 | ✅ | 左键点地移动（沿寻路路径）、生命值、安全判定、抛夹起点跟着人走 |
| 诡物 | ✅ | 趋光/追人移动、光圈灼烧、攻击诡火与圈外玩家、死亡结算、天亮撤退 |
| 诡潮 | ✅ | 入夜开波、数量随天数递增封顶、放完死光提前收波、天亮收波 |
| 建造与防线 | ✅ | 建造/升级鼠标交互、地面预览、箭塔自带供能可补充、地刺、升级三选一词条 |
| 网格寻路 | ✅ | A* 绕开岩石、飞行单位直线飞、确定性路径 |
| 失败结算 | ✅ | 火灭/玩家死亡触发 game.over、结算画面、干净重开 |
| 异宝掉落 | ✅ | 白→绿→蓝→黄→紫→红→七彩品级、击杀掉落、背包与出售 |
| 3D 表现 | ✅ | 占位体地形/建筑/角色/诡物、固定相机、诡火点光源+地面光环、HUD、结算界面 |

**校验现状**：全量 `bash tools/check.sh` 全绿（核心 75 + 10 个模块 386 + 集成 74 + 主场景冒烟 63），
契约已升至 1.4（28 事件 / 10 服务 / 10 模块）。

**已验证的数值事实**（都写进了测试，避免以后误调）：

1. **捕兽夹单靠自身入不敷出**：夹子造价 3，猴头鬼收益 1，一轮净亏 2。
2. **诡潮才是收入来源**：2 级诡火撑过一夜，3 只诡物全被烧死，净赚 5 诡石。
3. **入夜前必须续命**：1 级诡火不续命，到入夜时燃料只剩 8.4/30，光圈缩到 1.4 米——
   比诡物的攻击距离 1.5 米还小，贴上来的诡物烧不掉。续命两次就能撑过整夜。
4. **火越大越安全**：半径越大，诡物在光圈里走的路越长、烧得越久。
5. **箭塔不能靠钱包供能**：开局 10 诡石全用来建塔后余额为 0，按旧规则箭塔永远停火；
   现在每塔自带 24 发供能，打空后花 5 诡石补满，建完立刻能打。

**当前没有**：真实美术资产、胜利结算（目前只有失败）、任务 15 的大地图。

## 下一步

完整路线图见 **`docs/ROADMAP.md`**——那里列了要做哪些内容、分别交给谁、依赖关系。
任务单在 `tasks/`，其他 AI 拿到任务单 + `AGENTS.md` + 对应 `MODULE.md` 就能开工。

阶段一任务 01~06 已在 `agent/integration` 分支完成：建造与升级树、箭塔与地刺、
失败结算、诡物攻击玩家、网格寻路、升级三选一词条。建造/升级交互也已接到主场景。

数值模拟：`bash tools/sim_towers.gd`（用 Godot `--script` 跑）对比 3 座 1 级塔与 1 座 3 级塔。

美术到位后：把 `assets/manifest.json` 里对应条目的 `kind` 改成 `model` 并填 `file`，
渲染层会优先加载真实模型，失败回退占位体——代码一行不用改。

## 参与开发

先读 `AGENTS.md`（全局规则，一页读完），再读你要负责的 `MODULE.md` 和任务单。

日常循环：

```bash
bash tools/check.sh --fast     # 确认起点是绿的
# 改代码 / 改数据 / 补 test.gd / 同步 module.json
bash tools/check.sh            # 全量，必须全绿
git commit -m "module(<你>): 描述"
git push origin agent/<你>
```

## 历史

曾用 TypeScript + Three.js + Vite 实现（提交 `d320019` 之前）。因改用 Godot，代码与工具链已全部移除，保留 `worldbook/`、`data/**/*.json`、`assets/*.json` 与协作规则。完整历史在 GitHub `Fboxtt/my_game.git`，需要时 `git checkout d320019 -- <路径>` 取回。

远程 `agent/fire` 分支是 TypeScript 时代的旧分支，已过期。
