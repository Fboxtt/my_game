# 画质设置标准 —— 档位、减面、平台适配

> 本文是**给做画质系统、模型 LOD、渲染参数的 AI 的强制标准**。
> 配套：`docs/PERF_BUDGET.md`（面数预算）、`docs/ART_ASSET_LIST.md`（模型清单）、
> `docs/ART_STYLE.md`（风格）、`docs/UI_STANDARDS.md`（设置面板）。
>
> 回答：**画质选项怎么设计**、**手机怎么减面**、**具体改哪些参数**。

---

## 0. 核心结论

**面数不能用"运行时减面"实现。** Godot 没有运行时简化网格的 API，
实时 Decimate 只能自己写 Compute Shader，CPU 侧做极慢且会破面闪烁。

**正确做法：离线生成多级 LOD + 运行时切换。** 三条来源：

| 来源 | 做法 | 成本 | 效果 |
|---|---|---|---|
| **A. Godot 自动 LOD** | glb 导入时自动生成多级 LOD，运行时靠 `mesh_lod_threshold` 切换 | **零** | 中 |
| **B. 模型自带 LOD** | 美术导出 `lod0/1/2` 三套，用 `visibility_range_*` 手动控制 | 中 | 高 |
| **C. 手机专用模型** | `<id>_mobile.glb`，低档位加载 | 高（两套资产） | **最高** |

**只有 C 能真正"减少面数"**——A 和 B 只是切换已有的 LOD。

**建议顺序**：先做 A（免费）+ 调阴影和分辨率（收益最大），再做 C。

---

## 1. 画质档位表

新增 `data/config/quality.json`，4 个档位：

| 档位 | 3D 分辨率 | 方向光阴影 | 点光源阴影 | MSAA | LOD 阈值 | 手机模型 | 目标平台 |
|---|---|---|---|---|---|---|---|
| **极致** | 1.0 | 4096 | 开 | 4x | 1.0 | 否 | 桌面高端 |
| **高**（桌面默认） | 1.0 | 2048 | 开 | 2x | 1.0 | 否 | 桌面 |
| **中** | 0.85 | 1024 | 关 | 关 | 0.7 | 否 | 低端桌面 / 平板 |
| **低**（手机默认） | 0.7 | 1024 | **必须关** | 关 | 0.4 | **是** | 手机 |

### 配置格式

```json
{
  "default": { "desktop": "high", "mobile": "low" },
  "levels": {
    "low": {
      "label": "低",
      "scale3d": 0.7,
      "dirShadowSize": 1024,
      "dirShadowEnabled": true,
      "pointShadowEnabled": false,
      "msaa": 0,
      "lodThreshold": 0.4,
      "useMobileModels": true,
      "maxDrawDistance": 60
    },
    "medium": { "...": "..." },
    "high":   { "...": "..." },
    "ultra":  { "...": "..." }
  }
}
```

**数值来源**：面数预算见 `docs/PERF_BUDGET.md`（桌面 ≤150 万面/帧、手机 ≤20 万面/帧）。

---

## 2. 各参数怎么改（全部实测确认）

### 2.1 可运行时改的（画质选项靠这些）

**在 `Viewport` 上直接赋值**（`get_viewport()` 或根 `Window`）：

| 参数 | 属性 | 说明 |
|---|---|---|
| 3D 分辨率缩放 | `scaling_3d_scale` | 0.5–1.0。**低档 0.7 相当于省 51% 像素** |
| 缩放算法 | `scaling_3d_mode` | `SCALING_3D_MODE_BILINEAR`(0) / `FSR`(1) |
| MSAA | `msaa_3d` | `MSAA_DISABLED`(0) / `MSAA_2X`(1) / `MSAA_4X`(2) |
| TAA | `use_taa` | bool |
| 屏幕空间 AA | `screen_space_aa` | 0 关 / 1 FXAA |
| **LOD 阈值** | `mesh_lod_threshold` | **越低越早降面**。默认 1.0 |
| 点光源阴影图集 | `positional_shadow_atlas_size` | 现在是 4096 |
| 抖动 | `use_debanding` | 暗画面建议开 |

**在 `RenderingServer` 上调**（方向光阴影图集）：

```gdscript
RenderingServer.directional_shadow_atlas_set_size(size, is_16bits)
```

**在光源节点上**（阴影开关）：

```gdscript
sun.shadow_enabled = true/false           # DirectionalLight3D
fire_light.shadow_enabled = true/false    # OmniLight3D
```

> **实测踩坑**：`RenderingServer.viewport_set_mesh_lod_threshold()` **不存在**。
> LOD 阈值要通过 `Viewport.mesh_lod_threshold` 属性改，不要用 RenderingServer。

### 2.2 不能运行时改的（必须改配置文件或重新导出）

| 项目 | 现状值 | 怎么改 |
|---|---|---|
| 桌面渲染器 | `forward_plus` | 只能改 `project.godot`，**玩家不能在设置里切** |
| 手机渲染器 | `mobile`（**默认已正确**） | **不用改**。Godot 原生支持平台覆盖 |
| 贴图压缩 | `import_etc2_astc = true`（已在 `project.godot:40` 开启） | 手机必须开，否则显存爆 |
| 自动 LOD 生成 | 导入时生成 | 导入设置里可关 |

**平台覆盖是 Godot 原生行为**（实测确认）：

```
rendering/renderer/rendering_method        = forward_plus
rendering/renderer/rendering_method.mobile = mobile          ← 手机自动用 Mobile
rendering/renderer/rendering_method.web    = gl_compatibility
```

**同一个项目导出时，PC 自动用 Forward+，手机自动切 Mobile 渲染器，不用改代码。**

**但要在 Mobile 渲染器下实际验收**（不能只看 PC）：

| Mobile 渲染器缺什么 | 对我们的影响 |
|---|---|
| 无体积雾 | `scene_builder.gd` 用了 `fog_enabled`，要单独验证 |
| 无 SDFGI / VoxelGI / SSAO / SSIL / SSR | 画面层次会变简单 |
| 无 TAA / FSR | 抗锯齿只能 MSAA 或 FXAA |
| `visibility_range` 淡入淡出退化为硬切 | LOD 切换会跳变 |
| 每网格 8 omni + 8 spot 光源上限 | **不要给每支箭加光源** |
| `force_lambert_over_burley.mobile = true` | 材质简化 |

> **纠正一个常见误解**：Godot 4 的 Mobile 渲染器**不是逐顶点光照**。
> `rendering/shading/overrides/force_vertex_shading` 默认 `false` 且**没有 `.mobile` 覆盖**。
> "移动端逐顶点光照"是 **Godot 3.x** 的行为。
> **不要因为这个误解给网格加密细分——那会白费面数预算。**

**平台覆盖写法**（`project.godot`，只写需要改的）：

```ini
[rendering]
renderer/rendering_method="forward_plus"
textures/vram_compression/import_etc2_astc=true
```

### 2.3 导出预设（承载平台差异）

**不要用 `if OS.has_feature()` 在代码里堆平台判断。**
标准做法是**每个目标平台一个导出预设**，在预设层面完成渲染器与关键设置的分流。

**`export_presets.cfg` 要提交到版本库**（凭据文件除外），
这样平台差异是**可审计、可复现**的。

**现状：项目里还没有 `export_presets.cfg`，需要新建。**

| 预设 | 渲染器 | 纹理压缩 | 用途 |
|---|---|---|---|
| Windows / macOS / Linux | `Forward+` | 默认 | 桌面完整特性 |
| Android / iOS | `Mobile` | **ETC2 / ASTC** | 手机，**必须真机验证** |
| Windows（低配） | `Mobile` | 默认 | 覆盖老显卡的"低配模式" |

**导出用命令行 headless 模式**，可以把 Windows 和 Android 构建纳入同一条 CI 流水线。

---

## 3. 减面的三条实现路径

### 路径 A：Godot 自动 LOD（先做，零成本）

glb 导入时 Godot 会**自动生成多级 LOD 网格**。运行时靠 `Viewport.mesh_lod_threshold` 控制切换。

| 档位 | `mesh_lod_threshold` | 效果 |
|---|---|---|
| 极致 / 高 | 1.0 | 默认，近处才降面 |
| 中 | 0.7 | 更早降面 |
| 低 | 0.4 | **很早就降面**，远处用最低级 LOD |

**优点**：不用改任何模型，导入即生效。
**缺点**：自动生成的 LOD 质量不可控，重要模型可能降得不好看。

### 路径 B：模型自带 LOD（重要模型用）

美术在 Blender 导出三套，Godot 里用 `GeometryInstance3D` 的 `visibility_range_*` 控制：

| 属性 | 作用 |
|---|---|
| `visibility_range_begin` | 从这个距离开始可见（0 = 总是） |
| `visibility_range_end` | 超过这个距离就隐藏（**0 = 不限距离**） |
| `visibility_range_fade_mode` | 切换时是否淡入淡出 |
| `visibility_range_begin_margin` / `end_margin` | 边距（用于淡入淡出） |

**配置示例**（箭塔，近处 8000 面 → 远处 600 面）：

```
building_arrow_tower_lod0: begin=0,  end=25   （近，8000 面）
building_arrow_tower_lod1: begin=25, end=60   （中，2500 面）
building_arrow_tower_lod2: begin=60, end=0    （远，600 面，不限距离）
```

**适用**：城墙、风塔、诡眼炮塔这些玩家会拉远看的大型建筑。

**注意**：`visibility_range` 是按**到相机的距离**算的。我们的相机固定在 42 米外，
所以要按"相机到模型"的实际距离范围来设——屏幕边缘的模型比中心的远，
**同一时刻可能同时有多个 LOD 档在用**，这是正常的。

> **重要限制**：`visibility_range` 的淡入淡出模式（`FADE_SELF` / `FADE_DEPENDENCIES`）
> **仅 Forward+ 支持**。Mobile 和 Compatibility 下会退化成 `DISABLED`（无滞回硬切）。
> **手机端 LOD 切换会硬切**，可能看到跳变。
>
> 官方文档明确写：*"Only supported when using the Forward+ rendering method.
> When using the Mobile or Compatibility rendering method, this mode acts like
> Disabled but with hysteresis disabled."*
>
> 所以手机端**优先依赖网格 LOD（`mesh_lod_threshold`）而不是 HLOD**，
> `visibility_range` 用 `DISABLED` 并手动设合理边距。

**会动的模型（人物 / 诡物）的 LOD 更复杂**——有三种类型
（网格 LOD / 骨骼数 LOD / 动画频率 LOD），详见 `docs/PERF_BUDGET.md` 第 7 节。

### 路径 C：手机专用模型（真正减面）

**命名**：`<资产ID>_mobile.glb`，与桌面版并列。

```
assets/models/buildings/building_fire.glb         桌面 5000 面
assets/models/buildings/building_fire_mobile.glb  手机 450 面
```

**面数上限**见 `docs/PERF_BUDGET.md`：

| 档位 | 桌面 | 手机 |
|---|---|---|
| S | 8000 | 700 |
| A | 5000 | 450 |
| B | 3000 | 300 |
| C | 150 | 60 |
| 地块 | 150 | 20 |
| 人物 | 8000 | 1200 |

**贴图也要降一档**：S 1024²→512²、A 512²→256²、B 256²→128²。

### 减面方式：会动的和静态的不一样（强制）

**这是最容易出错的地方。** 减面方式取决于模型会不会动：

| 类型 | 减面方式 | 原因 |
|---|---|---|
| **静态**（建筑、地块、物品、特效） | `gltfpack -si` / Blender Decimate | 没有关节，随便减 |
| **会动**（人物、诡物） | **必须重拓扑（Retopo）** | Decimate 产生不规则拓扑，**关节处会扭曲破面** |

> Decimate 在算法上减少多边形，**不关心边流**——速度快，但拓扑不规则，
> **不适合动画**。任何需要动画或变形的网格，必须用重拓扑。
> 会动的模型用 **Tripo 的 Smart Low Poly / Retopology**（保边环）。

**建筑的"动"不是形变**：门窗、旗帜、弩机、炮管、叶片都是刚体变换，
做成**独立子节点**（`turret` / `barrel` / `eye` / `blade` / `gate` / `flag` / `flame`），
用 `AnimationPlayer` 或 `Tween` 驱动节点变换，**不用 `Skeleton3D`**。

所以**建筑可以正常用 Decimate 减面**——它没有骨架。

> 完整的运动规则与生成管线见 [`docs/ART_STYLE.md`](ART_STYLE.md) 第 5、7 节。

### `manifest.json` 的写法

```json
"building_fire": {
  "kind": "model",
  "file": "res://assets/models/buildings/building_fire.glb",
  "mobile": "res://assets/models/buildings/building_fire_mobile.glb",
  "lods": [
    "res://assets/models/buildings/building_fire_lod0.glb",
    "res://assets/models/buildings/building_fire_lod1.glb",
    "res://assets/models/buildings/building_fire_lod2.glb"
  ],
  "spec": { "size": [1.2, 1.2, 1.2], "tris": 5000, "anims": ["idle"], "...": "..." }
}
```

`mobile` 和 `lods` 都是**可选字段**——没有就回退到 `file`，再没有就回退占位体。

---

## 4. 加载逻辑（`ProxyFactory` 要改造）

**现状**：`render/proxy_factory.gd` **只读 `spec` 生成占位体**，
从没读过 `kind` 和 `file`（注释里写了要支持，但没实现）。

**改造后的选模型顺序**：

```
读 manifest 条目
  ├─ 当前档位 useMobileModels = true 且有 mobile 字段 → 加载 mobile
  ├─ 有 lods 字段 → 按距离选 lod0/1/2
  ├─ 有 file 字段 → 加载 file
  └─ 都没有或加载失败 → 回退占位体（绝不能崩）
```

**规则**：

| 规则 | 说明 |
|---|---|
| 加载失败必须回退占位体 | 模型文件缺失不能让游戏崩 |
| 切换档位要重载模型 | 玩家在设置里改档位后，场上模型要换成对应版本 |
| 模型缺失要报警告 | 用 `push_warning`，不要静默 |
| `tris` 字段要校验 | `tools/check.gd` 加断言：面数不超过档位上限 |

---

## 5. 阴影：收益最大的单项

**现状**（`render/scene_builder.gd`）：

| 光源 | 现状 | 代价 |
|---|---|---|
| 方向光 `sun.shadow_enabled` | `true` | +1 次几何渲染 |
| 诡火点光源 `light.shadow_enabled` | `true` | +1 次（omni 要渲染立方体多个面） |
| 方向光阴影图集 | 4096 | 高 |
| 点光源阴影图集 | 4096 | 高 |

**每开一个阴影光源，几何吞吐翻倍。** 所以：

| 档位 | 方向光阴影 | 点光源阴影 |
|---|---|---|
| 极致 | 4096 | 开 |
| 高 | 2048 | 开 |
| 中 | 1024 | **关** |
| 低 | 1024 | **必须关** |

**关点光源阴影的收益比减面还大**，而且不需要任何模型改动。

**实现**：`scenes/main.gd` 里 `fire_nodes` 存着每座诡火的 `light`（`OmniLight3D`），
切换档位时遍历设置 `light.shadow_enabled`。

---

## 6. 平台适配

### 6.1 渲染器（启动时决定，不能运行时切）

**现状实测**：

```
rendering/renderer/rendering_method        = forward_plus
rendering/renderer/rendering_method.mobile = mobile      ← 默认已正确，不用改
rendering/renderer/rendering_method.web    = gl_compatibility
```

**Godot 原生支持平台覆盖**：同一个项目导出时，PC 自动用 Forward+，
手机自动切 Mobile 渲染器，**不用改代码**。

**渲染器不能运行时切换**（启动时决定），所以**设置面板里不该有这一项**。

**但必须在 Mobile 渲染器下实际验收**，因为特性差异会静默消失：

| Mobile 缺的 | 影响 |
|---|---|
| 体积雾 | `scene_builder.gd` 用了 `fog_enabled`，**要单独验证** |
| SDFGI / VoxelGI / SSAO / SSIL / SSR | 画面层次变简单 |
| TAA / FSR | 只能 MSAA 或 FXAA |
| `visibility_range` 淡入淡出 | LOD 硬切 |
| 每网格 8 omni + 8 spot 光源 | 不要给每支箭加光源 |

> **不是逐顶点光照**：Godot 4 的 Mobile 渲染器默认仍是逐像素
> （`force_vertex_shading` 默认 false 且无 `.mobile` 覆盖）。
> 那是 Godot 3.x 的行为，**不要因此给网格加密细分**。

**实操建议**：如果希望编辑器预览更接近手机效果，可以把移动端覆盖项直接应用到
项目设置，代价是桌面编辑器也以接近移动端的质量运行。

### 6.2 贴图压缩

```
rendering/textures/vram_compression/import_etc2_astc = true    ← 已在 project.godot:40 开启
```

**手机必须开**。1024² 的 RGBA 未压缩约 4 MB，30 个建筑各一张就是 120 MB。

### 6.3 平台默认值

| 平台 | 默认档位 | 判定方式 |
|---|---|---|
| 桌面 | 高 | `OS.has_feature("pc")` |
| 手机 | 低 | `OS.has_feature("mobile")` |

**首次启动按平台自动选**，玩家可在设置里改。

**判定当前渲染器**（4.4+ 推荐用这个，能看到 CLI 参数和自动回退）：

```gdscript
RenderingServer.get_current_rendering_method()
```

### 6.4 验证顺序（多平台最容易忽略的）

改动多平台后，**按这个节奏验收**：

| 步骤 | 做什么 | 为什么 |
|---|---|---|
| **1** | 先在 PC（Forward+）上完成功能和视觉验收 | 这是基线 |
| **2** | **切到 Mobile 渲染器，在 PC 上跑一遍** | 最廉价的"移动端预检"，抓特性缺失导致的报错和视觉断裂 |
| **3** | 导出 Android 预设，在**真机（最好中低端）**上跑 | 重点看骨骼动画在真实移动 CPU 上的表现，据此收紧 LOD 阈值 |
| **4** | 低端 Windows 设备用 Mobile 预设再跑一次（如果有） | 确认 PC 低配档可用 |

**第 2 步最容易被跳过，但它能提前暴露 80% 的问题**——不用等真机。

**设置菜单要按当前渲染器隐藏它无法支持的选项。**

---

## 7. 自动降档（可选但推荐）

**机制**：每 2 秒采样 `Performance.TIME_FPS`，连续 3 次低于目标就降一档，并提示玩家。

| 平台 | 目标帧率 | 触发降档阈值 |
|---|---|---|
| 桌面 | 60 | < 50 |
| 手机 | 30 | < 25 |

**规则**：

| 规则 | 说明 |
|---|---|
| 只降不升 | 自动降档后**不要自动升回**，否则会来回抖动 |
| 要提示玩家 | 弹出提示："已自动降低画质以保证流畅" |
| 只在开局前 60 秒检测 | 加载资源导致的临时卡顿不该触发降档 |
| 玩家手动改过就停止自动 | 尊重玩家选择 |

**监测 API**（实测可用）：

```gdscript
Performance.get_monitor(Performance.TIME_FPS)
Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
```

---

## 8. 设置面板（UI 归 `ui` 节点）

按 `docs/UI_STANDARDS.md` 的标准做。**内容**：

| 项 | 类型 | 说明 |
|---|---|---|
| 画质档位 | 4 选 1 | 低 / 中 / 高 / 极致 |
| 自动降档 | 开关 | 默认开 |
| 显示帧率 | 开关 | 调试用，默认关 |

**交互要求**：

- 切换档位**立即生效**，不要"应用并重启"
- 渲染器不能切（技术限制），面板里不要放这个选项
- 切换后要重载场上模型（见第 4 节）

---

## 9. 落地顺序

按"收益 / 成本"排序：

| 步骤 | 内容 | 收益 | 依赖模型 |
|---|---|---|---|
| **1** | `quality.json` + 运行时应用参数（分辨率 / 阴影 / LOD 阈值 / MSAA） | **最大** | 否 |
| **2** | 低档关点光源阴影 | **大** | 否 |
| **3** | 地块 MultiMesh 合批（256 个 draw call） | **大** | 否 |
| **4** | 补 `ProxyFactory` 模型加载 + 按档位选 `_mobile` | 中 | 是 |
| **5** | 设置面板 + 自动降档 | 体验 | 否 |
| **6** | 重要建筑手动 LOD（路径 B） | 小 | 是 |

**第 1~3 步不依赖任何模型，现在就能做，收益最大。**
第 4 步之后才需要美术出两套模型。

> **第 3 步是独立问题**：`scene_builder.gd` 给 256 格各建一个 `MeshInstance3D`，
> 全仓库无 `MultiMesh`。这和画质无关，**低画质也救不回来**，必须单独做。

---

## 10. 交付自检清单

### 画质系统

- [ ] `data/config/quality.json` 有 4 个档位，字段齐全
- [ ] 首次启动按平台选默认档位
- [ ] 切换档位**立即生效**，不需要重启
- [ ] 分辨率、阴影、LOD 阈值、MSAA 都按档位生效
- [ ] 低档**已关闭**点光源阴影
- [ ] 切换档位后场上模型按新档位重载
- [ ] 自动降档只降不升，并提示玩家
- [ ] 设置面板里**没有**渲染器选项（技术限制）

### 模型（配合画质）

- [ ] 重要模型有 `_mobile` 版本，面数符合 `PERF_BUDGET.md`
- [ ] 手机版贴图降一档
- [ ] `manifest.json` 加了 `mobile` / `lods` / `tris` 字段
- [ ] 加载失败能回退占位体，不崩

### 平台

- [ ] `project.godot` 的 `rendering_method.mobile = "gl_compatibility"`
- [x] `import_etc2_astc = true`（已在 `project.godot:40` 开启）
- [ ] 手机端单独验证过雾和后处理表现

---

## 11. 归属与任务拆分

| 任务 | 节点 | 依赖 |
|---|---|---|
| `quality.json` + 运行时应用 | `render` | 无 |
| 地块 MultiMesh 合批 | `render` | 无 |
| `ProxyFactory` 模型加载 + LOD 选择 | `render` | 无 |
| 设置面板 + 自动降档 | `ui` | 画质系统 |
| `_mobile` 模型与 LOD 资产 | `assets` | 清单 |
| 平台配置（渲染器 / 压缩） | 总控 | 无 |

**跨节点的部分要写提案**（按 `AGENTS.md` 的约定），不要直接改别人的路径。

---

## 12. 与其他文档的关系

| 文档 | 讲什么 |
|---|---|
| 本文 | **画质**：档位、减面实现、平台适配 |
| `docs/PERF_BUDGET.md` | **预算**：面数上限、实例数、骨骼 LOD、帧率目标 |
| `docs/FOG_AND_VISION.md` | **迷雾与视野**：雾、遮罩着色器的渲染器差异 |
| `docs/ART_STYLE.md` | **总纲**：风格、造型、运动（骨架 vs 变换）、生成管线 |
| `docs/ART_ASSET_LIST.md` | **清单**：模型名字、用途、位置、骨架碰撞 |
| `docs/ART_STYLE.md` | **风格**：配色、材质、提示词 |
| `docs/UI_STANDARDS.md` | **界面**：设置面板、主题 |

> 减面的面数上限以 `PERF_BUDGET.md` 为准。
