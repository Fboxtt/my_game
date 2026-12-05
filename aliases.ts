import { existsSync, readdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

/** 仓库根目录。任何副本里这个路径都指向自己的根。 */
export const repoRoot = resolve(fileURLToPath(new URL('.', import.meta.url)));

/** 固定存在的包。新增这类包时在这里登记一行。 */
const FIXED: Record<string, string> = {
  contracts: 'contracts',
  core: 'core',
  data: 'data',
  assets: 'assets',
  render: 'render',
};

/**
 * 自动扫描模块目录，生成 `@game/<名字>` → 源码入口 的映射。
 * 新增一个模块只要建好 `modules/<名字>/src/index.ts`，测试和构建立刻认得，
 * 不需要手动维护别名表。
 */
function scan(): Record<string, string> {
  const map: Record<string, string> = {};

  for (const [name, dir] of Object.entries(FIXED)) {
    const entry = join(repoRoot, dir, 'src', 'index.ts');
    if (existsSync(entry)) map[`@game/${name}`] = entry;
  }

  const modulesDir = join(repoRoot, 'modules');
  if (existsSync(modulesDir)) {
    for (const entry of readdirSync(modulesDir, { withFileTypes: true })) {
      if (!entry.isDirectory()) continue;
      const index = join(modulesDir, entry.name, 'src', 'index.ts');
      if (existsSync(index)) map[`@game/${entry.name}`] = index;
    }
  }

  return map;
}

export const aliases: Record<string, string> = scan();
