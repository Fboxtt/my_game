/**
 * 快速运行某个节点：不用切目录，一条命令拉起指定副本的 dev / 测试 / 校验 / 构建。
 *
 * 用法：
 *   node tools/run.mjs integration dev          跑总控副本
 *   node tools/run.mjs fire dev                 跑 fire 节点
 *   node tools/run.mjs fire test                跑 fire 节点的全量测试
 *   node tools/run.mjs fire dev --port 5180     指定端口（多节点同时跑时用）
 *   node tools/run.mjs fire install             只装依赖
 *
 * 命令：dev | build | preview | test | check | typecheck | install
 */
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { CONTAINER, ROOT, log } from './lib.mjs';

const COMMANDS = {
  dev: ['run', 'dev', '-w', '@game/app'],
  build: ['run', 'build', '-w', '@game/app'],
  preview: ['run', 'preview', '-w', '@game/app'],
  test: ['test'],
  check: ['run', 'check'],
  typecheck: ['run', 'typecheck'],
  install: ['install', '--no-audit', '--no-fund'],
};

/** 节点名 → 副本目录。 */
export function resolveNode(node) {
  if (!node) return null;
  if (node === 'integration' || node === 'main' || node === '总控') return ROOT;
  if (existsSync(node)) return node;
  const wsPath = join(CONTAINER, 'workspace.json');
  if (existsSync(wsPath)) {
    try {
      const ws = JSON.parse(readFileSync(wsPath, 'utf8'));
      const entry = ws.agents?.find((a) => a.name === node);
      if (entry) return join(CONTAINER, entry.path);
    } catch {
      // 清单坏了就按约定目录名找
    }
  }
  const guess = join(CONTAINER, `ai-${node}`);
  return existsSync(guess) ? guess : null;
}

export function defaultPort(node) {
  if (node === 'integration' || node === 'main') return 5173;
  let hash = 0;
  for (const ch of node) hash = (hash * 31 + ch.charCodeAt(0)) % 100;
  return 5200 + hash;
}

function ensureDeps(dir) {
  if (existsSync(join(dir, 'node_modules'))) return true;
  log('  首次运行，先安装依赖（npm install）…');
  const res = spawnSync('npm', ['install', '--no-audit', '--no-fund'], {
    cwd: dir,
    stdio: 'inherit',
    shell: process.platform === 'win32',
  });
  return res.status === 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const portIdx = args.indexOf('--port');
  const port = portIdx >= 0 ? Number(args[portIdx + 1]) : null;
  const positional = args.filter(
    (a, i) => !a.startsWith('--') && !(portIdx >= 0 && i === portIdx + 1)
  );
  const node = positional[0];
  const cmd = positional[1] ?? 'dev';

  if (!node) {
    log('  用法：node tools/run.mjs <节点名|integration> [dev|test|check|build|install] [--port 端口]');
    process.exit(1);
  }
  const dir = resolveNode(node);
  if (!dir) {
    log(`  ✗ 找不到节点 ${node}。先创建：npm run new-agent -- ${node}`);
    process.exit(1);
  }
  const npmArgs = COMMANDS[cmd];
  if (!npmArgs) {
    log(`  ✗ 未知命令 ${cmd}，可选：${Object.keys(COMMANDS).join(' / ')}`);
    process.exit(1);
  }

  log(`  节点 ${node} → ${dir}`);
  if (cmd !== 'install' && !ensureDeps(dir)) {
    log('  ✗ 依赖安装失败');
    process.exit(1);
  }

  const finalArgs = [...npmArgs];
  if (cmd === 'dev' || cmd === 'preview') {
    const p = port ?? defaultPort(node);
    finalArgs.push('--', '--port', String(p), '--strictPort');
    log(`  启动后访问 http://localhost:${p}/`);
  }

  const child = spawn('npm', finalArgs, {
    cwd: dir,
    stdio: 'inherit',
    shell: process.platform === 'win32',
  });
  child.on('exit', (code) => process.exit(code ?? 0));
}
