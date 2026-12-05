import type { DayPhase, GameModule, ModuleContext } from '@game/contracts';

/**
 * 昼夜模块。
 *
 * 只做一件事：观察 core 发出的 time.tick，判断时段是否变化，变化了就广播。
 * 时段判定规则来自数据层，改节奏不需要改代码。
 */
export function createDayNightModule(): GameModule {
  let ctx: ModuleContext;
  let current: DayPhase | null = null;

  function phaseAt(progress: number): DayPhase {
    const cfg = ctx.data.config.daynight;
    if (progress < cfg.duskStart) return 'day';
    if (progress < cfg.nightStart) return 'dusk';
    if (progress < cfg.dawnStart) return 'night';
    return 'day';
  }

  return {
    name: 'daynight',

    init(context) {
      ctx = context;
      ctx.bus.on('time.tick', (e) => {
        const progress = e.t / ctx.data.config.daynight.dayLength;
        const next = phaseAt(progress);
        if (next === current) return;
        current = next;
        ctx.bus.emit('time.phaseChanged', { phase: next, day: e.day });
      });
    },

    tick() {
      // 全部工作在 time.tick 的回调里完成
    },
  };
}
