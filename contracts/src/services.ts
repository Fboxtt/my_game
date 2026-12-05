import type { EntityId, Vec3 } from './types';

/** 诡火对外能力。其他模块只认这个接口，不认实现。 */
export interface IFireService {
  /** 该位置是否在任意诡火的安全圈内 */
  isSafe(pos: Vec3): boolean;
  /** 往指定诡火加燃料。超出上限的部分会被丢弃。 */
  addFuel(fireId: EntityId, amount: number): void;
  /** 指定诡火当前的安全半径，熄灭了返回 0 */
  radiusOf(fireId: EntityId): number;
}

/**
 * 服务登记表。新增服务必须在这里登记（属于契约改动）。
 * key 是模块之间约定的名字，值是接口类型。
 */
export interface ServiceMap {
  fire: IFireService;
}
