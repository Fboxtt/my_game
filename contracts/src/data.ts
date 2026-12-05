import type {
  BuildingDef,
  DayNightConfig,
  EconomyConfig,
  GameMap,
  ItemDef,
  MonsterDef,
} from './schemas';

/**
 * 数据访问接口。数据由入口（app）从 data 仓加载并校验后注入，
 * 模块只通过这个接口读，不直接 import 数据文件——这样数据文件
 * 怎么组织都不会泄漏进模块。
 */
export interface IDataAccess {
  buildings: Record<string, BuildingDef>;
  monsters: Record<string, MonsterDef>;
  items: Record<string, ItemDef>;
  map: GameMap;
  config: {
    daynight: DayNightConfig;
    economy: EconomyConfig;
  };
}
