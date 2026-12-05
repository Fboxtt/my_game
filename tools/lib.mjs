/**
 * tools/lib.mjs —— 总控脚本的公共库。
 *
 * 所有脚本都从这里取：路径、git 封装、所有权规则、提交规范、glob 匹配。
 * 规则只有一份（ownership.json），脚本只是解释它，所以改规则不用改脚本。
 */
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

/** 本副本的仓库根目录。 */
export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/** 容器目录：integration 与各 ai-* 副本的父目录。 */
export const CONTAINER = resolve(ROOT, '..');

const isWin = process.platform === 'win32';
const NPM = isWin ? 'npm.cmd' : 'npm';

// ---------------------------------------------------------------- 基础工具

export function readJson(absPath) {
  return JSON.parse(readFileSync(absPath, 'utf8'));
}

export function writeJson(absPath, value) {
  writeFileSync(absPath, `${JSON.stringify(value, null, 2)}\n`, 'utf8');
}

export function readJsonRel(rel) {
  return readJson(join(ROOT, rel));
}

export function exists(rel) {
  return existsSync(join(ROOT, rel));
}

/** 递归列目录，跳过依赖与产物。 */
export function walk(dir, out = [], filter = () => true) {
  if (!existsSync(dir)) return out;
  for (const entry of readdirSync(dir)) {
    if (entry === 'node_modules' || entry === '.git' || entry === 'dist') continue;
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) walk(full, out, filter);
    else if (filter(full)) out.push(full);
  }
  return out;
}

export function relPath(abs) {
  return abs.replace(ROOT, '').replace(/\\/g, '/').replace(/^\//, '');
}

// ---------------------------------------------------------------- 命令执行

export function run(cmd, args, { cwd = ROOT, allowFail = false, shell = false } = {}) {
  const res = spawnSync(cmd, args, { cwd, encoding: 'utf8', shell });
  const result = {
    ok: res.status === 0,
    code: res.status ?? 1,
    out: (res.stdout || '').trim(),
    err: (res.stderr || '').trim(),
  };
  if (!result.ok && !allowFail) {
    throw new Error(`${cmd} ${args.join(' ')} 失败（${cwd}）\n${result.err || result.out}`);
  }
  return result;
}

export function git(args, { cwd = ROOT, allowFail = false } = {}) {
  // 注意：不要用 shell。提交信息里有括号（merge(fire): ...），
  // 走 cmd.exe 会被当成语法错误。
  return run('git', args, { cwd, allowFail, shell: false });
}

export function npm(args, { cwd = ROOT, allowFail = true } = {}) {
  // npm 在 Windows 上是 npm.cmd，需要 shell 才能解析
  return run(NPM, args, { cwd, allowFail, shell: isWin });
}

// ---------------------------------------------------------------- 输出

export function log(msg = '') {
  process.stdout.write(`${msg}\n`);
}
export function ok(msg) {
  log(`  ✓ ${msg}`);
}
export function bad(msg) {
  log(`  ✗ ${msg}`);
}
export function warn(msg) {
  log(`  ! ${msg}`);
}
export function section(title) {
  log(`\n${title}`);
  log('─'.repeat(Math.max(8, title.length * 2)));
}

// ---------------------------------------------------------------- glob

/**
 * 把 glob 转成正则。支持 `**`、`*`、`?`。
 * 规则：`modules/fire/**` 匹配该目录下任意深度；`**` 匹配任意路径。
 */
export function globToRegExp(pattern) {
  let re = '';
  let i = 0;
  while (i < pattern.length) {
    const ch = pattern[i];
    if (ch === '*') {
      if (pattern[i + 1] === '*') {
        // ** 
        const prevSlash = i === 0 || pattern[i - 1] === '/';
        const nextSlash = pattern[i + 2] === '/';
        if (prevSlash && nextSlash) {
          re += '(?:.*/)?';
          i += 3;
          continue;
        }
        if (prevSlash && i + 2 === pattern.length) {
          re += '.*';
          i += 2;
          continue;
        }
        re += '.*';
        i += 2;
        continue;
      }
      re += '[^/]*';
      i += 1;
      continue;
    }
    if (ch === '?') {
      re += '[^/]';
      i += 1;
      continue;
    }
    re += ch.replace(/[.+^${}()|[\]\\]/g, '\\$&');
    i += 1;
  }
  return new RegExp(`^${re}$`);
}

export function matchAny(patterns, file) {
  return patterns.some((p) => globToRegExp(p).test(file));
}

// ---------------------------------------------------------------- 规则

/** 读取 ownership.json（协作规则）。 */
export function loadRules(cwd = ROOT) {
  const path = join(cwd, 'ownership.json');
  if (!existsSync(path)) {
    throw new Error(`找不到 ownership.json：${path}`);
  }
  return readJson(path);
}

/** 本副本的 AI 身份：优先读 .agent.json，否则从分支名推断。 */
export function agentIdentity(cwd = ROOT) {
  const local = join(cwd, '.agent.json');
  if (existsSync(local)) {
    const data = readJson(local);
    if (data?.name) return data.name;
  }
  const branch = git(['rev-parse', '--abbrev-ref', 'HEAD'], { cwd, allowFail: true }).out;
  return branchAgent(branch);
}

/** 分支名 → 身份。agent/fire → fire；main → integration。 */
export function branchAgent(branch, rules = loadRules()) {
  if (!branch) return 'integration';
  if (branch === rules.mainBranch || branch === 'master') return 'integration';
  if (branch.startsWith(rules.branchPrefix)) return branch.slice(rules.branchPrefix.length);
  if (branch.startsWith('origin/')) return branchAgent(branch.slice('origin/'.length), rules);
  return 'integration';
}

/** 某个身份允许改的路径模式。 */
export function allowedPatterns(agent, rules) {
  return [...(rules.owners[agent] ?? []), ...(rules.anyone ?? [])];
}

/** 某身份不能改的文件（越界文件）。 */
export function violationsFor(agent, files, rules) {
  const patterns = allowedPatterns(agent, rules);
  return files.filter((f) => !matchAny(patterns, f));
}

/** 由工具生成的文件（工作区改动不算越界，但提交里带上会被拦）。 */
export function isGenerated(file, rules) {
  return matchAny(rules.generated ?? [], file);
}

/**
 * 挑一个最新的 main 引用作为对比基准。
 * 候选顺序：本机总控（local/main）→ 远端（origin/main）→ 本地 main。
 * 谁的提交时间更新用谁——这样节点不会因为 origin 快照过期而误报越界。
 */
export function mainRef(rules, cwd = ROOT) {
  const candidates = [`local/${rules.mainBranch}`, `origin/${rules.mainBranch}`, rules.mainBranch];
  let best = null;
  let bestTime = -1;
  for (const ref of candidates) {
    if (!hasRef(ref, cwd)) continue;
    const t = Number(git(['log', '-1', '--format=%ct', ref], { cwd, allowFail: true }).out) || 0;
    if (t > bestTime) {
      best = ref;
      bestTime = t;
    }
  }
  return best ?? rules.mainBranch;
}

// ---------------------------------------------------------------- git 查询

export function currentBranch(cwd = ROOT) {
  return git(['rev-parse', '--abbrev-ref', 'HEAD'], { cwd, allowFail: true }).out;
}

export function isDirty(cwd = ROOT) {
  return git(['status', '--porcelain'], { cwd, allowFail: true }).out.length > 0;
}

export function headCommit(cwd = ROOT) {
  return git(['rev-parse', 'HEAD'], { cwd, allowFail: true }).out;
}

export function hasRef(ref, cwd = ROOT) {
  return git(['rev-parse', '--verify', '--quiet', ref], { cwd, allowFail: true }).ok;
}

/** 读取容器目录下的 workspace.json（没有就返回 null）。 */
export function loadWorkspace(container = CONTAINER) {
  const path = join(container, 'workspace.json');
  if (!existsSync(path)) return null;
  try {
    return readJson(path);
  } catch {
    return null;
  }
}

/** 本机节点目录（绝对路径），没有就返回 null。 */
export function nodePath(name, workspace = loadWorkspace()) {
  const entry = workspace?.agents?.find((a) => a.name === name);
  if (!entry) return null;
  const abs = join(CONTAINER, entry.path);
  return existsSync(join(abs, '.git')) || existsSync(abs) ? abs : null;
}

/**
 * 节点分支的引用：优先本机副本（refs/nodes/<名字>，由 sync 从节点目录抓取），
 * 其次远端 origin/agent/<名字>。这样没有网络凭据也能合并。
 */
export function nodeRef(name, rules, cwd = ROOT) {
  const local = `refs/nodes/${name}`;
  if (hasRef(local, cwd)) return local;
  const remote = `origin/${rules.branchPrefix}${name}`;
  if (hasRef(remote, cwd)) return remote;
  return null;
}

/** 所有已知节点名：本机引用 + 远端分支 + 工作区清单。 */
export function knownNodes(rules, cwd = ROOT) {
  const names = new Set();
  const local = git(['for-each-ref', '--format=%(refname:short)', 'refs/nodes'], {
    cwd,
    allowFail: true,
  });
  if (local.ok) {
    for (const line of local.out.split('\n')) {
      const ref = line.trim();
      if (ref.startsWith('refs/nodes/')) names.add(ref.slice('refs/nodes/'.length));
    }
  }
  for (const branch of remoteAgentBranches(rules, cwd)) {
    names.add(branch.slice(rules.branchPrefix.length));
  }
  for (const agent of loadWorkspace()?.agents ?? []) names.add(agent.name);
  return [...names];
}

/** 远端上所有 agent 分支（不含 origin/HEAD）。 */
export function remoteAgentBranches(rules, cwd = ROOT) {
  const res = git(['branch', '-r', '--format=%(refname:short)'], { cwd, allowFail: true });
  if (!res.ok) return [];
  return res.out
    .split('\n')
    .map((s) => s.trim())
    .filter((s) => s.startsWith(`origin/${rules.branchPrefix}`))
    .map((s) => s.slice('origin/'.length));
}

/** base...head 之间改动过的文件（三点：只看 head 独有的改动）。 */
export function changedFiles(base, head, cwd = ROOT) {
  const res = git(['diff', '--name-only', `${base}...${head}`], { cwd, allowFail: true });
  if (!res.ok) return [];
  return res.out.split('\n').map((s) => s.trim()).filter(Boolean);
}

/** base..head 之间的非合并提交，带标题与改动文件。 */
export function commitsBetween(base, head, cwd = ROOT) {
  const res = git(['rev-list', '--no-merges', `${base}..${head}`], { cwd, allowFail: true });
  if (!res.ok) return [];
  const hashes = res.out.split('\n').map((s) => s.trim()).filter(Boolean);
  return hashes.map((hash) => {
    const show = git(['show', '--format=%s', '--name-only', '--no-renames', hash], {
      cwd,
      allowFail: true,
    });
    const lines = show.out.split('\n').map((s) => s.trim()).filter(Boolean);
    const subject = lines[0] ?? '';
    const files = lines.slice(1);
    const info = git(['show', '-s', '--format=%an|%aI', hash], { cwd, allowFail: true }).out;
    const [author = '', date = ''] = info.split('|');
    return { hash, short: hash.slice(0, 7), subject, files, author, date };
  });
}

export function countCommits(base, head, cwd = ROOT) {
  const res = git(['rev-list', '--count', `${base}..${head}`], { cwd, allowFail: true });
  return res.ok ? Number(res.out) || 0 : 0;
}

// ---------------------------------------------------------------- 提交规范

/**
 * 校验一条提交信息。
 * 返回 null 表示合规，否则返回问题描述。
 */
export function checkCommitMessage(subject, { committer, rules }) {
  const { pattern, types } = rules.commits;
  const m = new RegExp(pattern).exec(subject);
  if (!m) {
    return `格式不符，应为 module(模块名): 描述 / fix(模块名): 描述 / global(范围): 描述`;
  }
  const [, type, scope] = m;
  const rule = types[type];
  if (!rule) return `未知的提交类型：${type}`;

  if (rule.onlyOwner && committer !== rule.onlyOwner) {
    return `global 提交只能由总控（${rule.onlyOwner}）发起，当前是 ${committer}`;
  }
  if (rule.scopes && !rule.scopes.includes(scope)) {
    return `global 的范围必须是 ${rule.scopes.join(' / ')} 之一，当前是 ${scope}`;
  }
  if (rule.scopeMustBeOwner) {
    if (!rules.owners[scope]) {
      return `范围 ${scope} 不在 ownership.json 的 owners 里`;
    }
    if (committer !== 'integration' && scope !== committer) {
      return `只能提交自己模块的改动：范围应写 ${committer}，当前是 ${scope}`;
    }
  }
  return null;
}

/**
 * 校验一批提交。返回问题列表。
 * 每条问题包含 commit 与原因；同时检查提交改动的文件是否越界。
 */
export function verifyCommits(commits, { committer, rules }) {
  const problems = [];
  for (const commit of commits) {
    const msgProblem = checkCommitMessage(commit.subject, { committer, rules });
    if (msgProblem) {
      problems.push({ commit, kind: 'message', msg: msgProblem });
    }
    const scope = scopeOf(commit.subject);
    const owner = scope ?? committer;
    const illegal = violationsFor(owner, commit.files, rules);
    if (illegal.length > 0) {
      problems.push({
        commit,
        kind: 'ownership',
        msg: `越界改动（${owner} 无权修改）：${illegal.slice(0, 5).join(', ')}${
          illegal.length > 5 ? ` 等 ${illegal.length} 个文件` : ''
        }`,
      });
    }
  }
  return problems;
}

export function scopeOf(subject) {
  const m = /^(module|global|fix)\(([a-z0-9_-]+)\):/.exec(subject ?? '');
  return m ? m[2] : null;
}

export function typeOf(subject) {
  const m = /^(module|global|fix)\(([a-z0-9_-]+)\):/.exec(subject ?? '');
  return m ? m[1] : null;
}
