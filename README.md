# 永夜庇护所（yongye-shelter）

《我在永夜打造庇护所》同人 3D 生存游戏。逻辑是真 3D，相机角度固定（2.5D 观感）。

**核心一句话**：黑夜降临，诡物肆虐，只有诡火的光圈内是安全的——守住火、攒诡石、建防线、扛过诡潮。

## 技术栈

**Godot 4.5 + GDScript**，3D 渲染（Forward+）。数据驱动 + 固定步长模拟。

之前用过 TypeScript + Three.js，代码已全部移除（见文末"历史"）。当前只有 Godot。

## 开发目的

这个项目要**长期迭代**。架构优先解决三件事：

1. **省 token**：目录即上下文边界。每个模块一份 `MODULE.md`，契约层极短且稳定，小说设定拆成 `worldbook/` 小文件，AI 只读它需要的那几十行。
2. **改内容不碰代码**：建筑、诡物、物品、地图是纯 JSON；美术靠 `assets/manifest.json` 映射，缺模型自动用占位体；数值不写死在逻辑里。
3. **AI 能自己验证**：逻辑按固定步长推进、与渲染解耦，所以能无头跑测试和数值模拟——AI 改完自己跑，不用截图看。

## 快速开始

```bash
# 首次：刷新 Godot 的全局类缓存（新增 class_name 脚本后也要跑）
godot --headless --path . --import

# 全量校验（边界/契约 + 核心层 + 模块 + 集成）
bash tools/check.sh

# 只跑快速校验（跳过集成测试）
bash tools/check.sh --fast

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
  module.gd              模块基类
  event_bus.gd           事件总线（autoload）
  data.gd                数据加载与校验（autoload）
  game.gd                主控：装配模块、推进固定步长、服务登记（autoload）
  clock.gd  rng.gd       时钟与确定性随机数
modules/                 玩法模块 · 一个目录一个负责人
  fire/                  诡火：安全圈、燃料、升级
  daynight/              昼夜
  economy/               诡石账本 + 捕兽夹
render/                  3D 表现层：占位体工厂、场景构建（只读状态）
scenes/                  主场景与 HUD
data/                    纯 JSON 内容：建筑、诡物、地图、配置
assets/                  manifest.json（ID→规格）、style.json（相机/光照）
worldbook/               小说设定，按主题拆成 13 个小文件
tests/                   core_test / modules_test / integration_test
tools/                   check.gd（边界契约校验）、check.sh（一键全量）
ownership.json           路径所有权（谁能改哪些目录）
proposals/               契约变更提案
tasks/                   任务单模板
```

## 核心设计

**数据是唯一事实源。** `data/**/*.json` 保留 JSON，**不转成 Godot Resource（.tres）**。理由：数值改动 diff 清晰、AI 填表成本最低、多人并行时冲突好解。校验在加载时做一次。

**模块之间只走事件或服务。** 模块不 import 别的模块，需要别人的能力就监听它发的事件，或取用 `core/services.gd` 里登记的服务。加新模块不用改老模块。

**逻辑不依赖渲染。** 模块只持有状态、不碰节点；`render/` 订阅事件、读世界状态，不写回游戏数据。所以能无头测试。

**契约冻结。** `core/events.gd` 与 `core/services.gd` 只有总控能改，模块要改走 `proposals/` 提案。

## 已实现

| 模块 | 状态 | 说明 |
|---|---|---|
| 诡火 | ✅ | 安全圈随燃料线性收缩、熄灭与重燃、3 级升级（保留燃料比例）、3 个升级词条数据已备 |
| 昼夜 | ✅ | 白昼/黄昏/永夜三阶段，跨天事件 |
| 诡石经济 | ✅ | 账本、击杀入账、余额守卫 |
| 捕兽夹 | ✅ | 完整状态机：抛夹→咬钩→拉回→补刀，含超时落空、耐久损坏 |
| 3D 表现 | ✅ | 占位体地形与建筑、固定相机、诡火点光源+地面光环、HUD |

**已验证的数值事实**：捕兽夹单靠自身入不敷出（夹子造价 3，猴头鬼收益 1）。它不是赚钱手段，真正的收入要靠箭塔击杀和更高阶诡物——这条已写进集成测试，避免以后误调数值。

## 下一步

1. **建造与升级树**：放置建筑、升级三选一、箭塔射击
2. **诡潮与诡物 AI**：波次调度、诡物趋光、箭塔目标选择
3. **农田与异宝**

美术到位后：把 `assets/manifest.json` 里对应条目的 `kind` 改成 `model` 并填 `file`，渲染层会优先加载真实模型，失败回退占位体——代码一行不用改。

## 参与开发

先读 `AGENTS.md`（全局规则，一页读完），再读你要负责的 `MODULE.md`。

## 历史

曾用 TypeScript + Three.js + Vite 实现（提交 `d320019` 之前）。因改用 Godot，代码与工具链已全部移除，保留 `worldbook/`、`data/**/*.json`、`assets/*.json` 与协作规则。完整历史在 GitHub `Fboxtt/my_game.git`，需要时 `git checkout d320019 -- <路径>` 取回。
