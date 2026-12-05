import type {
  EconomyConfig,
  GameModule,
  IEconomyService,
  ITrapService,
  ModuleContext,
  ResourceKey,
  TrapState,
  Vec3,
} from '@game/contracts';

function dist(a: Vec3, b: Vec3): number {
  const dx = a.x - b.x;
  const dy = a.y - b.y;
  const dz = a.z - b.z;
  return Math.sqrt(dx * dx + dy * dy + dz * dz);
}

/** 在 a 与 b 之间按 t（0~1）插值。 */
function lerpPos(a: Vec3, b: Vec3, t: number): Vec3 {
  return {
    x: a.x + (b.x - a.x) * t,
    y: a.y + (b.y - a.y) * t,
    z: a.z + (b.z - a.z) * t,
  };
}

/**
 * 经济模块。
 *
 * 两件事：
 * 1. 资源账本——诡石的唯一入口。别的模块通过 `economy` 服务读写，
 *    每次变化都发 `resource.changed`。
 * 2. 捕兽夹——原著里最有画面感的操作链：抛夹 → 等绳动 → 拉回光圈 → 补刀 → 刨尸。
 *    状态机单向推进，每一步都发事件，UI 与渲染层据此表现。
 *
 * 捕兽夹是诡石的主要来源：诡火燃料要靠它赚，所以这条链直接决定生存压力。
 *
 * 状态机：
 *   idle ──throwTrap──▶ waiting ──咬钩──▶ sprung ──reel──▶ reeled ──finish──▶ idle
 *                          └──超时落空──────────────────────────▶ idle
 */
export function createEconomyModule(): GameModule {
  let ctx: ModuleContext;
  let cfg: EconomyConfig;

  const ledger = new Map<ResourceKey, number>();

  // ---------- 捕兽夹运行时状态 ----------
  let trapState: TrapState = 'idle';
  let trapId = '';
  let durability = 0;
  let origin: Vec3 = { x: 0, y: 0, z: 0 };
  let target: Vec3 = { x: 0, y: 0, z: 0 };
  /** 夹子当前位置：抛出后是落点，拉回过程中逐渐移向 origin */
  let trapPos: Vec3 = { x: 0, y: 0, z: 0 };
  let caughtKind = '';
  /** 距离咬钩还要多久 */
  let biteTimer = 0;
  /** 距离落空还有多久 */
  let waitTimer = 0;
  /** 拉回进度 0~1，到 1 表示已拖进光圈、可以补刀 */
  let reelProgress = 0;
  let trapSeq = 0;

  // ---------- 账本 ----------
  function emitChange(key: ResourceKey, before: number, after: number): void {
    if (before === after) return;
    ctx.bus.emit('resource.changed', { key, value: after, delta: after - before });
  }

  const economy: IEconomyService = {
    get(key) {
      return ledger.get(key) ?? 0;
    },
    add(key, amount) {
      if (!(amount > 0)) return;
      const before = ledger.get(key) ?? 0;
      const after = before + amount;
      ledger.set(key, after);
      emitChange(key, before, after);
    },
    spend(key, amount) {
      if (!(amount > 0)) return false;
      const before = ledger.get(key) ?? 0;
      if (before < amount) return false;
      const after = before - amount;
      ledger.set(key, after);
      emitChange(key, before, after);
      return true;
    },
    canAfford(key, amount) {
      return (ledger.get(key) ?? 0) >= amount;
    },
  };

  // ---------- 捕兽夹 ----------
  function resetTrap(): void {
    trapState = 'idle';
    caughtKind = '';
    biteTimer = 0;
    waitTimer = 0;
    reelProgress = 0;
  }

  const trap: ITrapService = {
    get state() {
      return trapState;
    },
    get durability() {
      return durability;
    },

    throwTrap(from, to) {
      if (trapState !== 'idle') return false;
      if (durability <= 0) return false;

      const d = dist(from, to);
      if (d < cfg.trap.minThrowDistance || d > cfg.trap.maxThrowDistance) return false;

      const fire = ctx.services.get('fire');
      // 抛夹者必须站在光圈内，落点必须在光圈外——往圈里抛没有意义
      if (!fire.isSafe(from)) return false;
      if (fire.isSafe(to)) return false;

      if (!economy.spend('guishi', cfg.trap.cost)) return false;

      trapSeq += 1;
      trapId = `trap_${trapSeq}`;
      origin = from;
      target = to;
      trapPos = to;
      trapState = 'waiting';
      biteTimer = ctx.rng.range(cfg.trap.minBiteDelay, cfg.trap.maxBiteDelay);
      waitTimer = cfg.trap.maxWait;
      caughtKind = '';

      ctx.bus.emit('trap.thrown', { id: trapId, origin: from, target: to });
      return true;
    },

    reel() {
      if (trapState !== 'sprung') return false;
      trapState = 'reeled';
      reelProgress = 0;
      return true;
    },

    finish() {
      if (trapState !== 'reeled') return 0;
      // 还没拖进光圈
      if (reelProgress < 1) return 0;
      // 诡物怕光：圈外补刀太危险
      if (!ctx.services.get('fire').isSafe(trapPos)) return 0;

      const def = ctx.data.monsters[caughtKind];
      const guishi = def?.guishi ?? 0;
      const clearedPos = trapPos;

      resetTrap();
      durability -= 1;

      ctx.bus.emit('trap.cleared', {
        id: trapId,
        pos: clearedPos,
        monsterKind: caughtKind,
        guishi,
      });
      economy.add('guishi', guishi);

      if (durability <= 0) {
        ctx.bus.emit('trap.expired', { id: trapId, pos: clearedPos, reason: 'worn' });
      }
      return guishi;
    },
  };

  return {
    name: 'economy',

    init(context) {
      ctx = context;
      cfg = ctx.data.config.economy;

      ledger.set('guishi', cfg.startGuishi);
      ledger.set('food', 0);
      ledger.set('water', 0);
      durability = cfg.trap.durability;

      ctx.services.register('economy', economy);
      ctx.services.register('trap', trap);

      // 击杀入账：谁杀的都一样，账本只认事件
      ctx.bus.on('monster.killed', (e) => {
        economy.add('guishi', e.guishi);
      });
    },

    tick(dt) {
      if (trapState === 'waiting') {
        biteTimer -= dt;
        waitTimer -= dt;

        if (biteTimer <= 0) {
          // 咬钩（绳动了）：随机挑一种可捕获的诡物
          caughtKind = ctx.rng.pick(cfg.trappable);
          trapState = 'sprung';
          ctx.bus.emit('trap.sprung', { id: trapId, pos: trapPos, monsterKind: caughtKind });
          return;
        }

        if (waitTimer <= 0) {
          // 落空：夹子还在，耐久不减
          const expiredPos = trapPos;
          resetTrap();
          ctx.bus.emit('trap.expired', { id: trapId, pos: expiredPos, reason: 'timeout' });
        }
        return;
      }

      if (trapState === 'reeled' && reelProgress < 1) {
        // 拉回：从落点拖向抛夹者位置
        reelProgress = Math.min(1, reelProgress + dt / cfg.trap.reelTime);
        trapPos = lerpPos(target, origin, reelProgress);
        if (reelProgress >= 1) {
          ctx.bus.emit('trap.reeled', { id: trapId, pos: trapPos, monsterKind: caughtKind });
        }
      }
    },
  };
}
