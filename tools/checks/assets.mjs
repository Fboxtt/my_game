/**
 * 美术资产与数据引用检查。
 *
 * 1. manifest.json / style.json 结构是否符合契约 Schema（字段齐全、类型正确）。
 * 2. 数据层引用的每个 assetId 都已在清单登记。
 * 3. 清单里声明了 path 的资产，文件真实存在。
 * 4. 孤立条目（登记了但没人用）只提示，不算错。
 *
 * 用法：node tools/checks/assets.mjs
 */
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { ROOT, relPath, walk } from '../lib.mjs';

const REQUIRED_SPEC_KEYS = ['size', 'facing', 'proxy', 'color'];

export function collectAssetProblems(root = ROOT) {
  const problems = [];
  const warnings = [];
  const stats = { assets: 0, withModel: 0, referenced: 0 };

  const manifestPath = join(root, 'assets/manifest.json');
  const stylePath = join(root, 'assets/style.json');
  if (!existsSync(manifestPath)) {
    problems.push({ where: 'assets', msg: '缺少 assets/manifest.json' });
    return { problems, warnings, stats };
  }
  const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
  stats.assets = Object.keys(manifest.assets ?? {}).length;

  // 1. 清单与风格
  for (const [id, entry] of Object.entries(manifest.assets ?? {})) {
    const spec = entry.spec ?? {};
    for (const key of REQUIRED_SPEC_KEYS) {
      if (!(key in spec)) problems.push({ where: `assets.${id}`, msg: `缺少 spec.${key}` });
    }
    if (!Array.isArray(spec.size) || spec.size.length !== 3 || spec.size.some((n) => !(n > 0))) {
      problems.push({ where: `assets.${id}`, msg: 'spec.size 必须是 3 个正数 [x, y, z]' });
    }
    if (spec.color && !/^#[0-9a-fA-F]{6}$/.test(spec.color)) {
      problems.push({ where: `assets.${id}`, msg: 'spec.color 必须是 #RRGGBB' });
    }
    if (entry.path) stats.withModel += 1;
  }

  if (!existsSync(stylePath)) {
    problems.push({ where: 'assets', msg: '缺少 assets/style.json' });
  } else {
    const style = JSON.parse(readFileSync(stylePath, 'utf8'));
    for (const key of ['palette', 'lighting', 'camera']) {
      if (!(key in style)) problems.push({ where: 'assets/style.json', msg: `缺少 ${key}` });
    }
  }

  // 2. 数据层引用的资产
  const used = new Set();
  for (const file of walk(join(root, 'data'), [], (f) => f.endsWith('.json'))) {
    const text = readFileSync(file, 'utf8');
    for (const m of text.matchAll(/"assetId"\s*:\s*"([^"]+)"/g)) {
      used.add(m[1]);
      if (!manifest.assets?.[m[1]]) {
        problems.push({ where: relPath(file), msg: `引用了未登记的资产：${m[1]}` });
      }
    }
  }
  stats.referenced = used.size;

  // 3. 模型文件是否就位
  for (const [id, entry] of Object.entries(manifest.assets ?? {})) {
    if (!entry.path) continue;
    if (!existsSync(join(root, 'assets', entry.path))) {
      problems.push({ where: `assets.${id}`, msg: `声明了 path=${entry.path}，但文件不存在` });
    }
  }

  // 4. 孤立条目
  const orphans = Object.keys(manifest.assets ?? {}).filter((id) => !used.has(id));
  if (orphans.length > 0) {
    warnings.push(`已登记但数据层未引用：${orphans.join(', ')}`);
  }

  return { problems, warnings, stats };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { problems, warnings, stats } = collectAssetProblems();
  process.stdout.write(
    `  清单 ${stats.assets} 个资产（${stats.withModel} 个有真实模型），数据层引用 ${stats.referenced} 个\n`
  );
  for (const w of warnings) process.stdout.write(`  ! ${w}\n`);
  if (problems.length === 0) {
    process.stdout.write('  ✓ 资产校验通过\n');
    process.exit(0);
  }
  process.stdout.write(`  ✗ 共 ${problems.length} 个问题：\n`);
  for (const p of problems) process.stdout.write(`   - [${p.where}] ${p.msg}\n`);
  process.exit(1);
}
