/**
 * 新建一个 AI 节点：一个完整代码副本 + 独立分支。
 *
 * 副本从本机 integration 克隆（快、不依赖网络），再把 origin 指向同一个远程仓库，
 * 所以每个节点 push 的都是同一个远端。
 *
 * 用法：
 *   node tools/new-agent.mjs fire
 *   node tools/new-agent.mjs waves --paths "modules/waves/**"   新模块要先登记所有权
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { CONTAINER, ROOT, git, loadRules, log, readJson, writeJson } from './lib.mjs';

function ensureWorkspace(remote) {
  const path = join(CONTAINER, 'workspace.json');
  if (existsSync(path)) return readJson(path);
  const example = join(ROOT, 'workspace.example.json');
  const base = existsSync(example) ? readJson(example) : { remote, integration: { path: 'integration', branch: 'main' }, agents: [] };
  base.remote = remote;
  base.agents = base.agents ?? [];
  writeJson(path, base);
  log(`  已创建本机工作区清单：${path}`);
  return base;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const name = args.find((a) => !a.startsWith('--'));
  const pathsIdx = args.indexOf('--paths');
  const paths = pathsIdx >= 0 ? args[pathsIdx + 1].split(',').map((s) => s.trim()).filter(Boolean) : null;
  const force = args.includes('--force');

  if (!name) {
    log('  用法：node tools/new-agent.mjs <名字> [--paths "modules/<名字>/**"]');
    process.exit(1);
  }
  if (!/^[a-z][a-z0-9_-]*$/.test(name)) {
    log('  ✗ 名字只能是小写字母、数字、下划线、连字符，且以字母开头');
    process.exit(1);
  }

  const rules = loadRules();
  if (!rules.owners[name]) {
    if (!paths) {
      log(`  ✗ ownership.json 里没有 ${name} 的所有权登记。`);
      log(`    已有：${Object.keys(rules.owners).join(', ')}`);
      log(`    新模块请加参数：--paths "modules/${name}/**"`);
      process.exit(1);
    }
    rules.owners[name] = paths;
    writeJson(join(ROOT, 'ownership.json'), rules);
    log(`  ✓ 已登记 ${name} 的所有权：${paths.join(', ')}`);
    log('    记得提交这次改动：git add ownership.json && git commit -m "global(config): 登记节点 <名字>"');
  }

  const target = join(CONTAINER, `ai-${name}`);
  if (existsSync(target)) {
    if (!force) {
      log(`  ✗ 目录已存在：${target}（要重建请加 --force）`);
      process.exit(1);
    }
    log(`  ! --force：目录已存在，跳过克隆`);
  } else {
    if (!git(['rev-parse', 'HEAD'], { allowFail: true }).ok) {
      log('  ✗ integration 还没有任何提交，先提交再创建节点');
      process.exit(1);
    }
    const clone = git(['clone', '--branch', rules.mainBranch, ROOT, target], { allowFail: true });
    if (!clone.ok) {
      log(`  ✗ 克隆失败：${clone.err || clone.out}`);
      process.exit(1);
    }
    log(`  ✓ 已克隆到 ${target}`);
  }

  const remoteRes = git(['remote', 'get-url', 'origin'], { allowFail: true });
  const remote = remoteRes.ok ? remoteRes.out : readJson(join(ROOT, 'workspace.example.json')).remote;
  git(['remote', 'set-url', 'origin', remote], { cwd: target, allowFail: true });
  // 额外加一个 local 远端指向本机 integration：没有远程推送权限时也能拿最新 main
  git(['remote', 'remove', 'local'], { cwd: target, allowFail: true });
  git(['remote', 'add', 'local', ROOT], { cwd: target, allowFail: true });

  const branch = `${rules.branchPrefix}${name}`;
  const has = git(['rev-parse', '--verify', '--quiet', branch], { cwd: target, allowFail: true }).ok;
  if (has) {
    git(['checkout', branch], { cwd: target });
  } else {
    git(['checkout', '-b', branch], { cwd: target, allowFail: true });
  }
  log(`  ✓ 分支 ${branch}`);

  writeJson(join(target, '.agent.json'), {
    name,
    branch,
    createdAt: new Date().toISOString(),
  });

  const ws = ensureWorkspace(remote);
  if (!ws.agents.some((a) => a.name === name)) {
    ws.agents.push({ name, path: `ai-${name}`, branch });
    writeJson(join(CONTAINER, 'workspace.json'), ws);
  }

  log(`\n  节点就绪：${target}`);
  log('  接下来（在节点目录里执行）：');
  log('    npm ci                       按 lock 安装依赖，不会改动 lock 文件');
  log('    阅读 AGENTS.md 与自己模块的 MODULE.md');
  log('    日常循环：改代码 → npm run check → git commit -m "module(' + name + '): 描述" → git push');
  log('    拿最新 main：git fetch origin main && git rebase origin/main');
  log('                 （没有远程权限时：git fetch local main && git rebase FETCH_HEAD）');
  log('');
}
