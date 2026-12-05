import { defineConfig } from 'vite';
import { aliases } from '../aliases';

/**
 * 入口的构建配置。别名表由 aliases.ts 自动扫描生成，
 * 新增模块不需要在这里加任何东西。
 */
export default defineConfig({
  root: __dirname,
  resolve: { alias: aliases },
  server: { port: 5173, open: false },
  build: { outDir: 'dist', emptyOutDir: true, chunkSizeWarningLimit: 1200 },
});
