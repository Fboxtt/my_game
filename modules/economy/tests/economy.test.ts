import { describe, expect, it } from 'vitest';
import { Clock, Game, Rng } from '@game/core';
import type { GameModule, IDataAccess, IFireService, Vec3 } from '@game/contracts';
import { createEconomyModule } from '../src';

/** 光圈半径 5 米，中心在原点 */
const FIRE_RADIUS = 5;
const SAFE: Vec3 = { x: 0, y: 0, z: 0 };
/** 圈外 7 米：在抛掷距离内（1~8），且不在光圈内 */
const OUTSIDE: Vec3 = { x: 7, y: 0, z: 0 };

/**
 * 假的诡火模块：只提供 economy 需要的 isSafe。
 * 测试不依赖真 fire 模块——模块之间只能通过契约层的服务接口通信。
 */
function createFakeFire(): GameModule {
  const service: IFireService = {
    isSafe: (pos) => Math.hypot(pos.x, pos.y, pos.z) <= FIRE_RADIUS,
    addFuel: () => {},
    radiusOf: () => FIRE_RADIUS,
  };
  return {
    name: 'fake-fire',
    init(ctx) {
      ctx.services.register('fire', service);
    },
    tick() {},
  };
}

function makeData(): IDataAccess {
  return {
    buildings: {
      fire: {
        id: 'fire',
        name: '诡火',
        assetId: 'building_fire',
        footprint: { w: 1, d: 1 },
        height: 1.2,
        levels: [{ level: 1, cost: 3, stats: { radius: FIRE_RADIUS, capacity: 30, burnPerSec: 0 } }],
        upgradeOptions: [],
        tags: ['core'],
      },
    },
    monsters: {
      monkey_ghost: {
        id: 'monkey_ghost',
        name: '猴头鬼',
        assetId: 'monster_monkey_ghost',
        hp: 20,
        speed: 2.2,
        flying: false,
        altitude: 0,
        guishi: 4,
        tags: ['trappable'],
      },
    },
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
          durability: 3,
          minBiteDelay: 2,
          maxBiteDelay: 2,
          maxWait: 30,
          reelTime: 1,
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
    modules: [createFakeFire(), createEconomyModule()],
    ctx: { data, clock: new Clock(data.config.daynight.dayLength), rng: new Rng(1) },
  });
  game.start();
  return {
    game,
    economy: game.services.get('economy'),
    trap: game.services.get('trap'),
    bus: game.bus,
  };
}

/** 推进若干秒 */
function advance(game: Game, seconds: number, step = 0.1) {
  for (let t = 0; t < seconds - 1e-9; t += step) game.step(step);
}

describe('诡石账本', () => {
  it('开局诡石来自配置', () => {
    const { economy } = makeGame();
    expect(economy.get('guishi')).toBe(10);
    expect(economy.get('food')).toBe(0);
  });

  it('增加与扣除都会发出事件', () => {
    const { economy, bus } = makeGame();
    const events: { value: number; delta: number }[] = [];
    bus.on('resource.changed', (e) => {
      if (e.key === 'guishi') events.push({ value: e.value, delta: e.delta });
    });
    economy.add('guishi', 5);
    expect(economy.get('guishi')).toBe(15);
    expect(economy.spend('guishi', 7)).toBe(true);
    expect(economy.get('guishi')).toBe(8);
    expect(events).toEqual([
      { value: 15, delta: 5 },
      { value: 8, delta: -7 },
    ]);
  });

  it('余额不足时扣款失败且余额不变', () => {
    const { economy } = makeGame();
    expect(economy.canAfford('guishi', 11)).toBe(false);
    expect(economy.spend('guishi', 11)).toBe(false);
    expect(economy.get('guishi')).toBe(10);
  });

  it('非正数增减被忽略', () => {
    const { economy } = makeGame();
    economy.add('guishi', 0);
    economy.add('guishi', -5);
    expect(economy.spend('guishi', 0)).toBe(false);
    expect(economy.spend('guishi', -5)).toBe(false);
    expect(economy.get('guishi')).toBe(10);
  });

  it('击杀诡物自动入账', () => {
    const { economy, bus } = makeGame();
    bus.emit('monster.killed', {
      id: 'm1',
      kind: 'monkey_ghost',
      pos: OUTSIDE,
      guishi: 6,
    });
    expect(economy.get('guishi')).toBe(16);
  });
});

describe('捕兽夹：抛夹', () => {
  it('成功抛夹会扣诡石并发出事件', () => {
    const { trap, economy, bus } = makeGame();
    const thrown: string[] = [];
    bus.on('trap.thrown', (e) => thrown.push(e.id));
    expect(trap.state).toBe('idle');
    expect(trap.throwTrap(SAFE, OUTSIDE)).toBe(true);
    expect(trap.state).toBe('waiting');
    expect(economy.get('guishi')).toBe(7);
    expect(thrown).toHaveLength(1);
  });

  it('落点在光圈内则拒绝', () => {
    const { trap } = makeGame();
    expect(trap.throwTrap(SAFE, { x: 2, y: 0, z: 0 })).toBe(false);
    expect(trap.state).toBe('idle');
  });

  it('抛夹者在光圈外则拒绝', () => {
    const { trap } = makeGame();
    expect(trap.throwTrap({ x: 20, y: 0, z: 0 }, OUTSIDE)).toBe(false);
  });

  it('超出抛掷距离则拒绝', () => {
    const { trap } = makeGame();
    // 距离 30 米，超过上限 8 米
    expect(trap.throwTrap(SAFE, { x: 30, y: 0, z: 0 })).toBe(false);
  });

  it('诡石不够则拒绝且不扣款', () => {
    const { trap, economy } = makeGame();
    economy.spend('guishi', 9);
    expect(economy.get('guishi')).toBe(1);
    expect(trap.throwTrap(SAFE, OUTSIDE)).toBe(false);
    expect(economy.get('guishi')).toBe(1);
  });

  it('等待期间不能重复抛夹', () => {
    const { trap } = makeGame();
    expect(trap.throwTrap(SAFE, OUTSIDE)).toBe(true);
    expect(trap.throwTrap(SAFE, OUTSIDE)).toBe(false);
  });
});

describe('捕兽夹：咬钩与拉回', () => {
  it('咬钩后发出事件并进入 sprung', () => {
    const { game, trap, bus } = makeGame();
    const sprung: string[] = [];
    bus.on('trap.sprung', (e) => sprung.push(e.monsterKind));
    trap.throwTrap(SAFE, OUTSIDE);
    advance(game, 2.2);
    expect(trap.state).toBe('sprung');
    expect(sprung).toEqual(['monkey_ghost']);
  });

  it('没咬钩就拉回或补刀都无效', () => {
    const { game, trap } = makeGame();
    trap.throwTrap(SAFE, OUTSIDE);
    advance(game, 0.5);
    expect(trap.reel()).toBe(false);
    expect(trap.finish()).toBe(0);
  });

  it('拉回到位后才能补刀，并获得诡石', () => {
    const { game, trap, economy, bus } = makeGame();
    const reeled: Vec3[] = [];
    const cleared: number[] = [];
    bus.on('trap.reeled', (e) => reeled.push(e.pos));
    bus.on('trap.cleared', (e) => cleared.push(e.guishi));

    trap.throwTrap(SAFE, OUTSIDE);
    advance(game, 2.2);
    expect(trap.reel()).toBe(true);
    expect(trap.state).toBe('reeled');

    // 拉回需要 reelTime = 1 秒
    advance(game, 0.5);
    expect(trap.finish()).toBe(0);
    advance(game, 0.6);
    expect(reeled).toHaveLength(1);
    // 拉回终点就是抛夹者位置，在光圈内
    expect(reeled[0]?.x).toBeCloseTo(0, 5);

    const before = economy.get('guishi');
    expect(trap.finish()).toBe(4);
    expect(economy.get('guishi')).toBe(before + 4);
    expect(cleared).toEqual([4]);
    expect(trap.state).toBe('idle');
  });

  it('每次补刀消耗一点耐久，耗尽后夹子损坏', () => {
    const { game, trap, bus } = makeGame();
    const worn: string[] = [];
    bus.on('trap.expired', (e) => {
      if (e.reason === 'worn') worn.push(e.id);
    });

    expect(trap.durability).toBe(3);
    for (let i = 0; i < 3; i += 1) {
      trap.throwTrap(SAFE, OUTSIDE);
      advance(game, 2.2);
      trap.reel();
      advance(game, 1.1);
      expect(trap.finish()).toBe(4);
    }
    expect(trap.durability).toBe(0);
    expect(worn).toHaveLength(1);
    // 坏了就不能再抛
    expect(trap.throwTrap(SAFE, OUTSIDE)).toBe(false);
  });

  it('超时不咬钩则落空，耐久不减', () => {
    // 咬钩延迟比 maxWait 还长，必然等不到
    const data = makeData();
    data.config.economy.trap.minBiteDelay = 100;
    data.config.economy.trap.maxBiteDelay = 100;
    data.config.economy.trap.maxWait = 5;
    const game = new Game({
      modules: [createFakeFire(), createEconomyModule()],
      ctx: { data, clock: new Clock(data.config.daynight.dayLength), rng: new Rng(1) },
    });
    game.start();
    const trap = game.services.get('trap');

    const timeouts: string[] = [];
    game.bus.on('trap.expired', (e) => {
      if (e.reason === 'timeout') timeouts.push(e.id);
    });

    const durabilityBefore = trap.durability;
    expect(trap.throwTrap(SAFE, OUTSIDE)).toBe(true);
    advance(game, 5.2);
    expect(timeouts).toHaveLength(1);
    expect(trap.state).toBe('idle');
    // 落空不损耗耐久
    expect(trap.durability).toBe(durabilityBefore);
  });
});

describe('确定性', () => {
  it('相同种子下咬钩时间与诡石完全一致', () => {
    const run = () => {
      const { game, trap, economy } = makeGame();
      trap.throwTrap(SAFE, OUTSIDE);
      let steps = 0;
      while (trap.state === 'waiting' && steps < 1000) {
        game.step(0.1);
        steps += 1;
      }
      trap.reel();
      advance(game, 1.1);
      trap.finish();
      return `${steps}|${economy.get('guishi')}`;
    };
    expect(run()).toBe(run());
  });
});
