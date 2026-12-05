import { describe, expect, it } from 'vitest';
import { Clock, Game, Rng } from '@game/core';
import type { IDataAccess } from '@game/contracts';
import { createDayNightModule } from '../src';

function makeGame(dayLength = 100) {
  const data: IDataAccess = {
    buildings: {},
    monsters: {},
    items: {},
    map: {
      id: 't',
      name: 't',
      cellSize: 1,
      legend: { '.': { tile: 'w', assetId: 'tile_wasteland', height: 0, walkable: true } },
      rows: ['.'],
    },
    config: {
      daynight: { dayLength, duskStart: 0.5, nightStart: 0.6, dawnStart: 0.95 },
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
  const game = new Game({
    modules: [createDayNightModule()],
    ctx: { data, clock: new Clock(dayLength), rng: new Rng(1) },
  });
  game.start();
  return game;
}

describe('昼夜切换', () => {
  it('按配置分界点依次切换', () => {
    const game = makeGame(100);
    const phases: string[] = [];
    game.bus.on('time.phaseChanged', (e) => phases.push(e.phase));

    for (let i = 0; i < 100; i += 1) game.step(1);

    expect(phases[0]).toBe('day');
    expect(phases).toContain('dusk');
    expect(phases).toContain('night');
    const duskIdx = phases.indexOf('dusk');
    const nightIdx = phases.indexOf('night');
    expect(duskIdx).toBeLessThan(nightIdx);
  });

  it('同一时段不重复发事件', () => {
    const game = makeGame(100);
    let count = 0;
    game.bus.on('time.phaseChanged', () => (count += 1));
    for (let i = 0; i < 40; i += 1) game.step(1);
    expect(count).toBe(1);
  });

  it('跨天时天数递增', () => {
    const game = makeGame(10);
    for (let i = 0; i < 25; i += 1) game.step(1);
    expect(game.clock.day).toBe(3);
  });
});
