/**
 * 架构边界检查。
 *
 * 规则：
 * 1. 跨模块只能走契约层（@game/contracts）与核心层（@game/core），不许 import 别的模块。
 * 2. 不许深引用（@game/fire/src/xxx），只许引用包根。
 * 3. 相对路径不许跳出自己所在的包。
 * 4. 各包只许依赖白名单里的外部包。
 *
 * 用法：node tools/checks/boundaries.mjs
 */
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { dirname, join, resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import { ROOT, relPath, walk } from '../lib.mjs';

/** 各包允许引用的包名。'*' 表示不限。 */
const ALLOWED = {
  contracts: ['zod'],
  core: ['@game/contracts'],
  data: ['@game/contracts'],
  assets: ['@game/contracts'],
  render: ['@game/contracts', '@game/core', '@game/assets', 'three'],
  app: ['*'],
};

/** 模块允许引用的包名。模块之间完全隔离。 */
const MODULE_ALLOWED = ['@game/contracts', '@game/core'];

const IMPORT_RE =
  /(?:^|\n)\s*(?:import|export)\s[^'"\n]*from\s*['"]([^'"]+)['"]|(?:^|\n)\s*import\s*['"]([^'"]+)['"]|\bimport\s*\(\s*['"]([^'"]+)['"]\s*\)/g;

/** 列出所有包（含 modules/*）。 */
export function packages(root = ROOT) {
  const result = [];
  for (const name of ['contracts', 'core', 'data', 'assets', 'render', 'app']) {
    result.push({ name, dir: join(root, name), kind: name });
  }
  const modulesDir = join(root, 'modules');
  if (statSync(modulesDir, { throwIfNoEntry: false })?.isDirectory()) {
    for (const entry of readdirSync(modulesDir)) {
      const dir = join(modulesDir, entry);
      if (statSync(dir).isDirectory()) result.push({ name: entry, dir, kind: 'module' });
    }
  }
  return result;
}

export function collectBoundaryProblems(root = ROOT) {
  const problems = [];
  let scanned = 0;

  for (const pkg of packages(root)) {
    const allowed = pkg.kind === 'module' ? MODULE_ALLOWED : (ALLOWED[pkg.kind] ?? []);
    const unlimited = allowed.includes('*');
    const files = [
      ...walk(join(pkg.dir, 'src'), [], (f) => /\.(ts|tsx|mts)$/.test(f)),
      ...walk(join(pkg.dir, 'tests'), [], (f) => /\.(ts|tsx|mts)$/.test(f)),
    ];

    for (const file of files) {
      scanned += 1;
      const text = readFileSync(file, 'utf8');
      const rel = relPath(file);
      // 测试文件可以用 vitest，也可以直接 import 自己包的根入口
      const isTest = file.includes(`${sep}tests${sep}`);
      const allowedHere = isTest ? [...allowed, 'vitest'] : allowed;
      const allowSelf = isTest;

      for (const match of text.matchAll(IMPORT_RE)) {
        const spec = match[1] || match[2] || match[3];
        if (!spec) continue;

        if (spec.startsWith('@game/')) {
          const segments = spec.split('/');
          if (segments.length !== 2) {
            problems.push({ where: rel, msg: `禁止深引用 ${spec}，只能引用包根 @game/<名字>` });
            continue;
          }
          if (unlimited) continue;
          if (allowSelf && spec === `@game/${pkg.name}`) continue;
          if (!allowedHere.includes(spec)) {
            const self = `@game/${pkg.name}`;
            if (spec === self) {
              problems.push({ where: rel, msg: `不要 import 自己的包名 ${spec}，用相对路径` });
            } else if (pkg.kind === 'module') {
              problems.push({
                where: rel,
                msg: `禁止跨模块引用 ${spec}：模块之间只能通过事件或契约层的服务接口通信`,
              });
            } else {
              problems.push({ where: rel, msg: `${pkg.name} 不允许依赖 ${spec}` });
            }
          }
          continue;
        }

        if (spec.startsWith('.')) {
          const target = resolve(dirname(file), spec);
          const inside = target === pkg.dir || target.startsWith(pkg.dir + sep);
          if (!inside) {
            problems.push({ where: rel, msg: `相对引用 ${spec} 跳出了 ${pkg.name} 目录` });
          }
          continue;
        }

        // 外部包：只允许白名单里的
        if (!unlimited && !allowedHere.includes(spec) && !spec.startsWith('node:')) {
          problems.push({ where: rel, msg: `${pkg.name} 不允许引入外部包 ${spec}` });
        }
      }
    }
  }

  return { problems, scanned };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { problems, scanned } = collectBoundaryProblems();
  if (problems.length === 0) {
    process.stdout.write(`  ✓ 扫描 ${scanned} 个源文件，无越界引用\n`);
    process.exit(0);
  }
  process.stdout.write(`  ✗ 架构边界共 ${problems.length} 个问题：\n`);
  for (const p of problems) process.stdout.write(`   - [${p.where}] ${p.msg}\n`);
  process.exit(1);
}
