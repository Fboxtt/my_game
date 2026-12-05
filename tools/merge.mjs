/**
 * 合并节点分支到 main，并逐个跑总测试。
 *
 * 流程（每个分支独立处理，互不影响）：
 *   1. 预检：越界改动、提交类型不合规 → 直接跳过该分支，不污染 main
 *   2. 合并：git merge --no-ff origin/agent/<名字>
 *   3. 依赖：package.json / package-lock.json 变了就先 npm install
 *   4. 总测试：node tools/check.mjs
 *   5. 失败 → 硬回滚到合并前的提交，继续处理下一个分支
 *
 * 用法：
 *   node tools/merge.mjs fire daynight     合并指定节点
 *   node tools/merge.mjs --all             合并所有待合并节点
 *   node tools/merge.mjs --all --batch     先全部合并再跑一次总测试，失败整体回滚
 *   node tools/merge.mjs --all --no-test   只做预检与合并，不跑测试
 *   node tools/merge.mjs --all --dry-run   只预检，不动任何东西
 */
import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import {
  ROOT,
  changedFiles,
  commitsBetween,
  currentBranch,
  git,
  hasRef,
  headCommit,
  isDirty,
  loadRules,
  log,
  npm,
  remoteAgentBranches,
  verifyCommits,
  violationsFor,
} from './lib.mjs';

const flags = new Set(process.argv.slice(2).filter((a) => a.startsWith('--')));
const names = process.argv.slice(2).filter((a) => !a.startsWith('--'));
const dryRun = flags.has('--dry-run');
const batch = flags.has('--batch');
const noTest = flags.has('--no-test');

function precheck(name, rules, base) {
  const branch = `${rules.branchPrefix}${name}`;
  const ref = `origin/${branch}`;
  if (!hasRef(ref)) return { ok: false, reason: `远端没有分支 ${ref}` };
  const files = changedFiles(base, ref);
  const commits = commitsBetween(base, ref);
  const illegal = violationsFor(name, files, rules);
  const commitProblems = verifyCommits(commits, { committer: name, rules });
  if (illegal.length > 0) {
    return { ok: false, reason: `越界改动 ${illegal.length} 个：${illegal.slice(0, 3).join(', ')}` };
  }
  if (commitProblems.length > 0) {
    return { ok: false, reason: `提交不合规：${commitProblems[0].commit.short} ${commitProblems[0].msg}` };
  }
  if (files.length === 0) return { ok: false, reason: '相对 main 没有改动，无需合并' };
  return { ok: true, ref, branch, files, commits };
}

function runCheck() {
  const args = ['tools/check.mjs'];
  if (noTest) args.push('--fast');
  const res = spawnSync(process.execPath, args, { cwd: ROOT, encoding: 'utf8', shell: false });
  return { ok: res.status === 0, out: `${res.stdout || ''}${res.stderr || ''}`.trim() };
}

export function mergeAll() {
  const rules = loadRules();
  const main = rules.mainBranch;

  if (currentBranch() !== main) {
    log(`  ✗ 请在 integration 副本的 ${main} 分支上运行（当前是 ${currentBranch()}）`);
    return { ok: false, merged: [], failed: [] };
  }
  if (isDirty()) {
    log('  ✗ 工作区有未提交改动，先提交或丢弃再合并');
    return { ok: false, merged: [], failed: [] };
  }

  log('  拉取远端…');
  git(['fetch', 'origin', '--prune'], { allowFail: true });
  const base = hasRef(`origin/${main}`) ? `origin/${main}` : main;

  let targets = names;
  if (flags.has('--all') || targets.length === 0) {
    targets = remoteAgentBranches(rules).map((b) => b.slice(rules.branchPrefix.length));
  }

  const merged = [];
  const failed = [];
  const skipped = [];

  // ---------- 预检 ----------
  log(`\n  预检（基准 ${base}）`);
  const candidates = [];
  for (const name of targets) {
    const res = precheck(name, rules, base);
    if (res.ok) {
      log(`  ✓ ${name.padEnd(12)} ${res.commits.length} 条提交，${res.files.length} 个文件`);
      candidates.push({ name, ...res });
    } else {
      log(`  ✗ ${name.padEnd(12)} ${res.reason}`);
      skipped.push({ name, reason: res.reason });
    }
  }

  if (dryRun) {
    log('\n  --dry-run：没有做任何改动。');
    return { ok: skipped.length === 0, merged, failed, skipped, dryRun: true };
  }
  if (candidates.length === 0) {
    log('\n  没有可合并的分支。');
    return { ok: skipped.length === 0, merged, failed, skipped };
  }

  // ---------- 批量模式 ----------
  if (batch) {
    const startHead = headCommit();
    let conflict = null;
    for (const c of candidates) {
      const res = git(['merge', '--no-ff', '--no-edit', '-m', `merge(${c.name}): 合入 ${c.branch}`, c.ref], {
        allowFail: true,
      });
      if (!res.ok) {
        conflict = c.name;
        log(`  ✗ ${c.name} 合并冲突：${(res.err || res.out).split('\n')[0]}`);
        break;
      }
      log(`  ✓ ${c.name} 已合并`);
    }
    if (conflict) {
      git(['merge', '--abort'], { allowFail: true });
      git(['reset', '--hard', startHead]);
      log(`  已整体回滚到 ${startHead.slice(0, 7)}`);
      return { ok: false, merged: [], failed: [{ name: conflict, reason: '合并冲突' }], skipped };
    }
    if (npm(['install', '--no-audit', '--no-fund']).ok === false) {
      log('  ! npm install 失败，继续跑测试定位问题');
    }
    log('\n  跑总测试…');
    const check = runCheck();
    if (!check.ok) {
      log(check.out.split('\n').slice(-25).join('\n'));
      git(['reset', '--hard', startHead]);
      log(`  ✗ 总测试失败，已整体回滚到 ${startHead.slice(0, 7)}`);
      return { ok: false, merged: [], failed: [{ name: '全部', reason: '总测试失败' }], skipped };
    }
    log('  ✓ 总测试通过');
    for (const c of candidates) merged.push(c.name);
    return { ok: true, merged, failed, skipped };
  }

  // ---------- 逐个模式 ----------
  for (const c of candidates) {
    const before = headCommit();
    const mergeRes = git(
      ['merge', '--no-ff', '--no-edit', '-m', `merge(${c.name}): 合入 ${c.branch}`, c.ref],
      { allowFail: true }
    );
    if (!mergeRes.ok) {
      log(`  ✗ ${c.name} 合并冲突，已放弃`);
      git(['merge', '--abort'], { allowFail: true });
      git(['reset', '--hard', before]);
      failed.push({ name: c.name, reason: '合并冲突' });
      continue;
    }

    if (c.files.some((f) => f === 'package.json' || f === 'package-lock.json')) {
      log(`  ${c.name} 改了依赖，先 npm install`);
      npm(['install', '--no-audit', '--no-fund']);
    }

    const check = runCheck();
    if (!check.ok) {
      log(`  ✗ ${c.name} 合入后总测试失败，已回滚：`);
      log(check.out.split('\n').slice(-20).join('\n'));
      git(['reset', '--hard', before]);
      failed.push({ name: c.name, reason: '总测试失败' });
      continue;
    }
    log(`  ✓ ${c.name} 合入并通过总测试`);
    merged.push(c.name);
  }

  return { ok: failed.length === 0, merged, failed, skipped };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const res = mergeAll();
  log('\n  ── 合并结果 ──');
  log(`  已合并：${res.merged.join(', ') || '（无）'}`);
  if (res.failed.length) log(`  失败：${res.failed.map((f) => `${f.name}（${f.reason}）`).join(', ')}`);
  if (res.skipped?.length) log(`  跳过：${res.skipped.map((f) => `${f.name}（${f.reason}）`).join(', ')}`);
  if (res.merged.length) log('\n  下一步：npm run publish   把 main 推到远端');
  log('');
  process.exit(res.ok ? 0 : 1);
}
