/**
 * 同步：把各节点的最新提交抓到总控本地，让 status / merge 看得到。
 *
 * 两个来源：
 *   1. 本机副本目录（workspace.json 里登记的）→ refs/nodes/<名字>，快、不需要网络
 *   2. 远端 origin/agent/*（节点 push 之后）→ 兜底，跨机器协同时用
 *
 * 用法：node tools/sync.mjs [--pull] [--no-remote]
 *   --pull       顺便把本地 main 快进到 origin/main
 *   --no-remote  只抓本机节点，不访问远端
 */
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import {
  CONTAINER,
  ROOT,
  currentBranch,
  git,
  hasRef,
  isDirty,
  loadRules,
  loadWorkspace,
  log,
  remoteAgentBranches,
} from './lib.mjs';

export function sync({ pull = false, remote = true, cwd = ROOT } = {}) {
  const rules = loadRules(cwd);
  const workspace = loadWorkspace();
  const fetched = [];

  // 1. 本机节点
  for (const agent of workspace?.agents ?? []) {
    const dir = join(CONTAINER, agent.path);
    if (!existsSync(join(dir, '.git'))) continue;
    const branch = agent.branch ?? `${rules.branchPrefix}${agent.name}`;
    const hasBranch = git(['rev-parse', '--verify', '--quiet', branch], { cwd: dir, allowFail: true }).ok;
    if (!hasBranch) {
      log(`  ! ${agent.name}：节点里还没有分支 ${branch}`);
      continue;
    }
    const res = git(['fetch', dir, `+${branch}:refs/nodes/${agent.name}`], { cwd, allowFail: true });
    if (res.ok) {
      const ahead = git(['rev-list', '--count', `HEAD..refs/nodes/${agent.name}`], {
        cwd,
        allowFail: true,
      }).out;
      log(`  ✓ ${agent.name.padEnd(12)} 本机副本 → refs/nodes/${agent.name}（领先 ${ahead || 0} 条提交）`);
      fetched.push(agent.name);
    } else {
      log(`  ! ${agent.name} 抓取失败：${res.err || res.out}`);
    }
  }

  // 2. 远端
  if (remote) {
    log('  拉取远端…');
    const res = git(['fetch', 'origin', '--prune'], { cwd, allowFail: true });
    if (!res.ok) {
      log(`  ! 远端拉取失败（可忽略，本机节点已可用）：${(res.err || res.out).split('\n')[0]}`);
    } else {
      const branches = remoteAgentBranches(rules, cwd);
      log(`  ✓ 远端 agent 分支 ${branches.length} 个：${branches.join(', ') || '（无）'}`);
    }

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
  }

  return { ok: true, fetched };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { ok } = sync({
    pull: process.argv.includes('--pull'),
    remote: !process.argv.includes('--no-remote'),
  });
  process.exit(ok ? 0 : 1);
}
