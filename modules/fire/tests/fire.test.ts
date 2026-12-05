import { describe, expect, it } from 'vitest';
import { Clock, EventBus, Game, Rng, World } from '@game/core';
import { createFireModule } from '../src';
import type { IDataAccess } from '@game/contracts';

function makeData(): IDataAccess {
  return {
    buildings: {
      fire: {
        id: 'fire',
        name: '诡火',
        assetId: 'building_fire',
        footprint: { w: 1, d: 1 },
        height: 1.2,
        levels: [
          { level: 1, cost: 3, stats: { radius: 5, capacity: 30, burnPerSec: 0.5 } },
          { level: 2, cost: 10, stats: { radius: 10, capacity: 80, burnPerSec: 0.5 } },
        ],
        upgradeOptions: [],
        tags: ['core'],
      },
    },
    monsters: {},
    items: {},
    map: {
      id: 'test',
      name: '测试地图',
      cellSize: 1,
      legend: { '.': { tile: 'wasteland', assetId: 'tile_wasteland', height: 0, walkable: true } },
      rows: ['...', '...', '...'],
    },
    config: {
      daynight: { dayLength: 120, duskStart: 0.5, nightStart: 0.6, dawnStart: 0.95 },
      economy: {
        startGuishi: 10,
        trap: {
          cost: 3,
          durability: 5,
          minBiteDelay: 6,
          maxBiteDelay: 14,
          maxWait: 30,
          reelTime: 1.5,
          minThrowDistance: 1,
          maxThrowDistance: 8,
        },
        trappable: ['monkey_ghost'],
      },
    },
  };
}

function makeGame() {
  const data = makeData();
  const game = new Game({
    modules: [createFireModule()],
    ctx: { data, clock: new Clock(data.config.daynight.dayLength), rng: new Rng(1) },
  });
  game.start();
  const fire = game.services.get('fire');
  const place = (id: string, level = 1) =>
    game.bus.emit('building.placed', { id, defId: 'fire', pos: { x: 0, y: 0, z: 0 }, level });
  return { game, fire, place, bus: game.bus, world: game.world };
}

describe('诡火安全圈', () => {
  it('光圈内安全，圈外不安全', () => {
    const { fire, place } = makeGame();
    place('f1');
    expect(fire.isSafe({ x: 0, y: 0, z: 0 })).toBe(true);
    expect(fire.isSafe({ x: 4, y: 0, z: 0 })).toBe(true);
    expect(fire.isSafe({ x: 6, y: 0, z: 0 })).toBe(false);
  });

  it('高度也算距离：站得高会出圈', () => {
    const { fire, place } = makeGame();
    place('f1');
    // 水平 4 米、高 4 米，距离约 5.66 米，超出半径 5
    expect(fire.isSafe({ x: 4, y: 4, z: 0 })).toBe(false);
  });

  it('没有诡火时处处不安全', () => {
    const { fire } = makeGame();
    expect(fire.isSafe({ x: 0, y: 0, z: 0 })).toBe(false);
  });
});

describe('燃料消耗', () => {
  it('随时间下降并发出事件', () => {
    const { game, fire, place, bus } = makeGame();
    const events: number[] = [];
    bus.on('fire.fuelChanged', (e) => events.push(e.fuel));
    place('f1');
    const before = events[events.length - 1] ?? 0;
    game.step(1);
    const after = events[events.length - 1];
    expect(after).toBeCloseTo(before - 0.5, 5);
    expect(fire.radiusOf('f1')).toBe(5);
  });

  it('加燃料不超过上限', () => {
    const { fire, place, bus } = makeGame();
    place('f1');
    let last = { fuel: 0, capacity: 0 };
    bus.on('fire.fuelChanged', (e) => (last = { fuel: e.fuel, capacity: e.capacity }));
    fire.addFuel('f1', 999);
    expect(last.fuel).toBe(30);
    expect(last.capacity).toBe(30);
  });

  it('燃料耗尽后熄灭，安全圈消失', () => {
    const { game, fire, place, bus } = makeGame();
    const extinguished: string[] = [];
    bus.on('fire.extinguished', (e) => extinguished.push(e.fireId));
    place('f1');
    for (let i = 0; i < 40; i++) game.step(1);
    expect(extinguished).toContain('f1');
    expect(fire.radiusOf('f1')).toBe(0);
    expect(fire.isSafe({ x: 0, y: 0, z: 0 })).toBe(false);
  });
});

describe('升级', () => {
  it('升级后半径与容量按新等级生效', () => {
    const { fire, place, bus } = makeGame();
    place('f1', 1);
    expect(fire.radiusOf('f1')).toBe(5);
    const radii: number[] = [];
    bus.on('fire.radiusChanged', (e) => radii.push(e.radius));
    bus.emit('building.upgraded', {
      id: 'f1',
      defId: 'fire',
      level: 2,
      pos: { x: 0, y: 0, z: 0 },
    });
    expect(fire.radiusOf('f1')).toBe(10);
    expect(radii).toContain(10);
  });

  it('被摧毁后安全圈消失', () => {
    const { fire, place, bus } = makeGame();
    place('f1');
    bus.emit('building.destroyed', { id: 'f1', defId: 'fire', pos: { x: 0, y: 0, z: 0 } });
    expect(fire.radiusOf('f1')).toBe(0);
  });
});

describe('确定性', () => {
  it('相同输入产生相同事件序列', () => {
    const run = () => {
      const { game, place, bus } = makeGame();
      const log: string[] = [];
      bus.on('fire.fuelChanged', (e) => log.push(`fuel:${e.fuel.toFixed(4)}`));
      bus.on('fire.extinguished', (e) => log.push(`out:${e.fireId}`));
      place('f1');
      for (let i = 0; i < 10; i++) game.step(0.5);
      return log.join('|');
    };
    expect(run()).toBe(run());
  });
});

describe('未使用的核心对象', () => {
  it('世界与总线可独立使用', () => {
    const bus = new EventBus();
    const world = new World();
    let hit = 0;
    bus.on('entity.added', () => (hit += 1));
    world.add({ id: 'a', kind: 'test', pos: { x: 0, y: 0, z: 0 }, data: {} });
    expect(world.list('test')).toHaveLength(1);
    expect(hit).toBe(0);
    bus.emit('entity.added', { id: 'a', kind: 'test', pos: { x: 0, y: 0, z: 0 } });
    expect(hit).toBe(1);
  });
});

describe('边界情况', () => {
  it('查询不存在的诡火返回 0，加燃料不报错', () => {
    const { fire } = makeGame();
    expect(fire.radiusOf('不存在')).toBe(0);
    expect(() => fire.addFuel('不存在', 10)).not.toThrow();
    expect(fire.isSafe({ x: 0, y: 0, z: 0 })).toBe(false);
  });

  it('加负数燃料被忽略', () => {
    const { fire, place } = makeGame();
    place('f1');
    const before = fire.radiusOf('f1');
    fire.addFuel('f1', -50);
    expect(fire.radiusOf('f1')).toBe(before);
  });
});
