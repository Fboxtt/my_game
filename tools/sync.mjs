/**
 * 同步远端：拉取所有分支的最新引用，让 status / merge 看到各 AI 的最新提交。
 *
 * 用法：node tools/sync.mjs [--pull]
 *   --pull  顺便把本地 main 快进到 origin/main（只在 integration 副本里有意义）
 */
import { pathToFileURL } from 'node:url';
import { ROOT, currentBranch, git, hasRef, isDirty, loadRules, log, remoteAgentBranches } from './lib.mjs';

export function sync({ pull = false, cwd = ROOT } = {}) {
  const rules = loadRules(cwd);
  log('  拉取远端…');
  const res = git(['fetch', 'origin', '--prune'], { cwd, allowFail: true });
  if (!res.ok) {
    log(`  ! fetch 失败：${res.err || res.out}`);
    return { ok: false, branches: [] };
  }

  const branches = remoteAgentBranches(rules, cwd);
  log(`  远端 agent 分支 ${branches.length} 个：${branches.join(', ') || '（无）'}`);

  if (pull) {
    if (currentBranch(cwd) !== rules.mainBranch) {
      log(`  ! 当前不在 ${rules.mainBranch}，跳过 pull`);
    } else if (isDirty(cwd)) {
      log('  ! 工作区有未提交改动，跳过 pull');
    } else if (!hasRef(`origin/${rules.mainBranch}`, cwd)) {
      log(`  ! 远端还没有 ${rules.mainBranch}`);
    } else {
      const ff = git(['merge', '--ff-only', `origin/${rules.mainBranch}`], { cwd, allowFail: true });
      log(ff.ok ? `  ✓ 本地 ${rules.mainBranch} 已快进到最新` : `  ! 快进失败：${ff.err || ff.out}`);
    }
  }

  return { ok: true, branches };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { ok } = sync({ pull: process.argv.includes('--pull') });
  process.exit(ok ? 0 : 1);
}
