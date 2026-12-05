import type { IRng } from '@game/contracts';

/**
 * mulberry32 伪随机数。同一个种子产生完全相同的序列，
 * 所以测试和数值模拟可复现——这是 AI 自己验证改动的前提。
 */
export class Rng implements IRng {
  private state: number;

  constructor(seed = 1) {
    this.state = seed >>> 0 || 1;
  }

  next(): number {
    this.state = (this.state + 0x6d2b79f5) >>> 0;
    let t = this.state;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  }

  range(min: number, max: number): number {
    return min + (max - min) * this.next();
  }

  /** 闭区间整数 */
  int(min: number, max: number): number {
    return Math.floor(this.range(min, max + 1));
  }

  pick<T>(items: readonly T[]): T {
    if (items.length === 0) throw new Error('pick 的数组不能为空');
    const item = items[Math.floor(this.next() * items.length)];
    if (item === undefined) throw new Error('pick 取到了空值');
    return item;
  }
}
