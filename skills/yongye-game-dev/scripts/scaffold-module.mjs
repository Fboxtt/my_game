#!/usr/bin/env node
/**
 * 新模块脚手架。
 *
 * 生成一个符合仓库约定的模块骨架：唯一出口 index.ts、实现、自测、MODULE.md、package.json。
 * 别名表和测试配置都是自动扫描的，所以生成完立刻能跑。
 *
 * 用法（在仓库根目录执行）：
 *   node skills/yongye-game-dev/scripts/scaffold-module.mjs <名字> "<一句话职责>"
 *   node skills/yongye-game-dev/scripts/scaffold-module.mjs waves "诡潮波次调度与刷怪"
 *   加 --register 顺带在 ownership.json 登记所有权（只有总控该用）
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '../../..');
const args = process.argv.slice(2);
const register = args.includes('--register');
const positional = args.filter((a) => !a.startsWith('--'));
const name = positional[0];
const summary = positional[1] ?? '（待补充：一句话说明这个模块负责什么）';

function fail(msg) {
  process.stdout.write(`  ✗ ${msg}\n`);
  process.exit(1);
}

if (!name) {
  fail('用法：node scaffold-module.mjs <名字> "<一句话职责>" [--register]');
}
if (!/^[a-z][a-z0-9_-]*$/.test(name)) {
  fail('名字只能是小写字母、数字、下划线、连字符，且以字母开头');
}

const dir = join(repoRoot, 'modules', name);
if (existsSync(dir)) fail(`modules/${name} 已存在`);

const pascal = name
  .split(/[-_]/)
  .map((part) => part.charAt(0).toUpperCase() + part.slice(1))
  .join('');
const factory = `create${pascal}Module`;

let contractVersion = '1.0.0';
try {
  contractVersion = JSON.parse(readFileSync(join(repoRoot, 'contracts/package.json'), 'utf8')).version;
} catch {
  // 读不到就用默认值
}

const files = {
  [`modules/${name}/src/index.ts`]: `export { ${factory} } from './${name}';\n`,

  [`modules/${name}/src/${name}.ts`]: `import type { GameModule } from '@game/contracts';

/**
 * ${summary}
 *
 * 规则：只订阅事件、只读世界状态；跨模块通信只走事件或契约里登记的服务。
 */
export function ${factory}(): GameModule {
  return {
    name: '${name}',

    init(ctx) {
      // 订阅事件：ctx.bus.on('事件名', (e) => { ... })
      // 注册服务：ctx.services.register('服务名', 实现)
      void ctx;
    },

    tick(dt) {
      // 固定步长推进，dt 单位秒
      void dt;
    },
  };
}
`,

  [`modules/${name}/tests/${name}.test.ts`]: `import { describe, expect, it } from 'vitest';
import { Clock, Game, Rng } from '@game/core';
import type { IDataAccess } from '@game/contracts';
import { ${factory} } from '../src';

function makeData(): IDataAccess {
  return {
    buildings: {},
    monsters: {},
    items: {},
    map: {
      id: 'test',
      name: '测试地图',
      cellSize: 1,
      legend: { '.': { tile: 'wasteland', assetId: 'tile_wasteland', height: 0, walkable: true } },
      rows: ['...', '...', '...'],
    },
    config: {
      daynight: { dayLength: 120, duskStart: 0.5, nightStart: 0.6, dawnStart: 0.95 },
      economy: {
        startGuishi: 10,
        trap: {
          cost: 3,
          durability: 5,
          minBiteDelay: 6,
          maxBiteDelay: 14,
          maxWait: 30,
          reelTime: 1.5,
          minThrowDistance: 1,
          maxThrowDistance: 8,
        },
        trappable: ['monkey_ghost'],
      },
    },
  };
}

function makeGame() {
  const data = makeData();
  const game = new Game({
    modules: [${factory}()],
    ctx: { data, clock: new Clock(data.config.daynight.dayLength), rng: new Rng(1) },
  });
  game.start();
  return game;
}

describe('${name} 模块', () => {
  it('能初始化并推进', () => {
    const game = makeGame();
    expect(() => game.step(0.1)).not.toThrow();
  });

  it('相同输入产生相同结果（确定性）', () => {
    const run = () => {
      const game = makeGame();
      for (let i = 0; i < 10; i += 1) game.step(0.5);
      return game.clock.t;
    };
    expect(run()).toBe(run());
  });
});
`,

  [`modules/${name}/package.json`]: `${JSON.stringify(
    {
      name: `@game/${name}`,
      version: '1.0.0',
      private: true,
      type: 'module',
      description: summary,
      main: './src/index.ts',
      types: './src/index.ts',
      exports: { '.': './src/index.ts' },
      scripts: { test: `vitest run --root ../.. modules/${name}` },
      dependencies: { '@game/contracts': '*', '@game/core': '*' },
      peerDependencies: { '@game/contracts': `^${contractVersion}` },
    },
    null,
    2
  )}\n`,

  [`modules/${name}/MODULE.md`]: `# ${name} 模块

> 负责人：节点 \`${name}\`（分支 \`agent/${name}\`，可改路径 \`modules/${name}/**\`）

## 职责

${summary}

## 对外接口

- **订阅事件**：（待补充）
- **发出事件**：（待补充）
- **注册服务**：（待补充，没有就写「不注册服务」）

## 数据依赖

（待补充：读 \`ctx.data\` 的哪些表、哪些配置）

## 常见改动位置

| 想改什么 | 改哪里 |
|---|---|
| 核心逻辑 | \`src/${name}.ts\` |
| 数值与内容 | \`data/\` 下对应 JSON（归 \`data\` 节点，改动要提申请） |

## 边界（机器会检查，不要越过）

- 只改 \`modules/${name}/**\`。越界改动会被 \`npm run check\` 拦下，总控也不会合并。
- 不 import 其他模块，跨模块只走事件或契约里登记的服务。
- 数值属于数据层，不在这里写死。
- 需要改 \`contracts/\`、\`core/\`、\`data/\`、\`assets/\` 或别的模块时，写 \`proposals/<日期>-${name}-<主题>.md\` 交给总控。

## 验证

\`\`\`bash
npx vitest run modules/${name}   # 只跑本模块
npm run check                   # 提交前全量校验
\`\`\`

## 提交

\`\`\`bash
git commit -m "module(${name}): 描述"   # 模块修改
git commit -m "fix(${name}): 描述"      # 修 bug
\`\`\`
`,
};

for (const [rel, content] of Object.entries(files)) {
  const abs = join(repoRoot, rel);
  mkdirSync(dirname(abs), { recursive: true });
  writeFileSync(abs, content, 'utf8');
  process.stdout.write(`  ✓ ${rel}\n`);
}

if (register) {
  const ownPath = join(repoRoot, 'ownership.json');
  const rules = JSON.parse(readFileSync(ownPath, 'utf8'));
  rules.owners[name] = [`modules/${name}/**`];
  writeFileSync(ownPath, `${JSON.stringify(rules, null, 2)}\n`, 'utf8');
  process.stdout.write(`  ✓ ownership.json 已登记 ${name} → modules/${name}/**\n`);
  process.stdout.write('    记得提交：git add ownership.json && git commit -m "global(config): 登记节点 ' + name + '"\n');
}

process.stdout.write(`\n  模块 ${name} 已就绪。接下来：\n`);
process.stdout.write(`    1. npm ci                           建立 @game/${name} 软链（不跑这步 tsc 会报找不到模块）\n`);
process.stdout.write(`    2. 在 modules/${name}/MODULE.md 补全对外接口与数据依赖\n`);
process.stdout.write(`    3. npx vitest run modules/${name}   确认骨架自测通过\n`);
process.stdout.write(`    4. npm run check                    全量校验\n`);
if (!register) {
  process.stdout.write(`    4. 让总控在 ownership.json 登记 ${name} 的所有权（或加 --register 重跑）\n`);
}
process.stdout.write('\n');
