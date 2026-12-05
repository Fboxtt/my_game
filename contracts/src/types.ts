import type { GameEvents } from './events';
import type { ServiceMap } from './services';
import type { IDataAccess } from './data';

/** 三维坐标，单位米。逻辑层是真 3D，高度（y）参与玩法计算。 */
export interface Vec3 {
  x: number;
  y: number;
  z: number;
}

export type EntityId = string;

/** 资源键。新增资源需在契约层登记。 */
export type ResourceKey = 'guishi' | 'food' | 'water';

/** 昼夜阶段。 */
export type DayPhase = 'day' | 'dusk' | 'night';

/** 世界里的一个实体。data 里放模块私有的运行时状态。 */
export interface Entity {
  id: EntityId;
  /** 实体种类：'fire' | 'building' | 'monster' | 'npc' 等 */
  kind: string;
  pos: Vec3;
  data: Record<string, unknown>;
}

/** 事件总线。模块之间唯一的通信方式。 */
export interface IEventBus {
  emit<K extends keyof GameEvents>(type: K, payload: GameEvents[K]): void;
  on<K extends keyof GameEvents>(type: K, handler: (payload: GameEvents[K]) => void): () => void;
}

/** 世界状态存储。只有 core 和模块自己写的部分可改。 */
export interface IWorld {
  add(entity: Entity): void;
  get(id: EntityId): Entity | undefined;
  remove(id: EntityId): void;
  list(kind?: string): Entity[];
}

/** 时钟。只读，推进由 core 负责。 */
export interface IClock {
  /** 当前在一天内的秒数 */
  readonly t: number;
  readonly day: number;
  readonly dayLength: number;
}

/** 可复现的随机数。同一个种子结果一致，测试和数值模拟依赖这一点。 */
export interface IRng {
  next(): number;
  range(min: number, max: number): number;
  int(min: number, max: number): number;
  pick<T>(items: readonly T[]): T;
}

/**
 * 服务注册表。模块把自己的公开能力注册进来，其他模块通过契约里声明的
 * 接口按 key 取用——实现可以被替换，消费方不知道实现细节。
 *
 * 注意：模块只能在 init 里注册、只能在 tick 或事件回调里取用，
 * 这样模块初始化顺序不会成为问题。
 */
export interface IServiceRegistry {
  register<K extends keyof ServiceMap>(key: K, impl: ServiceMap[K]): void;
  get<K extends keyof ServiceMap>(key: K): ServiceMap[K];
}

/** 模块初始化时拿到的上下文。 */
export interface ModuleContext {
  bus: IEventBus;
  world: IWorld;
  clock: IClock;
  rng: IRng;
  services: IServiceRegistry;
  data: IDataAccess;
}

/** 所有玩法模块的统一形状。 */
export interface GameModule {
  readonly name: string;
  init(ctx: ModuleContext): void;
  /** 固定步长推进，dt 单位秒 */
  tick(dt: number): void;
  dispose?(): void;
}
