import {
  BuildingDefSchema,
  DayNightConfigSchema,
  EconomyConfigSchema,
  GameMapSchema,
  ItemDefSchema,
  MonsterDefSchema,
  type BuildingDef,
  type GameMap,
  type IDataAccess,
  type ItemDef,
  type MonsterDef,
} from '@game/contracts';

/**
 * 数据层的唯一出口。
 *
 * 文件是自动发现的：往 data/buildings 里丢一个 JSON 就会被加载，
 * 不需要改这里的代码——这是「改内容不读逻辑」的关键。
 * 加载后用契约层的 Schema 校验，字段缺失或类型不对会在启动时直接报错。
 */

type Schema<T> = { parse: (v: unknown) => T };

function mustParse<T>(schema: Schema<T>, value: unknown, label: string): T {
  try {
    return schema.parse(value);
  } catch (err) {
    throw new Error(`数据校验失败：${label}\n${String(err)}`);
  }
}

function loadDir<T extends { id: string }>(
  schema: Schema<T>,
  files: Record<string, unknown>,
  kind: string
): Record<string, T> {
  const out: Record<string, T> = {};
  for (const [path, raw] of Object.entries(files)) {
    const label = path.replace(/^\.\.\//, '');
    const def = mustParse(schema, raw, label);
    if (out[def.id]) throw new Error(`${kind} id 重复：${def.id}（${label}）`);
    out[def.id] = def;
  }
  return out;
}

const buildingFiles = import.meta.glob('../buildings/*.json', { eager: true });
const monsterFiles = import.meta.glob('../monsters/*.json', { eager: true });
const itemFiles = import.meta.glob('../items/*.json', { eager: true });
const mapFiles = import.meta.glob('../maps/*.json', { eager: true });
const configFiles = import.meta.glob('../config/*.json', { eager: true });
const mapEntries = Object.entries(mapFiles);

export function loadData(): IDataAccess {
  const buildings: Record<string, BuildingDef> = loadDir(BuildingDefSchema, buildingFiles, '建筑');
  const monsters: Record<string, MonsterDef> = loadDir(MonsterDefSchema, monsterFiles, '诡物');
  const items: Record<string, ItemDef> = loadDir(ItemDefSchema, itemFiles, '物品');

  // 地图：暂时只支持一张，取第一张
  const firstMap = mapEntries[0];
  if (!firstMap) throw new Error('data/maps 里没有任何地图');
  const [mapLabel, mapRaw] = firstMap;
  const map: GameMap = mustParse(GameMapSchema, mapRaw, mapLabel.replace(/^\.\.\//, ''));

  const rowLength = map.rows[0]?.length ?? 0;
  for (const [i, row] of map.rows.entries()) {
    if (row.length !== rowLength) {
      throw new Error(`地图 ${map.id} 第 ${i + 1} 行长度 ${row.length} 与首行 ${rowLength} 不一致`);
    }
    for (const ch of row) {
      if (!map.legend[ch]) throw new Error(`地图 ${map.id} 第 ${i + 1} 行出现未登记的字符「${ch}」`);
    }
  }

  const daynightRaw = configFiles['../config/daynight.json'];
  if (!daynightRaw) throw new Error('缺少 data/config/daynight.json');

  const economyRaw = configFiles['../config/economy.json'];
  if (!economyRaw) throw new Error('缺少 data/config/economy.json');

  const economy = mustParse(EconomyConfigSchema, economyRaw, 'config/economy.json');

  // 可捕获的诡物必须在诡物表里存在，否则配置写错了
  for (const kind of economy.trappable) {
    if (!monsters[kind]) {
      throw new Error(`config/economy.json 的 trappable 引用了不存在的诡物：${kind}`);
    }
  }

  return {
    buildings,
    monsters,
    items,
    map,
    config: {
      daynight: mustParse(DayNightConfigSchema, daynightRaw, 'config/daynight.json'),
      economy,
    },
  };
}
