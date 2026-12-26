import { tmpdir } from 'node:os';
import path from 'node:path';
import { defineConfig } from 'vitest/config';
// Mellemlageret uden for repoet; ellers opstår der en node_modules-mappe her.
export default defineConfig({ cacheDir: path.join(tmpdir(), 'daa-maal-vitest') });
