import * as THREE from 'three';
import type { DayPhase, GameMap, Style, Vec3 } from '@game/contracts';

export interface CameraRig {
  camera: THREE.OrthographicCamera | THREE.PerspectiveCamera;
  /** 让相机看向某个世界坐标 */
  lookAt(target: Vec3): void;
  resize(width: number, height: number): void;
}

/**
 * 固定相机。俯角、偏航、距离全部来自 style.json——
 * 「2.5D」在这里定义：相机角度固定，但世界是真 3D。
 */
export function createCameraRig(style: Style, width: number, height: number): CameraRig {
  const { pitchDeg, yawDeg, distance, ortho, fov } = style.camera;
  const pitch = THREE.MathUtils.degToRad(pitchDeg);
  const yaw = THREE.MathUtils.degToRad(yawDeg);

  let camera: THREE.OrthographicCamera | THREE.PerspectiveCamera;
  const aspect = width / Math.max(1, height);
  const halfH = distance * 0.5;

  if (ortho) {
    camera = new THREE.OrthographicCamera(-halfH * aspect, halfH * aspect, halfH, -halfH, 0.1, 500);
  } else {
    camera = new THREE.PerspectiveCamera(fov ?? 35, aspect, 0.1, 500);
  }

  const offset = new THREE.Vector3(
    Math.sin(yaw) * Math.cos(pitch) * distance,
    Math.sin(pitch) * distance,
    Math.cos(yaw) * Math.cos(pitch) * distance
  );

  return {
    camera,
    lookAt(target: Vec3) {
      camera.position.set(target.x + offset.x, target.y + offset.y, target.z + offset.z);
      camera.lookAt(target.x, target.y, target.z);
    },
    resize(w: number, h: number) {
      const a = w / Math.max(1, h);
      if (camera instanceof THREE.OrthographicCamera) {
        camera.left = -halfH * a;
        camera.right = halfH * a;
        camera.top = halfH;
        camera.bottom = -halfH;
      } else {
        camera.aspect = a;
      }
      camera.updateProjectionMatrix();
    },
  };
}

export interface Lighting {
  sun: THREE.DirectionalLight;
  ambient: THREE.AmbientLight;
  scene: THREE.Scene;
  setPhase(phase: DayPhase, blend: number): void;
}

/**
 * 日月环境光。phase 决定目标亮度，blend（0~1）用于平滑过渡，
 * 避免昼夜切换时画面跳变。
 */
export function createLighting(scene: THREE.Scene, style: Style): Lighting {
  const sun = new THREE.DirectionalLight(style.lighting.sunColor, style.lighting.sunIntensity);
  sun.position.set(30, 60, 20);
  sun.castShadow = true;
  sun.shadow.mapSize.set(2048, 2048);
  sun.shadow.camera.near = 1;
  sun.shadow.camera.far = 200;
  const d = 60;
  sun.shadow.camera.left = -d;
  sun.shadow.camera.right = d;
  sun.shadow.camera.top = d;
  sun.shadow.camera.bottom = -d;
  scene.add(sun);

  const ambient = new THREE.AmbientLight('#ffffff', style.lighting.ambientDay);
  scene.add(ambient);

  const dayFog = new THREE.Color(style.lighting.fogColorDay);
  const nightFog = new THREE.Color(style.lighting.fogColorNight);
  scene.fog = new THREE.FogExp2(dayFog.getHex(), style.lighting.fogDensity);
  scene.background = dayFog.clone();

  let from = { ambient: style.lighting.ambientDay, sun: style.lighting.sunIntensity };
  let to = { ambient: style.lighting.ambientDay, sun: style.lighting.sunIntensity };
  let progress = 1;

  return {
    sun,
    ambient,
    scene,
    setPhase(phase: DayPhase, blend: number) {
      const target =
        phase === 'day'
          ? { ambient: style.lighting.ambientDay, sun: style.lighting.sunIntensity }
          : phase === 'dusk'
            ? {
                ambient: (style.lighting.ambientDay + style.lighting.ambientNight) / 2,
                sun: style.lighting.sunIntensity * 0.45,
              }
            : { ambient: style.lighting.ambientNight, sun: 0.02 };

      if (target.ambient !== to.ambient || target.sun !== to.sun) {
        from = { ambient: ambient.intensity, sun: sun.intensity };
        to = target;
        progress = 0;
      }
      progress = Math.min(1, progress + blend);
      const k = progress;
      ambient.intensity = from.ambient + (to.ambient - from.ambient) * k;
      sun.intensity = from.sun + (to.sun - from.sun) * k;
      const nightAmount = 1 - (ambient.intensity - style.lighting.ambientNight) /
        Math.max(0.0001, style.lighting.ambientDay - style.lighting.ambientNight);
      const fog = dayFog.clone().lerp(nightFog, THREE.MathUtils.clamp(nightAmount, 0, 1));
      (scene.fog as THREE.FogExp2).color.copy(fog);
      (scene.background as THREE.Color).copy(fog);
    },
  };
}

/** 按地图字符画生成地形。使用 InstancedMesh，一次绘制调用。 */
export function buildTerrain(map: GameMap, getSpec: (assetId: string) => { size: number[]; color: string }) {
  const group = new THREE.Group();
  const rows = map.rows.length;
  const cols = map.rows[0]?.length ?? 0;
  const offsetX = -(cols * map.cellSize) / 2 + map.cellSize / 2;
  const offsetZ = -(rows * map.cellSize) / 2 + map.cellSize / 2;

  const buckets = new Map<string, { positions: Vec3[]; color: string; size: number[] }>();

  for (let r = 0; r < rows; r += 1) {
    const row = map.rows[r];
    if (!row) continue;
    for (let c = 0; c < cols; c += 1) {
      const ch = row[c];
      if (ch === undefined) continue;
      const legend = map.legend[ch];
      if (!legend) continue;
      const spec = getSpec(legend.assetId);
      let bucket = buckets.get(legend.assetId);
      if (!bucket) {
        bucket = { positions: [], color: spec.color, size: spec.size };
        buckets.set(legend.assetId, bucket);
      }
      bucket.positions.push({
        x: offsetX + c * map.cellSize,
        y: legend.height,
        z: offsetZ + r * map.cellSize,
      });
    }
  }

  for (const [assetId, bucket] of buckets) {
    const [sx = 1, sy = 1, sz = 1] = bucket.size;
    const geo = new THREE.BoxGeometry(sx, sy, sz);
    const mat = new THREE.MeshStandardMaterial({ color: bucket.color, roughness: 0.95 });
    const inst = new THREE.InstancedMesh(geo, mat, bucket.positions.length);
    const dummy = new THREE.Object3D();
    bucket.positions.forEach((p, i) => {
      dummy.position.set(p.x, p.y + sy / 2 - 0.1, p.z);
      dummy.updateMatrix();
      inst.setMatrixAt(i, dummy.matrix);
    });
    inst.instanceMatrix.needsUpdate = true;
    inst.receiveShadow = true;
    inst.castShadow = sy > 1;
    inst.name = `terrain:${assetId}`;
    group.add(inst);
  }

  return group;
}

/** 地图中心点，相机默认看向这里。 */
export function mapCenter(map: GameMap): Vec3 {
  return {
    x: 0,
    y: 0,
    z: 0,
  };
}
