import type {
  BuildingDef,
  EntityId,
  GameModule,
  IFireService,
  ModuleContext,
  Vec3,
} from '@game/contracts';

interface FireState {
  id: EntityId;
  level: number;
  fuel: number;
  capacity: number;
  radius: number;
  burnPerSec: number;
  pos: Vec3;
}

const FIRE_DEF_ID = 'fire';

function statOf(def: BuildingDef, level: number, key: string): number {
  const entry = def.levels.find((l) => l.level === level);
  if (!entry) throw new Error(`建筑 ${def.id} 缺少等级 ${level}`);
  const value = entry.stats[key];
  if (typeof value !== 'number') {
    throw new Error(`建筑 ${def.id} 等级 ${level} 缺少 stats.${key}`);
  }
  return value;
}

function distSq(a: Vec3, b: Vec3): number {
  const dx = a.x - b.x;
  const dy = a.y - b.y;
  const dz = a.z - b.z;
  return dx * dx + dy * dy + dz * dz;
}

/**
 * 诡火模块。
 *
 * 安全圈是三维球形：高度也算距离，所以站在城墙顶上离诡火更远，
 * 这正是「高打低」这类高度玩法的判定基础。
 */
export function createFireModule(): GameModule {
  let ctx: ModuleContext;
  const fires = new Map<EntityId, FireState>();
  let fireDef: BuildingDef;

  const service: IFireService = {
    isSafe(pos) {
      for (const fire of fires.values()) {
        if (distSq(fire.pos, pos) <= fire.radius * fire.radius) return true;
      }
      return false;
    },
    addFuel(fireId, amount) {
      const fire = fires.get(fireId);
      if (!fire || amount <= 0) return;
      const before = fire.fuel;
      fire.fuel = Math.min(fire.capacity, fire.fuel + amount);
      if (fire.fuel !== before) {
        ctx.bus.emit('fire.fuelChanged', {
          fireId,
          fuel: fire.fuel,
          capacity: fire.capacity,
        });
      }
    },
    radiusOf(fireId) {
      return fires.get(fireId)?.radius ?? 0;
    },
  };

  function applyLevel(fire: FireState, level: number): void {
    fire.level = level;
    fire.capacity = statOf(fireDef, level, 'capacity');
    fire.burnPerSec = statOf(fireDef, level, 'burnPerSec');
    const radius = statOf(fireDef, level, 'radius');
    const radiusChanged = radius !== fire.radius;
    fire.radius = radius;
    if (radiusChanged) {
      ctx.bus.emit('fire.radiusChanged', { fireId: fire.id, radius });
    }
  }

  return {
    name: 'fire',

    init(context) {
      ctx = context;
      const def = ctx.data.buildings[FIRE_DEF_ID];
      if (!def) throw new Error('数据层缺少建筑定义：fire');
      fireDef = def;

      ctx.services.register('fire', service);

      ctx.bus.on('building.placed', (e) => {
        if (e.defId !== FIRE_DEF_ID) return;
        const fire: FireState = {
          id: e.id,
          level: e.level,
          fuel: 0,
          capacity: 0,
          radius: 0,
          burnPerSec: 0,
          pos: e.pos,
        };
        applyLevel(fire, e.level);
        // 新建的诡火按容量的三成起步，避免一落地就熄灭
        fire.fuel = fire.capacity * 0.3;
        fires.set(fire.id, fire);
        ctx.bus.emit('fire.fuelChanged', {
          fireId: fire.id,
          fuel: fire.fuel,
          capacity: fire.capacity,
        });
      });

      ctx.bus.on('building.upgraded', (e) => {
        if (e.defId !== FIRE_DEF_ID) return;
        const fire = fires.get(e.id);
        if (!fire) return;
        applyLevel(fire, e.level);
        ctx.bus.emit('fire.fuelChanged', {
          fireId: fire.id,
          fuel: fire.fuel,
          capacity: fire.capacity,
        });
      });

      ctx.bus.on('building.destroyed', (e) => {
        if (e.defId !== FIRE_DEF_ID) return;
        const fire = fires.get(e.id);
        if (!fire) return;
        fires.delete(e.id);
        ctx.bus.emit('fire.radiusChanged', { fireId: e.id, radius: 0 });
      });
    },

    tick(dt) {
      for (const fire of [...fires.values()]) {
        if (fire.burnPerSec <= 0) continue;
        const before = fire.fuel;
        fire.fuel = Math.max(0, fire.fuel - fire.burnPerSec * dt);
        if (fire.fuel === before) continue;

        if (fire.fuel <= 0) {
          fires.delete(fire.id);
          ctx.bus.emit('fire.fuelChanged', {
            fireId: fire.id,
            fuel: 0,
            capacity: fire.capacity,
          });
          ctx.bus.emit('fire.radiusChanged', { fireId: fire.id, radius: 0 });
          ctx.bus.emit('fire.extinguished', { fireId: fire.id, pos: fire.pos });
          continue;
        }

        ctx.bus.emit('fire.fuelChanged', {
          fireId: fire.id,
          fuel: fire.fuel,
          capacity: fire.capacity,
        });
      }
    },
  };
}
