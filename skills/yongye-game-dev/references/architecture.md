# 架构参考

## 分层与目录

```
contracts/   契约层（冻结，仅总控可改）：共享类型、事件定义、服务接口、数据 Schema
core/        核心层（冻结）：事件总线、世界、时钟、随机数、模块调度
modules/     玩法模块，一个模块一个 AI，各带 MODULE.md 与自测
data/        纯内容 JSON：建筑、诡物、物品、地图、配置（自动发现）
assets/      美术：manifest 清单、style 风格参数、模型、占位体
render/      Three.js 渲染层：只读世界状态，不写游戏数据
app/         入口：组装数据、核心、模块、渲染
tests/       集成测试：跨模块对不对得上
tools/       总控脚本：校验、合并、看板、运行节点
worldbook/   小说设定，按主题拆成小文件
```

依赖方向只有一个：`modules → core → contracts`，`render → assets → contracts`，`app` 组装全部。模块之间**没有**依赖。

## 契约层（contracts）

| 文件 | 内容 |
|---|---|
| `types.ts` | `Vec3`（真 3D 坐标）、`Entity`、`IEventBus`、`IWorld`、`IClock`、`IRng`、`IServiceRegistry`、`ModuleContext`、`GameModule` |
| `events.ts` | `GameEvents`：事件名 → 载荷类型。规则是**只增不删**，改语义算破坏性改动 |
| `services.ts` | `ServiceMap`：模块对外注册的同步能力接口（如 `fire: IFireService`） |
| `schemas.ts` | Zod Schema：建筑、诡物、物品、地图、昼夜配置、资产清单、风格。既是校验也是类型来源 |
| `data.ts` | `IDataAccess`：模块读数据的唯一接口，不直接 import 数据文件 |
| `index.ts` | 统一出口 + `CONTRACT_VERSION` |

契约版本规则：新增字段/事件/可选属性 → 升次版本；删字段、改语义、改类型 → 升主版本并通知所有节点。模块在 `package.json` 的 `peerDependencies["@game/contracts"]` 声明依赖范围，校验脚本检查兼容性。

## 模块形状与事件总线

```ts
export function createFireModule(): GameModule {
  return {
    name: 'fire',
    init(ctx) { /* 注册服务、订阅事件 */ },
    tick(dt) { /* 固定步长推进 */ },
    dispose() { /* 可选 */ },
  };
}
```

- `init` 里只能**注册**服务、**订阅**事件；`tick` 或事件回调里才能**取用**服务——这样模块初始化顺序不成为问题。
- 事件派发时对监听器列表做快照，回调里增删监听器不影响本次派发。
- 事件不携带实现细节，不要把模块内部状态整个塞进载荷。
- 服务只能注册一次，重复注册会抛错；取用未注册的服务会给出明确报错。

`core` 每次 `step(dt)` 会先推进时钟并发出 `time.tick`，再依次调用所有模块的 `tick`。

## 数据驱动

- `data/src/index.ts` 用 `import.meta.glob` 自动发现 `data/buildings/*.json`、`data/monsters/*.json`、`data/items/*.json`、`data/maps/*.json`、`data/config/*.json`。**加一个 JSON 文件就生效，不用改代码。**
- 每个文件按契约层的 Zod Schema 校验，字段缺失或类型不对会在启动时直接报错并指出文件。
- id 重复、地图行不等长、地图出现未登记字符，都会在加载时抛错。
- 模块只通过 `ctx.data` 读，不 import 数据文件——数据怎么组织不会泄漏进模块。

## 资产与占位体

- `assets/manifest.json`：`资产 ID → { kind, path?, spec }`。`spec` 声明尺寸 `[x,y,z]`、锚点、朝向、缩放、需要的动画片段名、占位体形状与颜色。**数据层和逻辑层只写资产 ID，不写路径。**
- `assets/style.json`：调色板、光照、雾、相机（俯角、偏航、距离、是否正交、FOV）、后处理。整体换风格只改这一个文件。
- `path` 缺省或文件不存在时，渲染层用占位体（方块、圆柱、胶囊、圆锥、球）顶替，尺寸和颜色取自 `spec`。所以美术没到位时逻辑照样能跑能测。
- `check:assets` 检查：清单规格字段齐全、数据层引用的 ID 都已登记、声明了 `path` 的文件真实存在。

## 渲染层只读

`render/` 只订阅事件、读世界状态，**不写回任何游戏数据**。所以：

- 换掉整个渲染实现，玩法逻辑一行不用改。
- 逻辑测试不需要浏览器，可以无头跑。
- 诡火安全圈在 3D 里就是点光源 + 地面光环，光环半径直接读逻辑层事件 `fire.radiusChanged`——燃料不足光圈收缩在画面上自动成立。

2.5D 在这里定义：**相机角度固定（来自 `style.json`），但世界是真 3D**，高度参与玩法计算（安全圈是三维球形，站得高会出圈）。

## 确定性与测试

- 固定步长模拟（入口里 `STEP = 0.1`，每秒 10 次），与渲染帧率解耦。
- 随机数只用 `ctx.rng`（mulberry32），同一个种子结果完全一致——测试和数值模拟可复现。**不要用 `Math.random()`。**
- 测试结构：每个模块 `modules/<名字>/tests/*.test.ts`（自测），`core/tests/`（核心），`tests/integration.test.ts`（跨模块：契约版本声明、模块规整度、数据与资产引用）。
- 别名表由根目录 `aliases.ts` 自动扫描 `modules/*/src/index.ts` 生成，新增模块不需要手动维护。
