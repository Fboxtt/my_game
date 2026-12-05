import { Clock, Game, Rng } from '@game/core';
import { loadData } from '@game/data';
import { createFireModule } from '@game/fire';
import { createDayNightModule } from '@game/daynight';
import { createEconomyModule } from '@game/economy';
import { createRenderer } from '@game/render';
import type { TrapState } from '@game/contracts';

const STEP = 0.1; // 固定步长：每秒 10 次逻辑推进
const MAX_CATCH_UP = 0.5;

const data = loadData();
const game = new Game({
  modules: [createDayNightModule(), createFireModule(), createEconomyModule()],
  ctx: {
    data,
    clock: new Clock(data.config.daynight.dayLength),
    rng: new Rng(20261206),
  },
});
game.start();

// 在地图上标记为 F 的格子放一座诡火
const map = data.map;
const rows = map.rows.length;
const cols = map.rows[0]?.length ?? 0;
const cell = map.cellSize;
const originX = -(cols * cell) / 2 + cell / 2;
const originZ = -(rows * cell) / 2 + cell / 2;

let fireId = '';
let fireFuel = 0;
let fireCapacity = 0;
let fireRadius = 0;

for (let r = 0; r < rows; r += 1) {
  for (let c = 0; c < cols; c += 1) {
    if (map.rows[r]?.[c] !== 'F') continue;
    fireId = `fire_${r}_${c}`;
    const pos = { x: originX + c * cell, y: map.legend.F?.height ?? 0, z: originZ + r * cell };
    game.world.add({ id: fireId, kind: 'fire', pos, data: {} });
    game.bus.emit('entity.added', { id: fireId, kind: 'fire', pos });
    game.bus.emit('building.placed', { id: fireId, defId: 'fire', pos, level: 1 });
  }
}

const canvas = document.getElementById('stage') as HTMLCanvasElement;
const renderer = createRenderer({ canvas, bus: game.bus, map, data });

// ---------- HUD ----------
const el = {
  day: document.getElementById('day')!,
  phase: document.getElementById('phase')!,
  fuel: document.getElementById('fuel')!,
  fuelbar: document.getElementById('fuelbar')!,
  radius: document.getElementById('radius')!,
  guishi: document.getElementById('guishi')!,
  trapState: document.getElementById('trapstate')!,
  trapDurability: document.getElementById('trapdurability')!,
  addfuel: document.getElementById('addfuel') as HTMLButtonElement,
  throwtrap: document.getElementById('throwtrap') as HTMLButtonElement,
  reel: document.getElementById('reel') as HTMLButtonElement,
  finish: document.getElementById('finish') as HTMLButtonElement,
  hint: document.getElementById('hint')!,
};

const PHASE_LABEL: Record<string, string> = { day: '白昼', dusk: '黄昏', night: '永夜' };
const TRAP_LABEL: Record<TrapState, string> = {
  idle: '空闲',
  waiting: '等待咬钩…',
  sprung: '绳动了！',
  reeled: '拉回中…',
};

const economy = game.services.get('economy');
const trap = game.services.get('trap');
const fireService = game.services.get('fire');

game.bus.on('fire.fuelChanged', (e) => {
  if (e.fireId !== fireId) return;
  fireFuel = e.fuel;
  fireCapacity = e.capacity;
});
game.bus.on('fire.radiusChanged', (e) => {
  if (e.fireId !== fireId) return;
  fireRadius = e.radius;
});

// 捕兽夹：抛夹者站在诡火旁，落点在光圈外
const firePos = game.world.get(fireId)?.pos ?? { x: 0, y: 0, z: 0 };
const throwOrigin = { x: firePos.x, y: firePos.y, z: firePos.z };
const throwTarget = { x: firePos.x + 7, y: firePos.y, z: firePos.z };

function setHint(text: string) {
  el.hint.textContent = text;
}

el.addfuel.addEventListener('click', () => {
  if (!economy.spend('guishi', 10)) {
    setHint('诡石不够，先用捕兽夹赚一点');
    return;
  }
  fireService.addFuel(fireId, 10);
  setHint('投入 10 诡石');
});

el.throwtrap.addEventListener('click', () => {
  if (!trap.throwTrap(throwOrigin, throwTarget)) {
    if (trap.durability <= 0) setHint('捕兽夹已损坏');
    else if (trap.state !== 'idle') setHint('夹子还在外面');
    else if (!economy.canAfford('guishi', data.config.economy.trap.cost)) setHint('诡石不够抛夹');
    else setHint('抛不出去');
    return;
  }
  setHint('夹子已抛出，等绳动');
});

el.reel.addEventListener('click', () => {
  if (trap.reel()) setHint('正在把诡物拖回光圈');
});

el.finish.addEventListener('click', () => {
  const got = trap.finish();
  if (got > 0) setHint(`补刀成功，刨出 ${got} 诡石`);
  else setHint('还没拖进光圈，补不了刀');
});

function updateHud() {
  el.day.textContent = String(game.clock.day);
  el.phase.textContent = PHASE_LABEL[game.currentPhase()] ?? game.currentPhase();
  el.fuel.textContent = `${fireFuel.toFixed(1)} / ${fireCapacity}`;
  el.fuelbar.style.width = fireCapacity > 0 ? `${(fireFuel / fireCapacity) * 100}%` : '0%';
  el.radius.textContent = `${fireRadius.toFixed(1)} 米`;
  el.guishi.textContent = String(economy.get('guishi'));
  el.trapState.textContent = TRAP_LABEL[trap.state];
  el.trapDurability.textContent = String(trap.durability);

  el.reel.disabled = trap.state !== 'sprung';
  el.finish.disabled = trap.state !== 'reeled';
  el.throwtrap.disabled = trap.state !== 'idle' || trap.durability <= 0;
}

// ---------- 主循环 ----------
let last = performance.now();
let acc = 0;

function frame(now: number) {
  const real = Math.min(MAX_CATCH_UP, (now - last) / 1000);
  last = now;
  acc += real;
  while (acc >= STEP) {
    game.step(STEP);
    acc -= STEP;
  }
  renderer.render();
  updateHud();
  requestAnimationFrame(frame);
}

function resize() {
  renderer.resize(window.innerWidth, window.innerHeight);
}
window.addEventListener('resize', resize);
resize();
requestAnimationFrame(frame);
