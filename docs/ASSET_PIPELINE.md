# 资产生产管线 —— AI 生成模型的标准流程

> 本文是**给做模型的 AI 的操作手册**。动手前必须读完。
> 配套：`docs/ART_STYLE.md`（风格与提示词）、`docs/ART_ASSETS.md`（精度档位）、
> `docs/ART_ASSET_LIST.md`（清单与骨架碰撞）、`docs/PERF_BUDGET.md`（面数预算）、
> `docs/QUALITY_SETTINGS.md`（画质与 LOD）。
>
> 回答：**3D 模型怎么生成**、**会动的和静态的有什么不同**、**每一步做什么**。

---

## 0. 核心：两条完全不同的管线

**会动的东西和静态的东西，必须分开做。** 混在一起会导致建筑白白付出骨架成本、
或者人物关节被减面破坏。

| | **管线 A：会动的** | **管线 B：静态的** |
|---|---|---|
| 适用 | 人物（`player_*` / `npc_*`）、诡物（`monster_*`） | 建筑、地块、物品、特效 |
| 运动本质 | **有机形变**（骨骼带动网格弯曲） | **刚体变换**（整体转/移/缩放） |
| 需要骨架 | **必须** `Skeleton3D` + 蒙皮 | **一律不要** |
| AI 工具 | **Tripo**（支持多足绑定） | 混元3D / Meshy / Tripo 都行 |
| 减面方式 | **必须重拓扑（Retopo）** | **可以用 Decimate** |
| 驱动方式 | `AnimationPlayer` 驱动骨骼 | `AnimationPlayer` / `Tween` 驱动节点变换 |
| 每帧开销 | 每根骨骼一次变换上传 | 极低（几个节点变换） |
| LOD 策略 | 网格 LOD + 骨骼数 LOD + 动画降频 | 节点显隐 / 换模型 |

### 判定标准（先问这个问题）

> **这个部件动的时候，形状会弯曲吗？**
>
> - **不会**（只是整体转 / 移 / 缩放）→ **管线 B**：独立子节点 + 变换驱动，不用骨架
> - **会**（皮肉拉伸、关节弯曲）→ **管线 A**：骨架 + 蒙皮

**举例**：

| 部件 | 会弯曲吗 | 走哪条 |
|---|---|---|
| 弩机转向目标 | 不会 | 管线 B（独立节点转 `rotation`） |
| 炮管后坐 | 不会 | 管线 B（独立节点移 `position`） |
| 风塔叶片旋转 | 不会 | 管线 B |
| 城门开合 | 不会 | 管线 B（`Tween`） |
| 诡火火苗跳动 | 不会 | 管线 B（缩放或材质动画） |
| 手臂摆动 | **会**（肘部弯曲） | 管线 A |
| 腿行走 | **会**（膝部弯曲） | 管线 A |
| 瘸猴的瘸腿 | **会** | 管线 A（`leg_r` 步态） |
| 吊丧诡灯笼分裂 | **会** | 管线 A（独立骨骼 `lantern`） |

---

## 1. 管线 A：会动的（人物 / 诡物）

### 步骤 1：AI 生成（带姿势要求）

**工具：Tripo**（首选）。

**为什么必须 Tripo**：它的自动绑定支持**双足 + 多足**。
我们的诡物大多不是人形（猴头鬼、肉虫诡、吊丧诡、巨鳖、章鱼诡王），
Meshy 的自动绑定**只有双足人形**，做不了诡物。混元3D 支持双足+四足但有面数限制。

**姿势要求**（自动绑骨的前提，不满足会绑歪）：

| 要求 | 说明 |
|---|---|
| 站立姿态 | 不要蹲、坐、蜷缩 |
| 双臂与躯干分开 | 不要贴身 |
| 双腿之间留间距 | 不要并拢 |
| T-Pose 或 A-Pose | 都能识别肩肘髋膝 |

**提示词**：用 `docs/ART_STYLE.md` 第 6.2 节的诡物 / 人物模板。

### 步骤 2：减面 —— 必须用重拓扑，不能用 Decimate

**这是管线 A 最关键的一条。**

> Decimate（抽取）在算法上减少多边形，**不关心边流**——速度快，
> 但产生的拓扑不规则，**不适合动画**。
> **任何需要动画或变形的网格，必须用重拓扑（Retopo）。**

| 做法 | 能不能用 | 原因 |
|---|---|---|
| Tripo Smart Low Poly / Retopology | ✅ **必须用这个** | 保边环，关节处能正确变形 |
| Blender Decimate | ❌ **禁止** | 关节处扭曲破面 |
| `gltfpack -si` | ❌ **禁止** | 同上 |

**面数目标**见 `docs/PERF_BUDGET.md`：

| 档位 | 桌面 | 手机 |
|---|---|---|
| 人物 | 8000 | 2000 |
| 诡物（B 档） | 3000 | 500 |

### 步骤 3：绑定 + 改骨骼名（强制）

**AI 出来的骨骼名是它自己的**（`mixamorig:Hips` 这类），
**必须改成我们的标准名**——逻辑层按名字驱动骨骼，这是前提。

**标准骨骼名**（完整表见 `docs/ART_ASSET_LIST.md` 0.5 节规则一）：

| 骨骼名 | 用途 | 必需 |
|---|---|---|
| `root` | 模型根，底面中心；移动时整体位移 | 必需 |
| `hips` | 骨盆 | 人物必需 |
| `spine` / `chest` | 躯干 | 人物必需 |
| `head` | 头部；被拖拽 / 咬钩时做姿态 | 必需 |
| `arm_l` / `arm_r` | 手臂；抛夹、拉绳 | 人物必需 |
| `leg_l` / `leg_r` | 腿；`npc_hou` 瘸腿靠 `leg_r` | 人物必需 |
| `body` | 躯干主体（诡物用） | 诡物必需 |
| `lantern` | 吊丧诡灯笼；**分裂时要能拆出去** | 吊丧诡必需 |
| `jaw` | 嘴部；咬钩 / 攻击张合 | 可选 |
| `tail` / `wing_*` | 尾巴 / 翅膀 | 可选 |

**骨骼数上限**（同屏 20 只诡物全在跑动画，必须严格控制）：

| | 桌面 | 手机 |
|---|---|---|
| 人物 | ≤ 60 | ≤ 30 |
| 诡物 | ≤ 40 | ≤ 20 |

AI 工具默认给的骨骼往往偏多，**要删**。

### 步骤 4：动画

| 要求 | 说明 |
|---|---|
| 动作名 | 必须与 `manifest.json` 的 `spec.anims` 完全一致 |
| 循环动画 | `idle` / `walk` / `fly` 必须首尾相接可循环 |
| 单次动画 | `attack` / `die` 是单次 |
| 静止朝向 | 骨架静止姿态面朝 **+X** |

### 步骤 5：手机版

**同一模型再出一套低模**，同样走 Retopo，命名 `<资产ID>_mobile.glb`。
骨骼可以复用同一套（手机骨骼数更少时要另出一套）。

---

## 2. 管线 B：静态的（建筑 / 地块 / 物品 / 特效）

### 步骤 1：AI 生成

**工具**：混元3D（免费额度大）或 Meshy。
建筑建议用 **Tripo 的多视图模式**（前/左/后/右四视图），结构更准。

**不需要绑骨**——这是管线 B 最大的成本优势。

**提示词**：用 `docs/ART_STYLE.md` 第 6.2 节的建筑 / 地块 / 掉落物模板。

### 步骤 2：减面 —— 可以用 Decimate

建筑是硬表面、没有关节，**直接减**：

```bash
# meshoptimizer 的 gltfpack（MIT 许可）
gltfpack -i in.glb -o out.glb -si 0.5     # 保留 50% 面
```

或 Blender Decimate 的 **Collapse** 模式（硬表面适用）。

> **注意**：`gltfpack` 的 `-cc`（meshopt 压缩）Godot 支持情况未验证，**先别用**。
> 默认的量化（`KHR_mesh_quantization`）Godot 支持。

**面数目标**见 `docs/PERF_BUDGET.md`：

| 档位 | 桌面 | 手机 |
|---|---|---|
| S（大型建筑） | 8000 | 1200 |
| A（核心建筑） | 5000 | 800 |
| B（小型建筑） | 3000 | 500 |
| C（物品 / 特效） | 150 | 60 |
| 地块 | 150 | 40 |

### 步骤 3：会动的部件做成独立子节点（强制）

**建筑一律不用 `Skeleton3D`。**

门窗、旗帜、弩机、炮管、叶片等"会动"的部件，做成**独立子节点**并按标准名命名，
由逻辑层用 `AnimationPlayer` 或 `Tween` 驱动节点变换。

**标准子节点命名表**（逻辑层按名字找）：

| 子节点名 | 用途 | 驱动方式 |
|---|---|---|
| `turret` | 弩机 / 炮塔转台 | 绕 Y 轴转向目标 |
| `barrel` | 炮管 | 后坐动画（`position`） |
| `eye` | 诡眼 | 转动（`rotation`） |
| `blade` | 风塔叶片 | 持续旋转 |
| `gate` | 门 | 开合（`Tween`） |
| `flag` | 旗帜 | 飘动 |
| `flame` | 火苗 | 缩放跳动 |

**规则**：

| 规则 | 说明 |
|---|---|
| 会动的部件**不参与碰撞** | 碰撞盒只包住静态主体 |
| 部件要有独立原点 | 旋转中心要在部件自己的轴上 |
| 命名必须用标准表 | 逻辑层按名字找 |
| 只有链式有机形变才用骨骼 | **我们的建筑没有这种需求** |

### 步骤 4：手机版

用 `gltfpack -si` 压到目标面数，贴图降一档分辨率。

---

## 3. 导出到 Godot

### 3.1 Blender 里必须修的（AI 生成结果不能直接用）

| 要修的 | 要求 | 不修的后果 |
|---|---|---|
| **锚点** | 原点在**底面中心** | 陷进地里或浮空 |
| **朝向** | 面朝 **+X** | 方向错乱 |
| **尺寸** | 与 `spec.size` 一致 | 占地不匹配、互相穿插 |
| **发光材质** | 拆成独立材质，命名带 `_emit` | 逻辑层找不到、无法调亮度 |
| **背面剔除** | **必须开启** | Blender 默认关，渲染背面浪费性能 |
| **法线** | `Recalculate Outside` | 法线反了会发黑 |

### 3.2 碰撞体 —— 用命名后缀让 Godot 自动生成

Godot 支持在 Blender 对象名上加后缀，导入时自动处理：

| 后缀 | 效果 |
|---|---|
| `-colonly` | 只生成碰撞，网格被移除 |
| `-col` | 网格 + 静态碰撞 |
| `-convcolonly` | 凸包碰撞 |
| `-noimp` | 跳过导入 |
| `-loop` / `-cycle` | 动画循环 |

**碰撞类型**（详见 `docs/ART_ASSET_LIST.md` 0.5 节）：

| 对象 | 类型 | 形状 |
|---|---|---|
| 建筑 / 地块 | `StaticBody3D` | `BoxShape3D`（**不用网格碰撞**） |
| 人物 / 贴地诡物 | `CharacterBody3D` | `CapsuleShape3D` |
| 飞行诡物 | `CharacterBody3D` | `SphereShape3D` |
| 掉落物 | `Area3D` | 拾取检测，**不加阻挡** |
| 特效 | **不加碰撞** | — |

### 3.3 LOD 不用自己做

**Godot 导入 glb 时自动生成多级 LOD 网格**，运行时靠
`Viewport.mesh_lod_threshold` 切换。零成本。

手动 LOD 只对重要建筑用（`visibility_range_*`），详见 `docs/PERF_BUDGET.md`。

---

## 4. 会动模型的 LOD（三种类型）

**这三种要分清**，成本和收益差别很大。详见 `docs/PERF_BUDGET.md` 第 7 节。

| 类型 | 做法 | 成本 | 收益 |
|---|---|---|---|
| **网格 LOD** | 同一 `Skeleton3D` 下挂多个 `MeshInstance3D`，不同面数，共用骨架 | **低** | 中 |
| **骨骼数 LOD** | 远处换骨骼更少的独立骨架 | 高 | **高** |
| **动画频率 LOD** | `speed_scale` 降速 / `pause()` 暂停 / 切 `callback_mode_process` | **很低** | 中 |

**推荐先做网格 LOD 和动画频率 LOD。**

**网格 LOD 的组装方式**：

```
Skeleton3D（唯一，60 根骨骼）
  ├─ Mesh_lod0  5000 面   visibility_range: 0  ~ 25
  ├─ Mesh_lod1  1500 面   visibility_range: 25 ~ 60
  └─ Mesh_lod2   400 面   visibility_range: 60 ~ 0（0 = 不限距离）
```

`MeshInstance3D.skeleton` 指向同一个 `Skeleton3D`（默认 `..`）。
**骨架只算一次**，切换 LOD 只换网格——这是网格 LOD 最大的好处。

> **注意**：`visibility_range` 的淡入淡出模式（`FADE_SELF` / `FADE_DEPENDENCIES`）
> **仅 Forward+ 支持**。Mobile 和 Compatibility 下会退化成 `DISABLED`（无滞回硬切）。
> 手机端 LOD 切换会硬切，要能接受跳变。

---

## 5. `manifest.json` 的写法

### 静态建筑

```json
"building_arrow_tower": {
  "kind": "model",
  "file": "res://assets/models/buildings/arrow_tower.glb",
  "mobile": "res://assets/models/buildings/arrow_tower_mobile.glb",
  "spec": {
    "size": [1.6, 4, 1.6],
    "tris": 5000,
    "parts": ["turret"],
    "anims": ["idle", "attack"],
    "proxy": "cylinder",
    "color": "#7a6a55"
  }
}
```

`parts` 声明独立子节点名，逻辑层据此驱动。

### 会动的模型（带 LOD）

```json
"monster_monkey_ghost": {
  "kind": "model",
  "file": "res://assets/models/monsters/monkey_ghost.glb",
  "mobile": "res://assets/models/monsters/monkey_ghost_mobile.glb",
  "lods": {
    "skeleton": "res://assets/models/monsters/monkey_ghost_skel.glb",
    "meshes": [
      "res://assets/models/monsters/monkey_ghost_lod0.glb",
      "res://assets/models/monsters/monkey_ghost_lod1.glb",
      "res://assets/models/monsters/monkey_ghost_lod2.glb"
    ],
    "ranges": [25, 60]
  },
  "spec": {
    "size": [0.8, 1.0, 0.8],
    "tris": 3000,
    "bones": 40,
    "anims": ["idle", "walk", "attack", "die"],
    "proxy": "capsule",
    "color": "#8a3b3b"
  }
}
```

`lods.skeleton` 单独放骨架，`meshes` 是三档网格——渲染层组装成"一个骨架 + 三个网格"。

**所有字段都是可选的**，没有就回退到 `file`，再没有就回退占位体（**绝不能崩**）。

---

## 6. 交付自检清单

### 管线 A（会动的）

- [ ] 用 **Tripo** 生成（不是 Meshy——它只支持双足人形）
- [ ] 生成时是站立姿态，双臂分开，双腿留间距，T-Pose 或 A-Pose
- [ ] **用 Retopo 减面，没有用 Decimate / gltfpack -si**
- [ ] 骨骼名已改成标准表（`root` / `hips` / `spine` / `chest` / `head` / `arm_l` / `arm_r` / `leg_l` / `leg_r` / `body` / `lantern`）
- [ ] 骨骼数在预算内（人物 ≤60/30，诡物 ≤40/20）
- [ ] `spec.anims` 的动作名齐全，`idle` / `walk` / `fly` 可循环
- [ ] 有 `CharacterBody3D` + 胶囊/球，尺寸与 `spec.size` 一致
- [ ] 特殊骨架需求已实现（瘸腿 / 被拖拽 / 灯笼分裂）
- [ ] 出了 `_mobile` 版本

### 管线 B（静态的）

- [ ] **没有用 `Skeleton3D`**
- [ ] 会动部件是独立子节点，用标准名（`turret` / `barrel` / `eye` / `blade` / `gate` / `flag` / `flame`）
- [ ] 部件有独立原点，旋转中心正确
- [ ] 有 `StaticBody3D` + `BoxShape3D`，占地与 `footprint` 对齐
- [ ] **会动部件不在碰撞盒内**
- [ ] 农田没加阻挡碰撞
- [ ] 出了 `_mobile` 版本

### 两者都要

- [ ] 锚点在底面中心
- [ ] 面朝 **+X**
- [ ] 尺寸与 `spec.size` 一致
- [ ] 发光材质独立，命名带 `_emit`
- [ ] 背面剔除已开
- [ ] 法线朝外
- [ ] 面数符合 `PERF_BUDGET.md`
- [ ] 贴图分辨率符合档位
- [ ] 夜间可见（发光部位）
- [ ] `manifest.json` 已加条目
- [ ] 风格符合 `ART_STYLE.md`

---

## 7. 建议：先做一次完整验证

**AI 绑骨质量参差不齐**——权重错误、关节穿模很常见。
瘸猴的瘸腿、吊丧诡的灯笼分裂这类**特殊骨架 AI 做不了**，得手改。

**所以不要批量做。** 先拿一个跑通全流程：

### 第一个验证对象：猴头鬼

选它因为最简单——贴地、无特殊骨骼、只要眼睛发光。

```
1. Tripo 生成（用 ART_STYLE.md 的诡物模板）
2. Retopo 到 3000 面
3. 自动绑骨
4. 改骨骼名为标准表，删到 ≤40 根
5. Blender 修锚点 / 朝向 / 尺寸
6. 拆发光材质（眼睛，命名带 _emit）
7. 加 CharacterBody3D + CapsuleShape3D
8. 导出 glb
9. Godot 加载，播动画
10. 检查关节变形有没有破面
```

**跑通了再批量做。** 这一步能暴露 AI 工具到底能不能用。

### 第二个验证对象：箭塔

选它因为要验证**管线 B 的独立子节点**：

```
1. 混元3D 或 Tripo 多视图生成
2. gltfpack -si 压到 5000 面
3. 弩机拆成独立子节点，命名 turret
4. Blender 修锚点 / 朝向 / 尺寸
5. 加 StaticBody3D + BoxShape3D（不含 turret）
6. 导出 glb
7. Godot 里测试 turret 转向
```

---

## 8. 工具速查

| 用途 | 工具 | 备注 |
|---|---|---|
| 会动模型生成 + 绑定 | **Tripo** | 多足绑定，约 2 秒出低模拓扑 |
| 静态模型生成 | 混元3D / Meshy | 不用绑骨 |
| 会动模型减面 | **Tripo Retopo** | **禁止用 Decimate** |
| 静态模型减面 | `gltfpack -si` / Blender Decimate | 硬表面适用 |
| 修模型 | Blender | 锚点、朝向、材质、法线 |
| 贴图压缩 | KTX2 / Basis | 手机端必须 |
| 校验 | `bash tools/check.sh` | 契约与边界 |

---

## 9. 与其他文档的关系

| 文档 | 讲什么 |
|---|---|
| 本文 | **管线**：怎么生成、两条管线的区别、每步做什么 |
| `docs/ART_STYLE.md` | **风格**：配色、材质、提示词模板 |
| `docs/ART_ASSETS.md` | **精度**：档位、屏幕占比 |
| `docs/ART_ASSET_LIST.md` | **清单**：名字、用途、位置、骨架与碰撞规则 |
| `docs/PERF_BUDGET.md` | **预算**：面数上限、骨骼 LOD 三种类型 |
| `docs/QUALITY_SETTINGS.md` | **画质**：档位、LOD 切换、平台适配 |

**做模型前**：读本文 + `ART_STYLE.md` + `PERF_BUDGET.md`。
**做完后**：按本文第 6 节自检清单 + `ART_ASSET_LIST.md` 0.5 节核对。
