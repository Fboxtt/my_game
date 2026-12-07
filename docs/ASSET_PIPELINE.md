# 资产管线 —— game_source（源）→ integration（运行时）

> 本文说明美术资产的**源与产物关系**。任何 AI 要**修改模型**、**补资产**或**查资产从哪来**，先读本文。
>
> 相关：[`ART_ASSET_LIST.md`](ART_ASSET_LIST.md)（资产清单）、[`ART_STYLE.md`](ART_STYLE.md)（风格与运动规则）、
> [`ART_ASSETS.md`](ART_ASSETS.md)（精度档位）、[`MASTER_TASKBOARD.md`](MASTER_TASKBOARD.md)（任务总表）

---

## 0. 一句话

**`game_source` 是源，`integration/assets/` 是产物。要改模型必须回源库改，integration 里的 GLB 改不了。**

```
H:\game_source\                     源库（250M，本地，不推 GitHub）
  ├─ GLB 源文件                     ← 改这里
  ├─ OBJ zip 源文件                 ← Blender 二次加工用
  ├─ Blender 生成脚本（20 个）       ← 可复现：改脚本重跑即可
  ├─ 缩略图（112 张）
  └─ 预览页 / 画廊（16 个）
            │
            │  register_assets.py（登记 + 可选复制）
            ▼
H:\game_self\integration\assets\    运行时（19M，进 Git）
  ├─ models/*.glb                   ← 产物，不要手改
  └─ manifest.json                  ← 资产索引（file / spec / tris / source）
```

---

## 1. 两个库各有什么

| 能力 | game_source（源） | integration（运行时） |
|---|---|---|
| GLB | 106 个（含批次源） | 131 个（带 `p1_`/`p2_`/`ref_` 前缀） |
| **Blender 生成脚本** | ✅ 20 个 | ❌ 只有 `tools/gen_models.py` |
| **OBJ 源文件** | ✅ 126M | ❌ 无 |
| **缩略图** | ✅ 112 张 | ❌ 无 |
| 预览页 / 画廊 | ✅ 16 个 | ❌ 无（资源台有 3D 查看器） |
| manifest 索引 | ❌ 无 | ✅ 唯一 |
| 被 Godot 加载 | ❌ 否 | ✅ 是 |

**关键推论**：integration 里的 GLB 是**产物**。在 Godot 里改它不会回流到源库，
下次重跑生成脚本就被覆盖。**所有模型修改必须在 game_source 做。**

---

## 2. 三类资产，可复现性不同

这是最重要的一节——决定「这个模型能不能重新生成」。

| 类别 | 特征 | 源库位置 | 怎么改 |
|---|---|---|---|
| **程序化（可复现）** | 有 Blender 生成脚本 | `batch1/` `batch2/` `ref_tower/` `environments/arrow_tower_procedural/` | **改脚本 → 重跑**。脚本即规格，参数化可调 |
| **文生 3D（不可复现）** | 有 OBJ zip，无生成脚本 | `characters/wasteland_survivor/` `environments/building_fire/` `environments/building_arrow_tower/` | 只能在 Blender 手工改，或重新生成（结果不可控） |
| **integration 侧生成** | 源库无对应 | 由 `integration/tools/gen_models.py` 生成 | 改 `gen_models.py` |

**实测覆盖**（2026-12-07）：

- 131 个模型里 **97 个有源库对应**（可回源）
- **33 个无源库**：`item` 16、`fx` 11、`tile` 3、`building` 2、`monster` 1
  —— 这 33 个要么是 `wp04-proc` 生成，要么是图标/特效类

> ⚠️ **`item_guishi` / `item_blueprint` 是 `kind: "icon"`（PNG 图标）**，
> 源库里的同名 GLB 是**另一回事**。`register_assets.py` 默认跳过它们，
> 否则 UI 图标会被模型覆盖。详见第 5 节。

---

## 3. 资产 ID 与文件名的对应

integration 的 `manifest.json` 用**无前缀**的资产 ID，文件名带批次前缀：

| 资产 ID | integration 文件 | game_source 源文件 |
|---|---|---|
| `monster_monkey_ghost` | `assets/models/p1_monster_monkey_ghost.glb` | `batch1/monster_monkey_ghost.glb` |
| `building_farm` | `assets/models/p2_building_farm.glb` | `batch2/models/building_farm.glb` |
| `building_arrow_tower_ref` | `assets/models/ref_building_arrow_tower_ref.glb` | `ref_tower/models/building_arrow_tower_ref.glb` |
| `building_fire` | `assets/models/building_fire.glb`（**无前缀**） | ⚠️ 见下 |

### ⚠️ 两个例外：手工贴图版

`building_fire` 和 `building_arrow_tower` 在 integration 里是**无前缀**的
**手工贴图版**（文生 3D 降贴图 + 校正脚底锚点），源库 `batch2/models/` 里
的同名 GLB 是**程序化版**——**两者是不同模型**。

`register_assets.py` 的 `PRESERVE` 集合会跳过这两个 ID。
**不要因为同名就把它们当成同一个模型。**

---

## 4. 怎么改一个模型

### 4.1 程序化资产（有生成脚本）

```bash
# 1. 在源库改脚本
cd H:\game_source\batch2
# 编辑 gen_static.py / gen_dynamic.py / batch2_common.py

# 2. 重跑生成（Blender）
blender --background --python gen_static.py

# 3. 校验（面数/锚点/骨架/动画）
blender --background --python verify_batch2.py

# 4. 登记进 integration（先 dry-run 看改动）
cd H:\game_source
python register_assets.py            # 预览
python register_assets.py --apply --copy   # 写入 + 复制 GLB
```

### 4.2 文生 3D 资产（无生成脚本）

只能手工改：解压 OBJ zip → Blender 编辑 → 导出 GLB → 放回源库 → 登记。

### 4.3 登记脚本的三种模式

```bash
python register_assets.py                      # dry-run，只看会改什么（默认）
python register_assets.py --apply              # 写入 manifest，不复制 GLB
python register_assets.py --apply --copy       # 写入 + 复制 GLB
python register_assets.py --apply --force      # 允许覆盖 manifest 已有的 spec 值
python register_assets.py --integration <路径>  # 指定 integration 位置
```

**默认「只补缺失」**——manifest 里已有的 `size` / `anims` / `tris` / `color` 不会被覆盖。
理由：Godot 侧可能有人手工调过值，无脑覆盖会冲掉。**要覆盖必须显式加 `--force`。**

路径不写死：`game_source` 根从脚本位置推导，`integration` 可用环境变量
`GAME_INTEGRATION` 或 `--integration` 指定。

---

## 5. ⚠️ 登记脚本会造成的两类破坏

dry-run 实测抓到（旧版会静默造成）：

### 5.1 图标被模型覆盖

`item_guishi` / `item_blueprint` 在 manifest 里是：

```json
{ "kind": "icon", "file": "res://assets/icons/item_guishi.png",
  "spec": { "size": [64, 64, 0], "proxy": "quad" } }
```

源库 `batch2/models/` 里有同名 GLB。**旧版会把它们改成 `kind: "model"`、
`file` 指向 GLB、`size` 改成模型尺寸 —— UI 里的物品图标直接坏掉。**

现在默认跳过 `kind: "icon"` 的资产，`--force` 才覆盖。

### 5.2 颜色算法错误（93 处待修）

`spec.color` 被 `render/proxy_factory.gd` 用于**占位代理模型**（资产未加载时显示的方块）。

旧版 sRGB 换算把线性 `baseColorFactor` 当 sRGB 再转一次：

| 资产 | 源 GLB 线性值 | 旧版算出 | 正确值 |
|---|---|---|---|
| `monster_monkey_ghost` | `ghost_fur` `[0.254, 0.044, 0.044]` | `#0d0101` | `#8a3b3b` |

**manifest 里 70 个资产的 color 是近黑值（`#000000` 等）**，
意味着这些资产在代理状态下会显示成**纯黑方块**。

算法已在 `register_assets.py` 修正，但 **manifest 里的 93 处错误值尚未修**
（用户决定写成任务派给子 AI）。修法：

```bash
python register_assets.py --apply --force   # 用修正后的算法重算全部 color
```

⚠️ 修之前先跑 `bash tools/check.sh` 确认基线，改完再跑一次。

---

## 6. 资源台里的源库信息

资源台（`tools/hub/`）已接入源库：

| 界面位置 | 显示内容 |
|---|---|
| 资产卡片缩略图 | 源库缩略图（替代「3D · N 面」文字占位），列表不必逐个实时渲染 3D |
| 资产卡片标签 | `可复现`（有生成脚本） |
| 详情侧栏「源库 game_source」 | 源 GLB、OBJ 源、生成脚本链接、可复现性、改法提示 |
| 统计栏 | `缩略图` / `可复现` 数量 |

**匹配规则**：只对带批次前缀（`p1_`/`p2_`/`ref_`）的资产匹配源库——
避免把 `building_fire` 这类手工贴图版错配到源库的程序化版。

**安全**：`/src/*` 路由拒绝 `背景/`（未授权小说原文）、`参考图片/` 和所有 `*.txt`，
返回 403。服务只监听 `127.0.0.1`，但界面会列文件路径，不挡等于给了读取入口。

---

## 7. Git 与备份

| 库 | 远程 | 状态 |
|---|---|---|
| `integration` | GitHub `Fboxtt/my_game`（**公开**） | 已推送 |
| `game_source` | **无**（用户要求暂不推送） | 仅本地 git，2 个提交 |

**game_source 已本地提交**（`98e04fb`、`5fe16fa`），有版本保护但**没有异地备份**。
250M 资产只存在于一块硬盘上 —— **硬盘故障会全丢**。

`.gitignore` 已排除 `背景/`、`参考图片/`、`*.txt`（未授权小说原文）。
**若将来要推 GitHub，必须先确认这些规则仍生效** —— 公开仓库分发未授权小说是侵权。

Git LFS 已安装（`git-lfs 3.7.0`），`.gitattributes` 规则覆盖
`*.glb` / `*.zip` / `*.blend` / `*.fbx` / `*.obj` / 音频 / 大贴图。
小预览图（PNG/JPG）**故意不进 LFS**，否则每条记录都产生一次 LFS 请求。

---

## 8. 给 AI 的硬规则

1. **改模型去 `game_source`**，不要改 `integration/assets/models/` 里的 GLB（会被覆盖）。
2. **登记前先 dry-run**：`python register_assets.py` 不带 `--apply` 只预览。
3. **不要无脑 `--force`**：会冲掉 Godot 侧手工调过的值，也会把图标覆盖成模型。
4. **`building_fire` / `building_arrow_tower` 是手工贴图版**，与源库 batch2 的同名程序化版不是同一个模型。
5. **文生 3D 资产不可复现**（`wasteland_survivor` 44MB 无骨骼无动画），改之前先看资源台的「可复现」标记。
6. **不要提交 `背景/`、`参考图片/`、`*.txt`** —— 未授权小说原文。
7. **改 `manifest.json` 后跑 `bash tools/check.sh`** —— 有资产规格与文档一致性校验。

---

## 9. 已知缺口

| 缺口 | 说明 |
|---|---|
| **93 处 color 错误** | 70 个近黑值，代理模型显示纯黑方块。算法已修，manifest 未修（第 5.2 节） |
| **33 个模型无源库** | `item` 16 / `fx` 11 / `tile` 3 / `building` 2 / `monster` 1，源库无对应 |
| **`spec.parts` 全为空** | 221 个资产里 0 个有 `parts`，弩机转向/炮管后坐/城门开合做不了 |
| **动画系统 0 实现** | 0 个 `AnimationPlayer`，33 个资产声明了 `anims` 但无播放逻辑 |
| **`wasteland_survivor` 不可用** | 44MB、无骨骼无动画，文生 3D 产物。玩家模型实际用 `player_survivor`（612 面，9 骨） |
| **game_source 无异地备份** | 250M 只在一块硬盘上 |
