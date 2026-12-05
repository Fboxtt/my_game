/**
 * 事件与服务图谱。
 *
 * 从契约层读出「有哪些事件 / 哪些服务」，再扫描各包的源码找出
 * 谁发出、谁监听、谁注册、谁取用，从而自动发现兼容性问题：
 *   - 订阅了没人发的事件（死监听）—— 除非 ownership.json 里登记了负责发出的节点且它还没开工
 *   - 发出或监听了契约里没有的事件（拼错或契约漏登记）
 *   - 取用了没人注册的服务（运行时必崩）
 *
 * 看板和 check 都用它。用法：node tools/checks/events.mjs
 */
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { ROOT, loadRules, walk } from '../lib.mjs';
import { packages } from './boundaries.mjs';

/** 宽松匹配：能抓到 `bus.on('x')`、`this.bus.emit('x')`、`on('x')` 这类间接写法。只统计契约里已声明的名字。 */
const EMIT_LOOSE = /(?:^|[^\w$.])(?:[\w$]+\.)*emit\(\s*'([^']+)'/g;
const ON_LOOSE = /(?:^|[^\w$.])(?:[\w$]+\.)*on\(\s*'([^']+)'/g;
/** 严格匹配：只用来抓「契约里没有的名字」，避免误报。 */
const STRICT = /\bbus\.(on|emit)\(\s*'([^']+)'/g;

function declaredEvents(root) {
  const text = readFileSync(join(root, 'contracts/src/events.ts'), 'utf8');
  const names = new Set();
  for (const m of text.matchAll(/'([a-zA-Z][\w]*\.[\w]+)'\s*:/g)) names.add(m[1]);
  return [...names];
}

function declaredServices(root) {
  const text = readFileSync(join(root, 'contracts/src/services.ts'), 'utf8');
  const body = /interface\s+ServiceMap\s*\{([\s\S]*?)\n\}/.exec(text)?.[1] ?? '';
  const names = [];
  for (const m of body.matchAll(/^\s*(\w+)\s*:/gm)) names.push(m[1]);
  return names;
}

export function collectEventGraph(root = ROOT) {
  const rules = loadRules(root);
  const eventOwners = rules.eventOwners ?? {};
  const declared = declaredEvents(root);
  const serviceNames = declaredServices(root);

  const events = new Map(declared.map((name) => [name, { name, emitters: [], subscribers: [], owner: eventOwners[name] ?? null }]));
  const services = new Map(serviceNames.map((name) => [name, { name, providers: [], consumers: [] }]));
  const problems = [];
  const warnings = [];

  for (const pkg of packages(root)) {
    const files = walk(join(pkg.dir, 'src'), [], (f) => /\.(ts|tsx)$/.test(f));
    for (const file of files) {
      const text = readFileSync(file, 'utf8');

      // 严格：契约里没有的名字 → 报错
      for (const m of text.matchAll(STRICT)) {
        const [, kind, name] = m;
        if (events.has(name)) continue;
        problems.push({
          where: pkg.name,
          msg: `${kind === 'emit' ? '发出' : '监听'}了契约里没有的事件：${name}（拼错或契约漏登记）`,
        });
      }

      for (const m of text.matchAll(EMIT_LOOSE)) {
        const entry = events.get(m[1]);
        if (entry && !entry.emitters.includes(pkg.name)) entry.emitters.push(pkg.name);
      }

      for (const m of text.matchAll(ON_LOOSE)) {
        const entry = events.get(m[1]);
        if (entry && !entry.subscribers.includes(pkg.name)) entry.subscribers.push(pkg.name);
      }

      for (const m of text.matchAll(/services\.register\(\s*'([^']+)'/g)) {
        const entry = services.get(m[1]);
        if (!entry) {
          problems.push({ where: pkg.name, msg: `注册了契约里没有的服务：${m[1]}` });
          continue;
        }
        if (!entry.providers.includes(pkg.name)) entry.providers.push(pkg.name);
      }

      for (const m of text.matchAll(/services\.get\(\s*'([^']+)'/g)) {
        const entry = services.get(m[1]);
        if (!entry) {
          problems.push({ where: pkg.name, msg: `取用了契约里没有的服务：${m[1]}` });
          continue;
        }
        if (!entry.consumers.includes(pkg.name)) entry.consumers.push(pkg.name);
      }
    }
  }

  const ownerReady = (owner) => {
    if (!owner) return false;
    if (owner === 'core' || owner === 'integration') return true;
    return existsSync(join(root, 'modules', owner));
  };

  for (const entry of events.values()) {
    if (entry.emitters.length > 0 && entry.subscribers.length > 0) continue;

    if (entry.emitters.length === 0 && entry.subscribers.length > 0) {
      if (entry.owner && !ownerReady(entry.owner)) {
        warnings.push({
          where: entry.name,
          msg: `有模块监听，负责发出的 ${entry.owner} 节点还没开工（预期内）`,
        });
      } else {
        problems.push({
          where: entry.name,
          msg: `有模块监听 ${entry.name}，但没有任何模块发出它（运行时永远收不到）`,
        });
      }
      continue;
    }

    if (entry.emitters.length === 0) {
      warnings.push({
        where: entry.name,
        msg: entry.owner
          ? `由 ${entry.owner} 节点负责发出，尚未实现（预留事件）`
          : '契约已定义但还没有任何模块发出（预留事件）',
      });
    } else {
      warnings.push({ where: entry.name, msg: '有模块发出但没有任何模块监听（无人消费）' });
    }
  }

  for (const entry of services.values()) {
    if (entry.consumers.length > 0 && entry.providers.length === 0) {
      problems.push({
        where: entry.name,
        msg: `有模块取用服务 ${entry.name}，但没有任何模块注册它（运行时必崩）`,
      });
    } else if (entry.providers.length > 0 && entry.consumers.length === 0) {
      warnings.push({ where: entry.name, msg: '服务已注册但暂时没有消费方' });
    }
  }

  return {
    events: [...events.values()],
    services: [...services.values()],
    problems,
    warnings,
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { events, services, problems, warnings } = collectEventGraph();
  process.stdout.write('  事件：\n');
  for (const e of events) {
    process.stdout.write(
      `    ${e.name.padEnd(22)} 发出 [${e.emitters.join(', ') || '-'}]  监听 [${e.subscribers.join(', ') || '-'}]\n`
    );
  }
  process.stdout.write('  服务：\n');
  for (const s of services) {
    process.stdout.write(
      `    ${s.name.padEnd(22)} 注册 [${s.providers.join(', ') || '-'}]  取用 [${s.consumers.join(', ') || '-'}]\n`
    );
  }
  for (const w of warnings) process.stdout.write(`  ! ${w.where}: ${w.msg}\n`);
  if (problems.length === 0) {
    process.stdout.write('  ✓ 事件与服务图谱无兼容性问题\n');
    process.exit(0);
  }
  process.stdout.write(`  ✗ 共 ${problems.length} 个问题：\n`);
  for (const p of problems) process.stdout.write(`   - [${p.where}] ${p.msg}\n`);
  process.exit(1);
}
