import { describe, expect, it } from 'vitest';
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { CONTRACT_VERSION } from '@game/contracts';
import { loadData } from '@game/data';
import { manifest } from '@game/assets';

const ROOT = fileURLToPath(new URL('..', import.meta.url));

function readPkg(rel: string) {
  return JSON.parse(readFileSync(join(ROOT, rel, 'package.json'), 'utf8'));
}

function listModules(): string[] {
  const dir = join(ROOT, 'modules');
  if (!existsSync(dir)) return [];
  return readdirSync(dir)
    .filter((name) => statSync(join(dir, name)).isDirectory())
    .map((name) => `modules/${name}`);
}

/**
 * 集成测试：检查「模块与模块之间对不对得上」。
 * 单个模块内部的问题由它自己的单元测试负责。
 */
describe('契约版本', () => {
  it('契约层版本号与导出的 CONTRACT_VERSION 一致', () => {
    expect(readPkg('contracts').version).toBe(CONTRACT_VERSION);
  });

  it('所有包都声明了契约版本范围', () => {
    const repos = ['core', 'data', 'assets', 'render', 'app', ...listModules()];
    for (const repo of repos) {
      const pkg = readPkg(repo);
      expect(pkg.peerDependencies?.['@game/contracts'], `${repo} 缺少契约版本声明`).toBeTruthy();
    }
  });
});

describe('模块规整度', () => {
  it('每个模块都有说明文档、自测和唯一出口', () => {
    for (const mod of listModules()) {
      expect(existsSync(join(ROOT, mod, 'MODULE.md')), `${mod} 缺少 MODULE.md`).toBe(true);
      expect(existsSync(join(ROOT, mod, 'src/index.ts')), `${mod} 缺少 src/index.ts`).toBe(true);
      const tests = existsSync(join(ROOT, mod, 'tests'))
        ? readdirSync(join(ROOT, mod, 'tests')).filter((f) => f.endsWith('.test.ts'))
        : [];
      expect(tests.length, `${mod} 缺少自测`).toBeGreaterThan(0);
    }
  });
});

describe('数据与资产', () => {
  it('数据层引用的资产都在清单里', () => {
    const data = loadData();
    const refs: string[] = [];
    for (const b of Object.values(data.buildings)) refs.push(b.assetId);
    for (const m of Object.values(data.monsters)) refs.push(m.assetId);
    for (const i of Object.values(data.items)) refs.push(i.assetId);
    for (const legend of Object.values(data.map.legend)) refs.push(legend.assetId);

    for (const id of refs) {
      expect(manifest.assets[id], `资产未登记：${id}`).toBeTruthy();
    }
  });

  it('建筑等级连续且从 1 开始', () => {
    const data = loadData();
    for (const def of Object.values(data.buildings)) {
      const levels = def.levels.map((l) => l.level);
      expect(levels).toEqual(levels.map((_, i) => i + 1));
    }
  });

  it('诡火每一级都有安全半径与容量', () => {
    const data = loadData();
    const fire = data.buildings.fire;
    if (!fire) throw new Error('数据层缺少 fire 建筑');
    for (const level of fire.levels) {
      expect(level.stats.radius).toBeGreaterThan(0);
      expect(level.stats.capacity).toBeGreaterThan(0);
      expect(level.stats.burnPerSec).toBeGreaterThanOrEqual(0);
    }
  });

  it('地图每行等长且字符都已登记', () => {
    const map = loadData().map;
    const len = map.rows[0]?.length ?? 0;
    for (const row of map.rows) {
      expect(row.length).toBe(len);
      for (const ch of row) expect(map.legend[ch]).toBeTruthy();
    }
  });

  it('诡火等级越高安全半径越大', () => {
    const fire = loadData().buildings.fire;
    if (!fire) throw new Error('数据层缺少 fire 建筑');
    const radii = fire.levels.map((l) => l.stats.radius ?? 0);
    for (let i = 1; i < radii.length; i += 1) {
      expect(radii[i]).toBeGreaterThan(radii[i - 1] ?? 0);
    }
  });

  it('经济配置里的可捕获诡物都在诡物表里', () => {
    const data = loadData();
    for (const kind of data.config.economy.trappable) {
      expect(data.monsters[kind], `可捕获诡物不存在：${kind}`).toBeTruthy();
    }
  });

  it('捕兽夹数值自洽：咬钩延迟不超过落空时限', () => {
    const trap = loadData().config.economy.trap;
    expect(trap.minBiteDelay).toBeLessThanOrEqual(trap.maxBiteDelay);
    expect(trap.maxBiteDelay).toBeLessThanOrEqual(trap.maxWait);
    expect(trap.minThrowDistance).toBeLessThanOrEqual(trap.maxThrowDistance);
  });
});
