import type { EntityId, ResourceKey, Vec3 } from './types';

/** 诡火对外能力。其他模块只认这个接口，不认实现。 */
export interface IFireService {
  /** 该位置是否在任意诡火的安全圈内 */
  isSafe(pos: Vec3): boolean;
  /** 往指定诡火加燃料。超出上限的部分会被丢弃。 */
  addFuel(fireId: EntityId, amount: number): void;
  /** 指定诡火当前的安全半径，熄灭了返回 0 */
  radiusOf(fireId: EntityId): number;
}

/** 资源账本对外能力。诡石是主货币，其他模块通过它读写资源。 */
export interface IEconomyService {
  /** 当前数量 */
  get(key: ResourceKey): number;
  /** 增加资源。amount 必须为正，否则忽略。 */
  add(key: ResourceKey, amount: number): void;
  /** 扣除资源。余额不足时返回 false 且不扣。 */
  spend(key: ResourceKey, amount: number): boolean;
  /** 余额是否够 */
  canAfford(key: ResourceKey, amount: number): boolean;
}

/**
 * 捕兽夹状态。原著里「抛夹 → 等绳动 → 拉回光圈 → 补刀 → 刨尸」是一个完整操作链，
 * 所以状态机是单向推进的：
 *
 *   idle ──throwTrap──▶ waiting ──咬钩──▶ sprung ──reel──▶ reeled ──finish──▶ idle
 *                          │                  │
 *                          └──超时/耐久耗尽────┴──▶ idle（发出 trap.expired）
 */
export type TrapState = 'idle' | 'waiting' | 'sprung' | 'reeled';

/** 捕兽夹对外能力。UI 与其他模块通过它操作捕兽夹。 */
export interface ITrapService {
  /** 当前状态 */
  readonly state: TrapState;
  /** 夹子剩余耐久（次）。0 表示夹子已损坏 */
  readonly durability: number;
  /** 抛夹。origin 是抛夹者位置（应在光圈内），target 是落点（应在光圈外）。成功返回 true。 */
  throwTrap(origin: Vec3, target: Vec3): boolean;
  /** 把夹住的诡物拉回 origin。只能在 sprung 状态调用。 */
  reel(): boolean;
  /**
   * 补刀并刨尸，返回获得的诡石数；失败返回 0。
   * 只能在 reeled 状态调用，且诡物必须在安全圈内（诡物怕光，圈外补刀太危险）。
   */
  finish(): number;
}

/**
 * 服务登记表。新增服务必须在这里登记（属于契约改动）。
 * key 是模块之间约定的名字，值是接口类型。
 */
export interface ServiceMap {
  fire: IFireService;
  economy: IEconomyService;
  trap: ITrapService;
}
