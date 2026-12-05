import * as THREE from 'three';
import type {
  EntityId,
  GameEvents,
  IDataAccess,
  IEventBus,
  Style,
  Vec3,
} from '@game/contracts';
import { getAsset, style as defaultStyle } from '@game/assets';
import { createProxy } from './proxy';
import { buildTerrain, createCameraRig, createLighting, mapCenter, type CameraRig, type Lighting } from './scene';

export interface RendererOptions {
  canvas: HTMLCanvasElement;
  bus: IEventBus;
  /** 地图数据，用于生成地形 */
  map: Parameters<typeof buildTerrain>[0];
  /** 数据层：按 defId / 种类查资产 ID，渲染层不自己猜命名规则 */
  data: IDataAccess;
  style?: Style;
}

export interface Renderer {
  render(): void;
  resize(width: number, height: number): void;
  /** 当前相机，便于调试 */
  readonly rig: CameraRig;
  dispose(): void;
}

/**
 * 渲染层入口。
 *
 * 规则：只订阅事件、只读世界状态，绝不写回游戏数据。
 * 所以换掉整个渲染实现，玩法逻辑一行都不用改。
 */
export function createRenderer(options: RendererOptions): Renderer {
  const style = options.style ?? defaultStyle;
  const renderer = new THREE.WebGLRenderer({ canvas: options.canvas, antialias: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.1;

  const scene = new THREE.Scene();
  const rig = createCameraRig(style, options.canvas.clientWidth || 1280, options.canvas.clientHeight || 720);
  const lighting: Lighting = createLighting(scene, style);

  const terrain = buildTerrain(options.map, (assetId) => {
    const spec = getAsset(assetId).spec;
    return { size: spec.size as number[], color: spec.color };
  });
  scene.add(terrain);

  const center = mapCenter(options.map);
  rig.lookAt(center);

  // 实体 ID → 场景对象
  const objects = new Map<EntityId, THREE.Object3D>();
  // 诡火 ID → 光源与光环
  const fires = new Map<EntityId, { light: THREE.PointLight; ring: THREE.Mesh; radius: number }>();

  function spawnBuilding(id: EntityId, defId: string, pos: Vec3) {
    const assetId = options.data.buildings[defId]?.assetId ?? `building_${defId}`;
    const obj = createProxy(getAsset(assetId).spec);
    obj.position.set(pos.x, pos.y, pos.z);
    scene.add(obj);
    objects.set(id, obj);

    if (defId === 'fire') {
      const light = new THREE.PointLight('#ffb347', 60, 12, 1.6);
      light.position.set(pos.x, pos.y + 1.6, pos.z);
      light.castShadow = true;
      light.shadow.mapSize.set(1024, 1024);
      scene.add(light);

      const ring = new THREE.Mesh(
        new THREE.RingGeometry(0.97, 1, 96),
        new THREE.MeshBasicMaterial({
          color: '#ffcf70',
          transparent: true,
          opacity: 0.55,
          side: THREE.DoubleSide,
          depthWrite: false,
        })
      );
      ring.rotation.x = -Math.PI / 2;
      ring.position.set(pos.x, pos.y + 0.06, pos.z);
      scene.add(ring);

      fires.set(id, { light, ring, radius: 0 });
    }
  }

  function removeObject(id: EntityId) {
    const obj = objects.get(id);
    if (obj) {
      scene.remove(obj);
      objects.delete(id);
    }
    const fire = fires.get(id);
    if (fire) {
      scene.remove(fire.light);
      scene.remove(fire.ring);
      fires.delete(id);
    }
  }

  const unsubs: Array<() => void> = [];
  const on = <K extends keyof GameEvents>(type: K, handler: (p: GameEvents[K]) => void) => {
    unsubs.push(options.bus.on(type, handler));
  };

  on('building.placed', (e) => spawnBuilding(e.id, e.defId, e.pos));
  on('building.destroyed', (e) => removeObject(e.id));

  on('fire.radiusChanged', (e) => {
    const fire = fires.get(e.fireId);
    if (!fire) return;
    fire.radius = e.radius;
    fire.ring.scale.setScalar(Math.max(0.001, e.radius));
    fire.ring.visible = e.radius > 0;
    fire.light.distance = Math.max(0.1, e.radius * 2.4);
    fire.light.intensity = e.radius > 0 ? 60 : 0;
  });

  on('fire.fuelChanged', (e) => {
    const fire = fires.get(e.fireId);
    if (!fire) return;
    // 燃料越少光越暗，视觉上直接读得出危机
    const ratio = e.capacity > 0 ? e.fuel / e.capacity : 0;
    fire.light.intensity = fire.radius > 0 ? 20 + 60 * ratio : 0;
  });

  on('fire.extinguished', (e) => {
    const fire = fires.get(e.fireId);
    if (fire) {
      fire.light.intensity = 0;
      fire.ring.visible = false;
    }
    removeObject(e.fireId);
  });

  on('monster.spawned', (e) => {
    const assetId = options.data.monsters[e.kind]?.assetId ?? `monster_${e.kind}`;
    const spec = getAsset(assetId).spec;
    const obj = createProxy(spec);
    obj.position.set(e.pos.x, e.pos.y, e.pos.z);
    scene.add(obj);
    objects.set(e.id, obj);
  });
  on('monster.killed', (e) => removeObject(e.id));

  on('time.phaseChanged', (e) => lighting.setPhase(e.phase, 1));

  let lastPhase: GameEvents['time.tick']['phase'] | null = null;
  on('time.tick', (e) => {
    if (e.phase !== lastPhase) {
      lastPhase = e.phase;
      lighting.setPhase(e.phase, 1);
    }
  });

  return {
    rig,
    render() {
      renderer.render(scene, rig.camera);
    },
    resize(width: number, height: number) {
      renderer.setSize(width, height, false);
      rig.resize(width, height);
    },
    dispose() {
      for (const unsub of unsubs) unsub();
      renderer.dispose();
    },
  };
}

export { createProxy } from './proxy';
export { createCameraRig, createLighting, buildTerrain } from './scene';
