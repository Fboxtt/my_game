/**
 * 把 main 推到远端，让所有节点都能拉到合并后的结果。
 *
 * 用法：node tools/publish.mjs [--tag v0.1.0]
 */
import { pathToFileURL } from 'node:url';
import { ROOT, currentBranch, git, isDirty, loadRules, log } from './lib.mjs';

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const rules = loadRules();
  const main = rules.mainBranch;
  const args = process.argv.slice(2);
  const tagIdx = args.indexOf('--tag');
  const tag = tagIdx >= 0 ? args[tagIdx + 1] : null;

  if (currentBranch() !== main) {
    log(`  ✗ 只能在 ${main} 上发布（当前是 ${currentBranch()}）`);
    process.exit(1);
  }
  if (isDirty()) {
    log('  ✗ 工作区有未提交改动，先提交');
    process.exit(1);
  }

  const push = git(['push', 'origin', main], { allowFail: true });
  if (!push.ok) {
    log(`  ✗ 推送失败：\n${push.err || push.out}`);
    log('\n  常见原因：远端有新的提交（先 git pull --rebase）或没有推送权限。');
    process.exit(1);
  }
  log(`  ✓ 已推送 ${main}`);

  if (tag) {
    const t = git(['tag', '-a', tag, '-m', `release ${tag}`], { allowFail: true });
    if (!t.ok) {
      log(`  ! 打标签失败：${t.err || t.out}`);
    } else {
      const tp = git(['push', 'origin', tag], { allowFail: true });
      log(tp.ok ? `  ✓ 已推送标签 ${tag}` : `  ! 标签推送失败：${tp.err || tp.out}`);
    }
  }

  log('\n  各节点同步：cd ../ai-<名字> && git pull --rebase origin main\n');
}
