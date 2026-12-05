import type { IClock } from '@game/contracts';

/**
 * 游戏时钟。固定步长推进，和渲染帧率解耦。
 * 一天的长度来自数据层配置，改配置不需要改代码。
 */
export class Clock implements IClock {
  t = 0;
  day = 1;

  constructor(public readonly dayLength: number) {
    if (dayLength <= 0) throw new Error('dayLength 必须为正数');
  }

  advance(dt: number): void {
    this.t += dt;
    while (this.t >= this.dayLength) {
      this.t -= this.dayLength;
      this.day += 1;
    }
  }

  /** 当前进度 0~1 */
  get progress(): number {
    return this.t / this.dayLength;
  }
}
