/**
 * 所有权自检：当前副本有没有改到不属于自己的路径。
 *
 * 检查范围 = 已提交的改动（相对 origin/main）+ 工作区里未提交的改动。
 * 每个 AI 提交前跑一遍，越界就地修掉，不用等到总控合并时被拒。
 *
 * 用法：node tools/check-ownership.mjs [--base origin/main]
 */
import { pathToFileURL } from 'node:url';
import {
  ROOT,
  agentIdentity,
  changedFiles,
  currentBranch,
  git,
  hasRef,
  isGenerated,
  loadRules,
  log,
  mainRef,
  violationsFor,
} from './lib.mjs';

export function workingTreeFiles(cwd = ROOT, rules = loadRules(cwd)) {
  const res = git(['status', '--porcelain'], { cwd, allowFail: true });
  if (!res.ok) return [];
  return res.out
    .split('\n')
    .map((line) => line.slice(3).trim())
    .filter(Boolean)
    // 重命名写法 "a -> b" 取后者
    .map((p) => (p.includes(' -> ') ? p.split(' -> ')[1] : p))
    // 工具生成的文件（lock 等）不算越界
    .filter((p) => !isGenerated(p, rules));
}

/** 相对 base 的全部改动文件（已提交 + 未提交）。 */
export function pendingFiles({ base, cwd = ROOT }) {
  const committed = hasRef(base, cwd) ? changedFiles(base, 'HEAD', cwd) : [];
  const dirty = workingTreeFiles(cwd);
  return [...new Set([...committed, ...dirty])];
}

export function collectOwnershipProblems({ base, cwd = ROOT }) {
  const rules = loadRules(cwd);
  const agent = agentIdentity(cwd);
  const files = pendingFiles({ base, cwd });
  const illegal = violationsFor(agent, files, rules);
  return { agent, files, illegal, rules };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const baseIdx = args.indexOf('--base');
  const rules = loadRules();
  const base = baseIdx >= 0 ? args[baseIdx + 1] : mainRef(rules);

  const { agent, files, illegal } = collectOwnershipProblems({ base });
  log(`  身份：${agent}    分支：${currentBranch()}    对比基准：${base}`);
  log(`  改动文件 ${files.length} 个`);
  if (illegal.length === 0) {
    log('  ✓ 没有越界改动\n');
    process.exit(0);
  }
  log(`  ✗ 越界改动 ${illegal.length} 个（${agent} 无权修改）：`);
  for (const f of illegal) log(`   - ${f}`);
  log('\n  处理方式：把这些改动挪回自己的目录；确实需要改别人的路径，写 proposals/ 提案。\n');
  process.exit(1);
}
