import {
  AssetManifestSchema,
  StyleSchema,
  type AssetEntry,
  type AssetManifest,
  type Style,
} from '@game/contracts';
import manifestJson from '../manifest.json';
import styleJson from '../style.json';

export const manifest: AssetManifest = AssetManifestSchema.parse(manifestJson);
export const style: Style = StyleSchema.parse(styleJson);

/**
 * 按 ID 取资产。找不到时抛错——数据层引用了不存在的资产属于内容错误，
 * 由 check:assets 在提交前拦截，不该留到运行时。
 */
export function getAsset(id: string): AssetEntry {
  const entry = manifest.assets[id];
  if (!entry) {
    const known = Object.keys(manifest.assets).join(', ');
    throw new Error(`资产不存在：${id}\n已登记：${known}`);
  }
  return entry;
}

export function hasAsset(id: string): boolean {
  return id in manifest.assets;
}

/** 真实模型文件是否已就位。为 false 时渲染层使用占位体。 */
export function hasModelFile(id: string): boolean {
  return Boolean(getAsset(id).path);
}

export { manifestJson, styleJson };
