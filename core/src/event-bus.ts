import type { GameEvents, IEventBus } from '@game/contracts';

type Handler<T> = (payload: T) => void;

/**
 * 事件总线。模块之间唯一的通信方式。
 * 派发时对监听器列表做快照，监听器里增删监听器不会影响本次派发。
 */
export class EventBus implements IEventBus {
  private readonly handlers = new Map<keyof GameEvents, Set<Handler<never>>>();

  on<K extends keyof GameEvents>(type: K, handler: Handler<GameEvents[K]>): () => void {
    let set = this.handlers.get(type);
    if (!set) {
      set = new Set();
      this.handlers.set(type, set);
    }
    const stored = handler as Handler<never>;
    set.add(stored);
    return () => {
      set.delete(stored);
    };
  }

  emit<K extends keyof GameEvents>(type: K, payload: GameEvents[K]): void {
    const set = this.handlers.get(type);
    if (!set || set.size === 0) return;
    for (const handler of [...set]) {
      (handler as Handler<GameEvents[K]>)(payload);
    }
  }

  /** 当前注册了监听器的事件名，调试用 */
  eventNames(): (keyof GameEvents)[] {
    return [...this.handlers.keys()];
  }

  clear(): void {
    this.handlers.clear();
  }
}
