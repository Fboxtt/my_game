import type {
  GameEvents,
  GameModule,
  IServiceRegistry,
  ModuleContext,
  ServiceMap,
} from '@game/contracts';
import { EventBus } from './event-bus';
import { World } from './world';
import { Clock } from './clock';
import { Rng } from './rng';

class ServiceRegistry implements IServiceRegistry {
  private readonly services = new Map<keyof ServiceMap, unknown>();

  register<K extends keyof ServiceMap>(key: K, impl: ServiceMap[K]): void {
    if (this.services.has(key)) {
      throw new Error(`服务重复注册：${String(key)}`);
    }
    this.services.set(key, impl);
  }

  get<K extends keyof ServiceMap>(key: K): ServiceMap[K] {
    const impl = this.services.get(key);
    if (!impl) {
      throw new Error(`服务未注册：${String(key)}（只能在 tick 或事件回调里取用）`);
    }
    return impl as ServiceMap[K];
  }

  has(key: keyof ServiceMap): boolean {
    return this.services.has(key);
  }
}

export interface GameOptions {
  modules: GameModule[];
  ctx: Omit<ModuleContext, 'bus' | 'world' | 'clock' | 'rng' | 'services'> & {
    clock: Clock;
    rng: Rng;
  };
}

/**
 * 游戏主体：组装事件总线、世界、时钟、随机数，初始化并驱动所有模块。
 * 渲染层只读这里的状态，不参与逻辑。
 */
export class Game {
  readonly bus = new EventBus();
  readonly world = new World();
  readonly clock: Clock;
  readonly rng: Rng;
  readonly services = new ServiceRegistry();
  private readonly modules: GameModule[];
  private readonly ctx: ModuleContext;
  private started = false;

  constructor(options: GameOptions) {
    this.modules = options.modules;
    this.clock = options.ctx.clock;
    this.rng = options.ctx.rng;
    this.ctx = {
      bus: this.bus,
      world: this.world,
      clock: this.clock,
      rng: this.rng,
      services: this.services,
      data: options.ctx.data,
    };
  }

  /** 初始化所有模块。模块在 init 里注册服务、订阅事件。 */
  start(): void {
    if (this.started) throw new Error('Game 已经启动');
    this.started = true;
    for (const module of this.modules) {
      module.init(this.ctx);
    }
  }

  /** 推进一步逻辑。dt 固定，调用方保证一致。 */
  step(dt: number): void {
    if (!this.started) throw new Error('Game 尚未启动');
    this.clock.advance(dt);
    this.bus.emit('time.tick', {
      day: this.clock.day,
      t: this.clock.t,
      phase: this.currentPhase(),
    });
    for (const module of this.modules) {
      module.tick(dt);
    }
  }

  /**
   * 当前昼夜阶段。阶段判定规则来自数据层配置，
   * 放在 core 是为了让所有模块读到同一个值。
   */
  currentPhase(): GameEvents['time.tick']['phase'] {
    const cfg = this.ctx.data.config.daynight;
    const p = this.clock.progress;
    if (p < cfg.duskStart) return 'day';
    if (p < cfg.nightStart) return 'dusk';
    if (p < cfg.dawnStart) return 'night';
    return 'day';
  }

  dispose(): void {
    for (const module of this.modules) {
      module.dispose?.();
    }
    this.bus.clear();
    this.world.clear();
    this.started = false;
  }
}
