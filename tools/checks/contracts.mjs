/**
 * 契约与模块规整度检查。
 *
 * 1. 契约版本：contracts/package.json 的 version 必须和源码里导出的 CONTRACT_VERSION 一致。
 * 2. 每个包都要在 peerDependencies 里声明自己依赖的契约版本范围，且必须兼容当前版本。
 * 3. 每个模块都要有 MODULE.md 和至少一个测试文件——没有自测的模块不允许合并。
 *
 * 用法：node tools/checks/contracts.mjs
 */
import { existsSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { ROOT, walk } from '../lib.mjs';
import { packages } from './boundaries.mjs';

export function satisfies(version, range) {
  const clean = range.replace(/^[\^~]/, '').trim();
  const [vMaj = 0, vMin = 0] = version.split('.').map(Number);
  const [rMaj = 0, rMin = 0] = clean.split('.').map(Number);
  if (range.startsWith('^')) return vMaj === rMaj;
  if (range.startsWith('~')) return vMaj === rMaj && vMin === rMin;
  return version === clean;
}

export function contractVersion(root = ROOT) {
  return JSON.parse(readFileSync(join(root, 'contracts/package.json'), 'utf8')).version;
}

export function collectContractProblems(root = ROOT) {
  const problems = [];
  const info = [];
  const version = contractVersion(root);

  // 1. 源码里的版本号
  const indexText = readFileSync(join(root, 'contracts/src/index.ts'), 'utf8');
  const m = /CONTRACT_VERSION\s*=\s*'([^']+)'/.exec(indexText);
  const exported = m ? m[1] : null;
  if (exported !== version) {
    problems.push({
      where: 'contracts',
      msg: `package.json 版本 ${version} 与源码导出的 CONTRACT_VERSION ${exported} 不一致`,
    });
  } else {
    info.push(`契约版本 ${version}`);
  }

  // 2. 各包声明
  for (const pkg of packages(root)) {
    if (pkg.kind === 'contracts') continue;
    const pkgPath = join(pkg.dir, 'package.json');
    if (!existsSync(pkgPath)) {
      problems.push({ where: pkg.name, msg: '缺少 package.json' });
      continue;
    }
    const json = JSON.parse(readFileSync(pkgPath, 'utf8'));
    const range = json.peerDependencies?.['@game/contracts'];
    if (!range) {
      problems.push({
        where: pkg.name,
        msg: 'package.json 缺少 peerDependencies["@game/contracts"] 契约版本声明',
      });
      continue;
    }
    if (!satisfies(version, range)) {
      problems.push({
        where: pkg.name,
        msg: `契约版本不兼容：声明 ${range}，当前 ${version}。要么同步升级声明，要么向总控申请契约改动`,
      });
    } else {
      info.push(`${pkg.name} 声明 ${range}`);
    }
  }

  // 3. 模块规整度
  for (const pkg of packages(root)) {
    if (pkg.kind !== 'module') continue;
    if (!existsSync(join(pkg.dir, 'MODULE.md'))) {
      problems.push({ where: pkg.name, msg: '缺少 MODULE.md（模块说明，AI 与人都靠它快速上手）' });
    }
    const tests = walk(join(pkg.dir, 'tests'), [], (f) => f.endsWith('.test.ts'));
    if (tests.length === 0) {
      problems.push({ where: pkg.name, msg: '缺少自测文件（tests/*.test.ts）' });
    }
    if (!statSync(join(pkg.dir, 'src', 'index.ts'), { throwIfNoEntry: false })) {
      problems.push({ where: pkg.name, msg: '缺少 src/index.ts（模块唯一对外出口）' });
    }
  }

  return { problems, info, version };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { problems, info } = collectContractProblems();
  for (const line of info) process.stdout.write(`  ✓ ${line}\n`);
  if (problems.length === 0) {
    process.stdout.write('  ✓ 契约与模块规整度通过\n');
    process.exit(0);
  }
  process.stdout.write(`  ✗ 共 ${problems.length} 个问题：\n`);
  for (const p of problems) process.stdout.write(`   - [${p.where}] ${p.msg}\n`);
  process.exit(1);
}
