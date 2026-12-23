// Browsertest mod den BYGGEDE udgave (#622 trin 4): filerne hedder og hentes som på hjemmesiden. Kører ikke i CI.
//   VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test -c playwright.byg.config.ts
import { defineConfig } from '@playwright/test';
import basis from './playwright.config';

const port = Number(process.env.PLAYWRIGHT_PORT ?? 4173);
const baseURL = `http://localhost:${port}`;

export default defineConfig({
  ...basis,
  testDir: './e2e/byg',
  testIgnore: [],
  use: { ...basis.use, baseURL },
  webServer: { command: `npm run build && npx vite preview --port ${port} --strictPort`, url: baseURL, reuseExistingServer: false, timeout: 120_000 },
});
