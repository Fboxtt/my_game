import { Clock, Game, Rng } from '@game/core';
import { loadData } from '@game/data';
import { createFireModule } from '@game/fire';
import { createDayNightModule } from '@game/daynight';
import { createRenderer } from '@game/render';

const STEP = 0.1; // 固定步长：每秒 10 次逻辑推进
const MAX_CATCH_UP = 0.5;

const data = loadData();
const game = new Game({
  modules: [createDayNightModule(), createFireModule()],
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
  addfuel: document.getElementById('addfuel') as HTMLButtonElement,
};

const PHASE_LABEL: Record<string, string> = { day: '白昼', dusk: '黄昏', night: '永夜' };

game.bus.on('fire.fuelChanged', (e) => {
  if (e.fireId !== fireId) return;
  fireFuel = e.fuel;
  fireCapacity = e.capacity;
});
game.bus.on('fire.radiusChanged', (e) => {
  if (e.fireId !== fireId) return;
  fireRadius = e.radius;
});

el.addfuel.addEventListener('click', () => {
  game.services.get('fire').addFuel(fireId, 10);
});

function updateHud() {
  el.day.textContent = String(game.clock.day);
  el.phase.textContent = PHASE_LABEL[game.currentPhase()] ?? game.currentPhase();
  el.fuel.textContent = `${fireFuel.toFixed(1)} / ${fireCapacity}`;
  el.fuelbar.style.width = fireCapacity > 0 ? `${(fireFuel / fireCapacity) * 100}%` : '0%';
  el.radius.textContent = `${fireRadius.toFixed(1)} 米`;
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
