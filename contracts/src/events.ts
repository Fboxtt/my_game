import type { DayPhase, EntityId, ResourceKey, Vec3 } from './types';

/**
 * 事件契约。事件名和字段是模块之间唯一的数据通道。
 *
 * 规则：
 * - 只增不删。废弃字段先标 @deprecated，保留至少一个契约主版本。
 * - 字段语义不变。改语义等于破坏性改动，必须升主版本号。
 * - 事件不携带实现细节（不要把模块内部状态整个塞进来）。
 */
export interface GameEvents {
  /** 每次逻辑推进都会发，由 core 发出 */
  'time.tick': { day: number; t: number; phase: DayPhase };

  /** 昼夜阶段切换，由昼夜模块发出 */
  'time.phaseChanged': { phase: DayPhase; day: number };

  /** 实体被放入世界 */
  'entity.added': { id: EntityId; kind: string; pos: Vec3 };

  /** 实体被移除 */
  'entity.removed': { id: EntityId; kind: string };

  /** 建筑落成。defId 对应数据层建筑表里的 id */
  'building.placed': { id: EntityId; defId: string; pos: Vec3; level: number };

  /** 建筑升级。level 是升级后的等级 */
  'building.upgraded': { id: EntityId; defId: string; level: number; pos: Vec3 };

  /** 建筑被摧毁 */
  'building.destroyed': { id: EntityId; defId: string; pos: Vec3 };

  /** 诡火燃料变化。capacity 是当前等级的上限 */
  'fire.fuelChanged': { fireId: EntityId; fuel: number; capacity: number };

  /** 诡火安全半径变化。渲染层据此缩放光圈 */
  'fire.radiusChanged': { fireId: EntityId; radius: number };

  /** 诡火熄灭。熄灭后底座损坏，需要重新建造 */
  'fire.extinguished': { fireId: EntityId; pos: Vec3 };

  /** 诡物出现 */
  'monster.spawned': { id: EntityId; kind: string; pos: Vec3 };

  /** 诡物被击杀。guishi 是掉落的诡石数量 */
  'monster.killed': { id: EntityId; kind: string; pos: Vec3; guishi: number };

  /** 诡潮波次开始。wave 从 1 开始 */
  'wave.started': { wave: number; day: number; count: number };

  /** 诡潮波次结束 */
  'wave.ended': { wave: number; day: number; killed: number };

  /** 资源数量变化。delta 可为负 */
  'resource.changed': { key: ResourceKey; value: number; delta: number };

  /** 捕兽夹抛出。target 是落点 */
  'trap.thrown': { id: EntityId; origin: Vec3; target: Vec3 };

  /** 夹子咬钩（绳动了）。monsterKind 是夹住的诡物种类 */
  'trap.sprung': { id: EntityId; pos: Vec3; monsterKind: string };

  /** 诡物被拉回光圈 */
  'trap.reeled': { id: EntityId; pos: Vec3; monsterKind: string };

  /** 补刀并刨尸完成。guishi 是本次获得的诡石 */
  'trap.cleared': { id: EntityId; pos: Vec3; monsterKind: string; guishi: number };

  /** 夹子落空或损坏。reason 说明原因 */
  'trap.expired': { id: EntityId; pos: Vec3; reason: 'timeout' | 'worn' };
}
