import { defineConfig } from 'vitest/config';
// testTimeout: standarden på 5 s overskrides af rene beregninger, når maskinen er travl, og så er en rigtig test rød (R38-35).
export default defineConfig({ test: { globals: true, environment: 'node', testTimeout: 20000 } });
