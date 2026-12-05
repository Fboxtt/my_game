/**
 * 可视化看板：节点状态、模块功能、兼容性问题，一页看完。
 *
 * 用法：
 *   node tools/dashboard.mjs                 生成 dashboard/index.html（静态快照）
 *   node tools/dashboard.mjs --serve         起本地服务，可直接在页面上运行节点、触发合并
 *   node tools/dashboard.mjs --serve --port 4173
 *
 * 看板只读仓库状态；「运行 / 合并」这类动作只在 --serve 模式下可用，
 * 且只对 workspace.json 里登记的节点生效。
 */
import { spawn } from 'node:child_process';
import { createServer } from 'node:http';
import { existsSync, mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { CONTAINER, ROOT, agentIdentity, currentBranch, git, hasRef, isDirty, loadRules, log } from './lib.mjs';
import { collectStatus, loadWorkspace } from './status.mjs';
import { collectBoundaryProblems, packages } from './checks/boundaries.mjs';
import { collectContractProblems, contractVersion, satisfies } from './checks/contracts.mjs';
import { collectAssetProblems } from './checks/assets.mjs';
import { collectEventGraph } from './checks/events.mjs';
import { defaultPort, resolveNode } from './run.mjs';

// ---------------------------------------------------------------- 数据采集

function countFiles(dir, ext) {
  if (!existsSync(dir)) return 0;
  return readdirSync(dir).filter((f) => f.endsWith(ext)).length;
}

function countLines(dir, ext) {
  if (!existsSync(dir)) return 0;
  let total = 0;
  const walk = (d) => {
    for (const entry of readdirSync(d)) {
      const full = join(d, entry);
      if (statSync(full).isDirectory()) walk(full);
      else if (entry.endsWith(ext)) total += readFileSync(full, 'utf8').split('\n').length;
    }
  };
  walk(dir);
  return total;
}

function countTests(dir) {
  if (!existsSync(dir)) return 0;
  let total = 0;
  const walk = (d) => {
    for (const entry of readdirSync(d)) {
      const full = join(d, entry);
      if (statSync(full).isDirectory()) walk(full);
      else if (entry.endsWith('.test.ts')) {
        total += (readFileSync(full, 'utf8').match(/\bit\s*\(/g) ?? []).length;
      }
    }
  };
  walk(dir);
  return total;
}

function moduleSummary(dir) {
  const docPath = join(dir, 'MODULE.md');
  if (!existsSync(docPath)) return '';
  const lines = readFileSync(docPath, 'utf8').split('\n');
  const out = [];
  for (const line of lines) {
    if (line.startsWith('#')) continue;
    if (line.trim() === '') {
      if (out.length > 0) break;
      continue;
    }
    out.push(line.trim());
  }
  return out.join(' ');
}

function ownerOf(relPath, rules) {
  for (const [name, patterns] of Object.entries(rules.owners)) {
    if (name === 'integration') continue;
    if (patterns.some((p) => p.replace('/**', '') === relPath)) return name;
  }
  return 'integration';
}

function moduleInfos(root, rules, graph, version) {
  return packages(root)
    .filter((p) => p.kind === 'module')
    .map((pkg) => {
      const rel = `modules/${pkg.name}`;
      const pkgJsonPath = join(pkg.dir, 'package.json');
      const pkgJson = existsSync(pkgJsonPath) ? JSON.parse(readFileSync(pkgJsonPath, 'utf8')) : {};
      const range = pkgJson.peerDependencies?.['@game/contracts'] ?? null;
      const emits = graph.events.filter((e) => e.emitters.includes(pkg.name)).map((e) => e.name);
      const listens = graph.events.filter((e) => e.subscribers.includes(pkg.name)).map((e) => e.name);
      const provides = graph.services.filter((s) => s.providers.includes(pkg.name)).map((s) => s.name);
      const consumes = graph.services.filter((s) => s.consumers.includes(pkg.name)).map((s) => s.name);
      return {
        name: pkg.name,
        path: rel,
        owner: ownerOf(rel, rules),
        summary: moduleSummary(pkg.dir),
        hasDoc: existsSync(join(pkg.dir, 'MODULE.md')),
        contractRange: range,
        compatible: range ? satisfies(version, range) : false,
        tests: countTests(join(pkg.dir, 'tests')),
        testFiles: countFiles(join(pkg.dir, 'tests'), '.test.ts'),
        loc: countLines(join(pkg.dir, 'src'), '.ts'),
        files: countFiles(join(pkg.dir, 'src'), '.ts'),
        emits,
        listens,
        provides,
        consumes,
        deps: Object.keys(pkgJson.dependencies ?? {}),
      };
    });
}

function dataSummary(root) {
  const count = (sub) => countFiles(join(root, 'data', sub), '.json');
  return {
    buildings: count('buildings'),
    monsters: count('monsters'),
    items: count('items'),
    maps: count('maps'),
    config: count('config'),
  };
}

export function collectDashboard({ cwd = ROOT } = {}) {
  const rules = loadRules(cwd);
  const version = contractVersion(cwd);
  const status = collectStatus({ cwd });
  const boundaries = collectBoundaryProblems(cwd);
  const contracts = collectContractProblems(cwd);
  const assets = collectAssetProblems(cwd);
  const graph = collectEventGraph(cwd);
  const workspace = loadWorkspace();

  const issues = [];
  for (const p of boundaries.problems) issues.push({ level: 'error', area: '架构边界', where: p.where, msg: p.msg });
  for (const p of contracts.problems) issues.push({ level: 'error', area: '契约', where: p.where, msg: p.msg });
  for (const p of graph.problems) issues.push({ level: 'error', area: '事件服务', where: p.where, msg: p.msg });
  for (const p of assets.problems) issues.push({ level: 'error', area: '资产数据', where: p.where, msg: p.msg });
  for (const w of graph.warnings) issues.push({ level: 'warn', area: '事件服务', where: w.where, msg: w.msg });
  for (const w of assets.warnings) issues.push({ level: 'warn', area: '资产数据', where: 'assets', msg: w });

  const nodes = status.nodes.map((n) => ({
    ...n,
    conflicts: status.overlap.filter((o) => o.branches.includes(n.name)).map((o) => o.file),
  }));
  for (const n of nodes) {
    for (const v of n.violations) {
      issues.push({ level: 'error', area: '所有权', where: n.name, msg: `越界改动：${v}` });
    }
    for (const p of n.commitProblems) {
      issues.push({ level: 'error', area: '提交规范', where: n.name, msg: `${p.commit} ${p.msg}` });
    }
    for (const f of n.conflicts) {
      issues.push({
        level: 'warn',
        area: '合并风险',
        where: n.name,
        msg: `${f} 与其他分支同时改动，合并可能冲突`,
      });
    }
  }

  // 本机有副本但远端还没分支的节点
  for (const agent of workspace?.agents ?? []) {
    if (nodes.some((n) => n.name === agent.name)) continue;
    const abs = join(CONTAINER, agent.path);
    nodes.push({
      name: agent.name,
      branch: agent.branch,
      ref: agent.branch,
      ahead: 0,
      files: [],
      commits: [],
      lastCommit: null,
      violations: [],
      commitProblems: [],
      conflicts: [],
      localPath: abs,
      localExists: existsSync(abs),
      status: 'idle',
      note: '远端还没有这个分支',
    });
  }

  const modules = moduleInfos(cwd, rules, graph, version);

  return {
    generatedAt: new Date().toISOString(),
    repo: {
      root: cwd,
      branch: currentBranch(cwd),
      head: git(['rev-parse', '--short', 'HEAD'], { cwd, allowFail: true }).out,
      dirty: isDirty(cwd),
      identity: agentIdentity(cwd),
      remote: git(['remote', 'get-url', 'origin'], { cwd, allowFail: true }).out,
      contractVersion: version,
      mainInfo: status.mainInfo,
      base: status.base,
    },
    summary: {
      nodes: nodes.length,
      ready: nodes.filter((n) => n.status === 'ready').length,
      blocked: nodes.filter((n) => n.status === 'blocked').length,
      modules: modules.length,
      events: graph.events.length,
      eventsLive: graph.events.filter((e) => e.emitters.length && e.subscribers.length).length,
      services: graph.services.length,
      errors: issues.filter((i) => i.level === 'error').length,
      warnings: issues.filter((i) => i.level === 'warn').length,
      assets: assets.stats.assets,
      assetsWithModel: assets.stats.withModel,
    },
    nodes,
    overlap: status.overlap,
    modules,
    events: graph.events,
    services: graph.services,
    issues,
    data: dataSummary(cwd),
    serve: false,
  };
}

// ---------------------------------------------------------------- 渲染

function render(data) {
  const templatePath = join(ROOT, 'tools/dashboard-template.html');
  const template = readFileSync(templatePath, 'utf8');
  const json = JSON.stringify(data).replace(/</g, '\\u003c');
  return template.replace('__DASHBOARD_DATA__', json);
}

function writeSnapshot() {
  const data = collectDashboard();
  const outDir = join(ROOT, 'dashboard');
  mkdirSync(outDir, { recursive: true });
  const out = join(outDir, 'index.html');
  writeFileSync(out, render(data), 'utf8');
  return { data, out };
}

// ---------------------------------------------------------------- 本地服务

const jobs = new Map();
const children = new Map();
let jobSeq = 0;

const RUN_COMMANDS = new Set(['dev', 'build', 'preview', 'test', 'check', 'typecheck']);

function startJob({ node, cmd, port }) {
  const dir = resolveNode(node);
  if (!dir) return { error: `找不到节点 ${node}` };
  if (!RUN_COMMANDS.has(cmd)) return { error: `不支持的命令 ${cmd}` };

  const id = `job${++jobSeq}`;
  const npmArgs =
    cmd === 'dev' || cmd === 'build' || cmd === 'preview'
      ? ['run', cmd, '-w', '@game/app']
      : cmd === 'test'
        ? ['test']
        : ['run', cmd];
  const p = port ?? defaultPort(node);
  if (cmd === 'dev' || cmd === 'preview') npmArgs.push('--', '--port', String(p), '--strictPort');

  const child = spawn('npm', npmArgs, {
    cwd: dir,
    shell: process.platform === 'win32',
    env: { ...process.env, FORCE_COLOR: '0' },
  });

  const job = { id, node, cmd, port: p, status: 'running', output: '', url: null, code: null, startedAt: Date.now() };
  jobs.set(id, job);
  children.set(id, child);

  const onData = (chunk) => {
    const text = chunk.toString();
    job.output += text;
    if (job.output.length > 20000) job.output = job.output.slice(-20000);
    const m = /https?:\/\/localhost:\d+/.exec(job.output);
    if (m) job.url = m[0];
  };
  child.stdout?.on('data', onData);
  child.stderr?.on('data', onData);
  child.on('exit', (code) => {
    job.status = code === 0 ? 'done' : 'failed';
    job.code = code;
    children.delete(id);
  });

  return { id, job: { ...job, output: '' } };
}

function runTool(args) {
  return new Promise((resolve) => {
    const child = spawn(process.execPath, args, { cwd: ROOT, shell: false });
    let out = '';
    child.stdout?.on('data', (c) => (out += c.toString()));
    child.stderr?.on('data', (c) => (out += c.toString()));
    child.on('exit', (code) => resolve({ ok: code === 0, code, output: out.slice(-8000) }));
  });
}

function readBody(req) {
  return new Promise((resolve) => {
    let body = '';
    req.on('data', (c) => (body += c.toString()));
    req.on('end', () => {
      try {
        resolve(JSON.parse(body || '{}'));
      } catch {
        resolve({});
      }
    });
  });
}

function serve(port) {
  const server = createServer(async (req, res) => {
    const url = new URL(req.url, `http://localhost:${port}`);
    const send = (code, body, type = 'application/json; charset=utf-8') => {
      res.writeHead(code, { 'Content-Type': type, 'Cache-Control': 'no-store' });
      res.end(typeof body === 'string' ? body : JSON.stringify(body));
    };

    try {
      if (url.pathname === '/' || url.pathname === '/index.html') {
        const data = collectDashboard();
        data.serve = true;
        return send(200, render(data), 'text/html; charset=utf-8');
      }
      if (url.pathname === '/api/data') {
        const data = collectDashboard();
        data.serve = true;
        return send(200, data);
      }
      if (url.pathname === '/api/run' && req.method === 'POST') {
        const body = await readBody(req);
        const result = startJob(body);
        return send(result.error ? 400 : 200, result);
      }
      if (url.pathname === '/api/job') {
        const job = jobs.get(url.searchParams.get('id'));
        if (!job) return send(404, { error: '任务不存在' });
        return send(200, job);
      }
      if (url.pathname === '/api/stop' && req.method === 'POST') {
        const body = await readBody(req);
        const job = jobs.get(body.id);
        if (!job) return send(404, { error: '任务不存在' });
        job.status = 'stopped';
        children.get(body.id)?.kill?.();
        return send(200, { ok: true });
      }
      if (url.pathname === '/api/tool' && req.method === 'POST') {
        const body = await readBody(req);
        if (agentIdentity() !== 'integration') {
          return send(403, { ok: false, output: '只有总控（integration）可以执行合并与发布' });
        }
        const allowed = {
          sync: ['tools/sync.mjs', '--pull'],
          status: ['tools/status.mjs'],
          merge: ['tools/merge.mjs', '--all'],
          check: ['tools/check.mjs'],
        };
        const args = allowed[body.tool];
        if (!args) return send(400, { ok: false, output: `不支持的操作 ${body.tool}` });
        const result = await runTool(args);
        return send(200, result);
      }
      send(404, { error: 'not found' });
    } catch (err) {
      send(500, { error: String(err?.stack || err) });
    }
  });

  server.listen(port, '127.0.0.1', () => {
    log(`  看板已启动：http://localhost:${port}/`);
    log('  页面上可以直接运行各节点、触发同步与合并。Ctrl+C 结束。\n');
  });

  for (const child of children.values()) child.kill?.();
}

// ---------------------------------------------------------------- 入口

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const portIdx = args.indexOf('--port');
  const port = portIdx >= 0 ? Number(args[portIdx + 1]) : 4173;

  if (args.includes('--serve')) {
    serve(port);
  } else {
    const { data, out } = writeSnapshot();
    log(`  看板已生成：${out}`);
    log(
      `  节点 ${data.summary.nodes}（待合并 ${data.summary.ready}，被拦下 ${data.summary.blocked}）  模块 ${data.summary.modules}  问题 ${data.summary.errors} 错误 / ${data.summary.warnings} 警告`
    );
    log('  可交互版本：npm run dashboard -- --serve\n');
  }
}
