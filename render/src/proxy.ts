import * as THREE from 'three';
import type { AssetSpec } from '@game/contracts';

/**
 * 按资产规格生成占位体。真实模型到位后，这套逻辑只在模型缺失时兜底。
 * 尺寸、锚点、朝向全部来自 manifest，代码里不写死任何美术参数。
 */
export function createProxy(spec: AssetSpec): THREE.Object3D {
  const [sx, sy, sz] = spec.size;
  let mesh: THREE.Mesh;

  switch (spec.proxy) {
    case 'cylinder':
      mesh = new THREE.Mesh(
        new THREE.CylinderGeometry(sx / 2, sx / 2, sy, 20),
        new THREE.MeshStandardMaterial({ color: spec.color, roughness: 0.9 })
      );
      break;
    case 'capsule':
      mesh = new THREE.Mesh(
        new THREE.CapsuleGeometry(sx / 2, Math.max(0.01, sy - sx), 6, 14),
        new THREE.MeshStandardMaterial({ color: spec.color, roughness: 0.8 })
      );
      break;
    case 'cone':
      mesh = new THREE.Mesh(
        new THREE.ConeGeometry(sx / 2, sy, 16),
        new THREE.MeshStandardMaterial({
          color: spec.color,
          emissive: spec.color,
          emissiveIntensity: 1.4,
          roughness: 0.6,
        })
      );
      break;
    case 'sphere':
      mesh = new THREE.Mesh(
        new THREE.SphereGeometry(sx / 2, 16, 12),
        new THREE.MeshStandardMaterial({ color: spec.color, roughness: 0.7 })
      );
      break;
    case 'box':
    default:
      mesh = new THREE.Mesh(
        new THREE.BoxGeometry(sx, sy, sz),
        new THREE.MeshStandardMaterial({ color: spec.color, roughness: 0.95 })
      );
      break;
  }

  // 锚点默认在脚底中心：把几何体往上抬半个高度
  const [ax, ay, az] = spec.anchor;
  mesh.position.set(ax, ay + sy / 2, az);
  mesh.castShadow = true;
  mesh.receiveShadow = true;

  const group = new THREE.Group();
  group.add(mesh);
  group.scale.setScalar(spec.scale);

  // 朝向校正：模型默认朝 +x，引擎内部约定朝 +z
  if (spec.facing === '+x') group.rotation.y = -Math.PI / 2;
  else if (spec.facing === '-x') group.rotation.y = Math.PI / 2;
  else if (spec.facing === '-z') group.rotation.y = Math.PI;

  return group;
}
