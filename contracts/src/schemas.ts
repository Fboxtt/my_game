import { z } from 'zod';

export const Vec3Schema = z.object({
  x: z.number(),
  y: z.number(),
  z: z.number(),
});

/** 建筑等级。stats 是键值对，具体含义由使用它的模块定义。 */
export const BuildingLevelSchema = z.object({
  level: z.number().int().min(1),
  cost: z.number().min(0),
  stats: z.record(z.string(), z.number()),
});

/** 升级方向词条。quality=mutation 表示质变词条。 */
export const UpgradeOptionSchema = z.object({
  id: z.string().min(1),
  name: z.string().min(1),
  description: z.string(),
  quality: z.enum(['normal', 'rare', 'mutation']),
  effects: z.record(z.string(), z.number()).default({}),
});

export const BuildingDefSchema = z.object({
  id: z.string().min(1),
  name: z.string().min(1),
  /** 资产 ID，对应 assets/manifest.json 里的条目 */
  assetId: z.string().min(1),
  /** 占地格数：w 沿 x 轴，d 沿 z 轴 */
  footprint: z.object({ w: z.number().int().min(1), d: z.number().int().min(1) }),
  height: z.number().positive(),
  levels: z.array(BuildingLevelSchema).min(1),
  upgradeOptions: z.array(UpgradeOptionSchema).default([]),
  tags: z.array(z.string()).default([]),
});

export const MonsterDefSchema = z.object({
  id: z.string().min(1),
  name: z.string().min(1),
  assetId: z.string().min(1),
  hp: z.number().positive(),
  speed: z.number().positive(),
  /** 是否飞行单位。飞行单位不走地面寻路 */
  flying: z.boolean(),
  /** 飞行高度，地面单位为 0 */
  altitude: z.number().min(0),
  /** 击杀掉落的诡石 */
  guishi: z.number().int().min(0),
  tags: z.array(z.string()).default([]),
});

export const ItemDefSchema = z.object({
  id: z.string().min(1),
  name: z.string().min(1),
  assetId: z.string().min(1),
  /** 稀有度沿用原著异宝品级 */
  rarity: z.enum(['white', 'green', 'blue', 'yellow', 'purple', 'red', 'rainbow']),
  description: z.string(),
  effects: z.record(z.string(), z.number()).default({}),
});

/** 地图图例：字符 → 地块 */
export const MapLegendEntrySchema = z.object({
  tile: z.string().min(1),
  assetId: z.string().min(1),
  /** 地块顶面高度（米） */
  height: z.number(),
  walkable: z.boolean(),
});

export const GameMapSchema = z.object({
  id: z.string().min(1),
  name: z.string().min(1),
  /** 一格边长（米） */
  cellSize: z.number().positive(),
  legend: z.record(z.string(), MapLegendEntrySchema),
  /** 字符画，每行等长 */
  rows: z.array(z.string().min(1)).min(1),
});

/** 昼夜配置。三个分界点是"一天内的进度"（0~1），必须递增。 */
export const DayNightConfigSchema = z
  .object({
    /** 一整天的秒数 */
    dayLength: z.number().positive(),
    duskStart: z.number().min(0).max(1),
    nightStart: z.number().min(0).max(1),
    dawnStart: z.number().min(0).max(1),
  })
  .refine((c) => c.duskStart < c.nightStart && c.nightStart < c.dawnStart, {
    message: '必须满足 duskStart < nightStart < dawnStart',
  });

/** 捕兽夹参数 */
export const TrapConfigSchema = z
  .object({
    /** 每次抛夹消耗的诡石 */
    cost: z.number().int().min(0),
    /** 夹子可捕获次数，用完即损坏 */
    durability: z.number().int().min(1),
    /** 咬钩等待时间下限（秒） */
    minBiteDelay: z.number().positive(),
    /** 咬钩等待时间上限（秒） */
    maxBiteDelay: z.number().positive(),
    /** 超过这个时间没咬钩就算落空（秒） */
    maxWait: z.number().positive(),
    /** 拉回光圈所需时间（秒） */
    reelTime: z.number().positive(),
    minThrowDistance: z.number().min(0),
    maxThrowDistance: z.number().positive(),
  })
  .refine((c) => c.minBiteDelay <= c.maxBiteDelay, {
    message: 'minBiteDelay 不能大于 maxBiteDelay',
  })
  .refine((c) => c.minThrowDistance <= c.maxThrowDistance, {
    message: 'minThrowDistance 不能大于 maxThrowDistance',
  });

/** 经济配置 */
export const EconomyConfigSchema = z.object({
  /** 开局诡石 */
  startGuishi: z.number().int().min(0),
  trap: TrapConfigSchema,
  /** 可被捕兽夹捕获的诡物种类，对应数据层诡物表里的 id */
  trappable: z.array(z.string().min(1)).min(1),
});

/** 资产规格：模型必须符合的尺寸与朝向约定 */
export const AssetSpecSchema = z.object({
  /** 包围盒尺寸 [x, y, z]（米） */
  size: z.tuple([z.number().positive(), z.number().positive(), z.number().positive()]),
  /** 锚点偏移 [x, y, z]，默认在脚底中心 */
  anchor: z.tuple([z.number(), z.number(), z.number()]).default([0, 0, 0]),
  /** 模型默认朝向，引擎会自动校正 */
  facing: z.enum(['+x', '-x', '+z', '-z']).default('+x'),
  scale: z.number().positive().default(1),
  /** 需要的动画片段名 */
  anims: z.array(z.string()).default([]),
  /** 占位体形状与颜色，模型缺失时使用 */
  proxy: z.enum(['box', 'cylinder', 'capsule', 'cone', 'sphere']).default('box'),
  color: z.string().regex(/^#[0-9a-fA-F]{6}$/).default('#888888'),
});

export const AssetEntrySchema = z.object({
  kind: z.enum(['model', 'texture', 'anim', 'audio']),
  /** 真实文件路径（相对 assets/）。缺省则使用占位体 */
  path: z.string().optional(),
  spec: AssetSpecSchema,
});

export const AssetManifestSchema = z.object({
  version: z.string().min(1),
  assets: z.record(z.string(), AssetEntrySchema),
});

/** 整体美术风格。换风格只改这个文件。 */
export const StyleSchema = z.object({
  palette: z.record(z.string(), z.string()),
  lighting: z.object({
    sunColor: z.string(),
    sunIntensity: z.number().min(0),
    ambientDay: z.number().min(0),
    ambientNight: z.number().min(0),
    fogColorDay: z.string(),
    fogColorNight: z.string(),
    fogDensity: z.number().min(0),
  }),
  camera: z.object({
    /** 俯角（度） */
    pitchDeg: z.number().min(10).max(90),
    /** 偏航角（度） */
    yawDeg: z.number(),
    distance: z.number().positive(),
    ortho: z.boolean(),
    fov: z.number().positive().optional(),
  }),
  post: z
    .object({
      vignette: z.number().min(0).max(1).default(0),
      saturation: z.number().min(0).default(1),
    })
    .default({ vignette: 0, saturation: 1 }),
});

export type BuildingLevel = z.infer<typeof BuildingLevelSchema>;
export type UpgradeOption = z.infer<typeof UpgradeOptionSchema>;
export type BuildingDef = z.infer<typeof BuildingDefSchema>;
export type MonsterDef = z.infer<typeof MonsterDefSchema>;
export type ItemDef = z.infer<typeof ItemDefSchema>;
export type MapLegendEntry = z.infer<typeof MapLegendEntrySchema>;
export type GameMap = z.infer<typeof GameMapSchema>;
export type DayNightConfig = z.infer<typeof DayNightConfigSchema>;
export type TrapConfig = z.infer<typeof TrapConfigSchema>;
export type EconomyConfig = z.infer<typeof EconomyConfigSchema>;
export type AssetSpec = z.infer<typeof AssetSpecSchema>;
export type AssetEntry = z.infer<typeof AssetEntrySchema>;
export type AssetManifest = z.infer<typeof AssetManifestSchema>;
export type Style = z.infer<typeof StyleSchema>;
