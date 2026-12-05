/**
 * 节点状态总览：每个 AI 节点领先 main 多少、改了哪些文件、有没有越界、
 * 提交类型是否合规、和其他分支有没有文件重叠（合并冲突风险）。
 *
 * 节点来源：本机副本目录（refs/nodes/*）与远端分支（origin/agent/*），
 * 先跑 npm run sync 把两边都抓下来。
 *
 * 用法：node tools/status.mjs [--json]
 */
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import {
  CONTAINER,
  ROOT,
  changedFiles,
  commitsBetween,
  countCommits,
  git,
  knownNodes,
  loadRules,
  loadWorkspace,
  log,
  nodeRef,
  verifyCommits,
  violationsFor,
} from './lib.mjs';

export { loadWorkspace };

export function collectStatus({ cwd = ROOT } = {}) {
  const rules = loadRules(cwd);
  const base = rules.mainBranch;
  const workspace = loadWorkspace();

  const nodes = [];
  for (const name of knownNodes(rules, cwd)) {
    const ref = nodeRef(name, rules, cwd);
    const branch = `${rules.branchPrefix}${name}`;
    const entry = workspace?.agents?.find((a) => a.name === name);
    const abs = entry ? join(CONTAINER, entry.path) : null;
    const localExists = abs ? existsSync(abs) : false;

    // 既没有分支也没有本机副本的节点直接不显示
    if (!ref && !localExists) continue;

    if (!ref) {
      nodes.push({
        name,
        branch,
        ref: null,
        ahead: 0,
        files: [],
        commits: [],
        lastCommit: null,
        violations: [],
        commitProblems: [],
        localPath: abs,
        localExists: abs ? existsSync(abs) : false,
        status: 'idle',
        note: '还没有提交过',
      });
      continue;
    }

    const files = changedFiles(base, ref, cwd);
    const commits = commitsBetween(base, ref, cwd);
    const illegal = violationsFor(name, files, rules);
    const commitProblems = verifyCommits(commits, { committer: name, rules });
    const last = commits[0];

    nodes.push({
      name,
      branch,
      ref,
      ahead: countCommits(base, ref, cwd),
      files,
      commits: commits.map((c) => ({ short: c.short, subject: c.subject, date: c.date })),
      lastCommit: last
        ? { short: last.short, subject: last.subject, date: last.date, author: last.author }
        : null,
      violations: illegal,
      commitProblems: commitProblems.map((p) => ({ commit: p.commit.short, kind: p.kind, msg: p.msg })),
      localPath: abs,
      localExists: abs ? existsSync(abs) : false,
      status: illegal.length > 0 || commitProblems.length > 0 ? 'blocked' : files.length > 0 ? 'ready' : 'idle',
    });
  }

  // 文件重叠：两个分支改了同一个文件，合并时可能冲突
  const overlap = [];
  const byFile = new Map();
  for (const node of nodes) {
    for (const file of node.files) {
      if (!byFile.has(file)) byFile.set(file, []);
      byFile.get(file).push(node.name);
    }
  }
  for (const [file, owners] of byFile) {
    if (owners.length > 1) overlap.push({ file, branches: owners });
  }

  const mainInfo = git(['log', '-1', '--format=%h %s (%an, %ar)'], { cwd, allowFail: true }).out;

  return { base, nodes, overlap, mainInfo, workspace };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { base, nodes, overlap, mainInfo } = collectStatus();
  log(`\n  main：${mainInfo}`);
  log(`  对比基准：${base}（本机 main）\n`);

  if (nodes.length === 0) {
    log('  还没有任何节点。');
    log('  新建节点：npm run new-agent -- <名字>\n');
    process.exit(0);
  }

  log('  节点          领先  文件  越界  提交问题  状态');
  log('  ' + '─'.repeat(52));
  for (const n of nodes) {
    const status = { ready: '待合并', blocked: '被拦下', idle: '无改动' }[n.status];
    log(
      `  ${n.name.padEnd(12)}  ${String(n.ahead).padStart(3)}  ${String(n.files.length).padStart(4)}  ${String(
        n.violations.length
      ).padStart(4)}  ${String(n.commitProblems.length).padStart(8)}  ${status}`
    );
    if (n.lastCommit) log(`      ${n.lastCommit.short} ${n.lastCommit.subject}`);
    if (n.note) log(`      （${n.note}）`);
    for (const v of n.violations.slice(0, 3)) log(`      ✗ 越界：${v}`);
    for (const p of n.commitProblems.slice(0, 3)) log(`      ✗ ${p.commit} ${p.msg}`);
  }

  if (overlap.length > 0) {
    log('\n  文件重叠（合并可能冲突）：');
    for (const o of overlap) log(`   - ${o.file}  ←  ${o.branches.join(' / ')}`);
  }

  const ready = nodes.filter((n) => n.status === 'ready').map((n) => n.name);
  const blocked = nodes.filter((n) => n.status === 'blocked').map((n) => n.name);
  log('');
  if (ready.length) log(`  可合并：npm run merge -- ${ready.join(' ')}`);
  if (blocked.length) log(`  需先修复：${blocked.join(', ')}`);
  log('');
}
