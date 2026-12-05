/**
 * 提交规范校验。
 *
 * 每条提交必须标注类型：module(模块) / fix(模块) / global(范围)，
 * 并且只能改自己所有权范围内的文件。总控合并前会跑一遍。
 *
 * 用法：
 *   node tools/verify-commits.mjs                      # 校验当前分支相对 origin/main 的提交
 *   node tools/verify-commits.mjs --branch agent/fire  # 校验指定分支
 *   node tools/verify-commits.mjs --base main --head agent/fire
 */
import { pathToFileURL } from 'node:url';
import {
  ROOT,
  branchAgent,
  commitsBetween,
  currentBranch,
  hasRef,
  loadRules,
  log,
  verifyCommits,
} from './lib.mjs';

export function collectCommitProblems({ base, head, cwd = ROOT }) {
  const rules = loadRules(cwd);
  // HEAD 要解析成真实分支名，否则会被当成总控身份
  const headName = head === 'HEAD' ? currentBranch(cwd) : head;
  const committer = branchAgent(headName, rules);
  const commits = commitsBetween(base, head, cwd);
  const problems = verifyCommits(commits, { committer, rules });
  return { committer, commits, problems, rules };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const args = process.argv.slice(2);
  const pick = (flag, fallback) => {
    const i = args.indexOf(flag);
    return i >= 0 ? args[i + 1] : fallback;
  };
  const base = pick('--base', hasRef('origin/main') ? 'origin/main' : 'main');
  const head = pick('--head', pick('--branch', 'HEAD'));

  if (!hasRef(base) || !hasRef(head)) {
    log(`  ! 找不到引用：base=${base} head=${head}，跳过提交校验`);
    process.exit(0);
  }

  const { committer, commits, problems } = collectCommitProblems({ base, head });
  log(`  提交者身份：${committer}    范围：${base}..${head}    提交 ${commits.length} 条`);
  for (const c of commits) log(`    ${c.short}  ${c.subject}`);

  if (problems.length === 0) {
    log('  ✓ 提交类型与改动范围全部合规\n');
    process.exit(0);
  }
  log(`  ✗ 共 ${problems.length} 个问题：`);
  for (const p of problems) {
    log(`   - ${p.commit.short} [${p.kind}] ${p.msg}`);
    log(`     ${p.commit.subject}`);
  }
  log('\n  提交格式：module(模块名): 描述 / fix(模块名): 描述 / global(范围): 描述\n');
  process.exit(1);
}
