// Siderne med den store prøvebase: 4.800 opdigtede personer i en rigtig, lokal database (tools/proevebase/README.md). Kører ikke i CI.
//   ../tools/proevebase/proevebase.sh start && npx playwright test -c playwright.proevebase.config.ts
import { defineConfig } from '@playwright/test';
import basis from './playwright.config';

const port = Number(process.env.PLAYWRIGHT_PORT ?? 5283);
const baseURL = `http://localhost:${port}`;

export default defineConfig({
  ...basis,
  testDir: './e2e/proevebase',
  testIgnore: [],
  retries: 0,
  timeout: 60_000,
  use: { ...basis.use, baseURL },
  webServer: {
    command: `npm run dev -- --port ${port} --strictPort`,
    url: baseURL,
    reuseExistingServer: false,
    env: { VITE_SUPABASE_URL: 'http://localhost:54321', VITE_SUPABASE_ANON_KEY: 'proeve' },
  },
});
