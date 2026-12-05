/**
 * 全量校验。任何 AI 提交前、合并前后都要跑。
 *
 *   1. 所有权    当前副本有没有改到不属于自己的路径
 *   2. 提交规范  提交类型标注与改动范围是否合规
 *   3. 架构边界  模块之间有没有非法引用
 *   4. 契约      版本兼容、模块是否带说明与自测
 *   5. 事件图谱  有没有死监听、空事件、没人注册的服务
 *   6. 资产数据  数据层引用的资产是否都已登记、模型文件是否就位
 *   7. 类型检查  tsc --noEmit
 *   8. 测试      全仓 vitest
 *
 * 用法：
 *   node tools/check.mjs                 全量
 *   node tools/check.mjs --fast          跳过类型检查与测试
 *   node tools/check.mjs --module fire   只跑某个模块的测试（配合 --fast 之外的默认行为）
 *   node tools/check.mjs --no-git        跳过所有权与提交规范（无 git 环境时用）
 */
import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { ROOT, agentIdentity, currentBranch, hasRef, isDirty, loadRules, log, npm, section } from './lib.mjs';
import { collectBoundaryProblems } from './checks/boundaries.mjs';
import { collectContractProblems } from './checks/contracts.mjs';
import { collectAssetProblems } from './checks/assets.mjs';
import { collectEventGraph } from './checks/events.mjs';
import { collectOwnershipProblems } from './check-ownership.mjs';
import { collectCommitProblems } from './verify-commits.mjs';

const args = process.argv.slice(2);
const fast = args.includes('--fast');
const noGit = args.includes('--no-git');
const moduleIdx = args.indexOf('--module');
const onlyModule = moduleIdx >= 0 ? args[moduleIdx + 1] : null;

const problems = [];
const warnings = [];
function fail(where, msg) {
  problems.push({ where, msg });
  log(`  ✗ [${where}] ${msg.split('\n')[0]}`);
}
function note(where, msg) {
  warnings.push({ where, msg });
  log(`  ! [${where}] ${msg}`);
}

// ---------- 1. 所有权 ----------
if (!noGit) {
  section('1. 所有权');
  const base = hasRef('origin/main') ? 'origin/main' : 'main';
  const { agent, files, illegal } = collectOwnershipProblems({ base });
  log(`  身份 ${agent}，分支 ${currentBranch()}，相对 ${base} 改动 ${files.length} 个文件`);
  if (illegal.length === 0) log('  ✓ 没有越界改动');
  else for (const f of illegal) fail(agent, `越界改动：${f}`);
} else {
  section('1. 所有权（已跳过）');
}

// ---------- 2. 提交规范 ----------
if (!noGit) {
  section('2. 提交规范');
  const base = hasRef('origin/main') ? 'origin/main' : 'main';
  const branch = currentBranch();
  if (!hasRef(base) || branch === 'main') {
    log('  （在 main 上或找不到基准，跳过）');
  } else {
    const { commits, problems: commitProblems } = collectCommitProblems({ base, head: 'HEAD' });
    if (commits.length === 0) log('  （没有待校验的提交）');
    else if (commitProblems.length === 0) log(`  ✓ ${commits.length} 条提交全部合规`);
    for (const p of commitProblems) {
      fail(p.commit.short, `${p.kind === 'message' ? '提交格式' : '改动范围'}：${p.msg}`);
    }
  }
} else {
  section('2. 提交规范（已跳过）');
}

// ---------- 3. 架构边界 ----------
section('3. 架构边界');
{
  const { problems: found, scanned } = collectBoundaryProblems();
  if (found.length === 0) log(`  ✓ 扫描 ${scanned} 个源文件，无越界引用`);
  for (const p of found) fail(p.where, p.msg);
}

// ---------- 4. 契约 ----------
section('4. 契约与模块规整度');
{
  const { problems: found, info, version } = collectContractProblems();
  log(`  契约版本 ${version}`);
  if (found.length === 0) log(`  ✓ ${info.length} 项声明全部兼容，模块说明与自测齐全`);
  for (const p of found) fail(p.where, p.msg);
}

// ---------- 5. 事件图谱 ----------
section('5. 事件与服务图谱');
{
  const { events, services, problems: found, warnings: foundWarn } = collectEventGraph();
  const live = events.filter((e) => e.emitters.length > 0 && e.subscribers.length > 0).length;
  log(`  事件 ${events.length} 个（${live} 个已接通），服务 ${services.length} 个`);
  if (found.length === 0) log('  ✓ 没有死监听与缺失的服务');
  for (const p of found) fail(p.where, p.msg);
  for (const w of foundWarn) note(w.where, w.msg);
}

// ---------- 6. 资产与数据 ----------
section('6. 资产与数据引用');
{
  const { problems: found, warnings: foundWarn, stats } = collectAssetProblems();
  log(
    `  清单 ${stats.assets} 个资产（${stats.withModel} 个有真实模型），数据层引用 ${stats.referenced} 个`
  );
  if (found.length === 0) log('  ✓ 引用全部登记，模型文件齐全');
  for (const p of found) fail(p.where, p.msg);
  for (const w of foundWarn) note('assets', w);
}

// ---------- 7. 类型检查 ----------
if (!fast) {
  section('7. 类型检查');
  const res = npm(['exec', '--', 'tsc', '--noEmit', '--pretty', 'false']);
  if (res.ok) log('  ✓ 通过');
  else fail('tsc', (res.out || res.err).split('\n').slice(0, 25).join('\n    '));
} else {
  section('7. 类型检查（已跳过，--fast）');
}

// ---------- 8. 测试 ----------
if (!fast) {
  section('8. 测试');
  const vitestArgs = ['exec', '--', 'vitest', 'run', '--reporter=basic'];
  if (onlyModule) vitestArgs.push(`modules/${onlyModule}`);
  const res = npm(vitestArgs);
  if (res.ok) log(onlyModule ? `  ✓ 模块 ${onlyModule} 测试通过` : '  ✓ 全部通过');
  else fail('vitest', (res.out || res.err).split('\n').slice(-30).join('\n    '));
} else {
  section('8. 测试（已跳过，--fast）');
}

// ---------- 汇总 ----------
section('结果');
for (const w of warnings) log(`  ! [${w.where}] ${w.msg}`);
if (problems.length === 0) {
  log('  全部通过，可以提交或合并。\n');
  process.exit(0);
}
log(`  共 ${problems.length} 个问题：\n`);
for (const p of problems) log(`   - [${p.where}] ${p.msg.split('\n')[0]}`);
log('\n  修复后重跑：npm run check\n');
process.exit(1);
