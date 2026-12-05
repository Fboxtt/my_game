import { defineConfig } from 'vitest/config';
import { aliases } from './aliases';

/**
 * 全仓唯一的测试配置。所有副本共用这一份，所以「只跑某个模块的测试」
 * 只是加一个路径过滤：npx vitest run modules/fire
 */
export default defineConfig({
  resolve: { alias: aliases },
  test: {
    include: [
      'tests/**/*.test.ts',
      'core/tests/**/*.test.ts',
      'modules/*/tests/**/*.test.ts',
    ],
    environment: 'node',
  },
});
