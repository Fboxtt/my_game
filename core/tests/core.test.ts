import { describe, expect, it } from 'vitest';
import { Clock, EventBus, Game, Rng, World } from '@game/core';
import type { IDataAccess } from '@game/contracts';

function emptyData(): IDataAccess {
  return {
    buildings: {},
    monsters: {},
    items: {},
    map: {
      id: 't',
      name: 't',
      cellSize: 1,
      legend: { '.': { tile: 'w', assetId: 'tile_wasteland', height: 0, walkable: true } },
      rows: ['..', '..'],
    },
    config: {
      daynight: { dayLength: 100, duskStart: 0.5, nightStart: 0.6, dawnStart: 0.95 },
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

describe('事件总线', () => {
  it('订阅后能收到事件', () => {
    const bus = new EventBus();
    const seen: number[] = [];
    bus.on('time.tick', (e) => seen.push(e.day));
    bus.emit('time.tick', { day: 3, t: 0, phase: 'day' });
    expect(seen).toEqual([3]);
  });

  it('取消订阅后不再收到', () => {
    const bus = new EventBus();
    let count = 0;
    const off = bus.on('time.tick', () => (count += 1));
    bus.emit('time.tick', { day: 1, t: 0, phase: 'day' });
    off();
    bus.emit('time.tick', { day: 1, t: 0, phase: 'day' });
    expect(count).toBe(1);
  });

  it('回调里增删监听器不影响本次派发', () => {
    const bus = new EventBus();
    const order: string[] = [];
    bus.on('time.tick', () => {
      order.push('a');
      bus.on('time.tick', () => order.push('late'));
    });
    bus.on('time.tick', () => order.push('b'));
    bus.emit('time.tick', { day: 1, t: 0, phase: 'day' });
    expect(order).toEqual(['a', 'b']);
  });
});

describe('世界', () => {
  it('按 kind 索引，重复 id 报错', () => {
    const world = new World();
    world.add({ id: 'a', kind: 'fire', pos: { x: 0, y: 0, z: 0 }, data: {} });
    world.add({ id: 'b', kind: 'monster', pos: { x: 1, y: 0, z: 0 }, data: {} });
    expect(world.list('fire')).toHaveLength(1);
    expect(world.list()).toHaveLength(2);
    expect(() => world.add({ id: 'a', kind: 'fire', pos: { x: 0, y: 0, z: 0 }, data: {} })).toThrow();
    world.remove('a');
    expect(world.list('fire')).toHaveLength(0);
  });
});

describe('时钟与随机数', () => {
  it('时钟跨天进位', () => {
    const clock = new Clock(10);
    clock.advance(25);
    expect(clock.day).toBe(3);
    expect(clock.t).toBeCloseTo(5, 5);
  });

  it('相同种子结果一致', () => {
    const a = new Rng(42);
    const b = new Rng(42);
    const seqA = Array.from({ length: 5 }, () => a.next());
    const seqB = Array.from({ length: 5 }, () => b.next());
    expect(seqA).toEqual(seqB);
  });
});

describe('游戏主体', () => {
  it('未启动时 step 报错，重复启动报错', () => {
    const data = emptyData();
    const game = new Game({
      modules: [],
      ctx: { data, clock: new Clock(100), rng: new Rng(1) },
    });
    expect(() => game.step(0.1)).toThrow();
    game.start();
    expect(() => game.start()).toThrow();
    expect(() => game.step(0.1)).not.toThrow();
  });

  it('取未注册的服务会给出明确报错', () => {
    const data = emptyData();
    const game = new Game({
      modules: [],
      ctx: { data, clock: new Clock(100), rng: new Rng(1) },
    });
    game.start();
    expect(() => game.services.get('fire')).toThrow(/未注册/);
  });
});
