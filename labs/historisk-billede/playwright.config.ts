import { defineConfig, devices } from '@playwright/test';

// Skærmbilleder og målinger af laboratoriet (ikke en CI-test). Kør: npm run screenshots
// Vælg browsere med --project=chromium|firefox|webkit. Playwright-WebKit er ikke det samme som Safari.
const PORT = Number(process.env.LAB_PORT ?? 5392);

export default defineConfig({
  testDir: './e2e',
  timeout: 180_000,
  fullyParallel: false,
  workers: 1,
  reporter: [['list']],
  use: {
    baseURL: `http://localhost:${PORT}`,
    viewport: { width: 1440, height: 1000 },
    deviceScaleFactor: 2,
  },
  projects: [
    { name: 'chromium', use: { ...devices['Desktop Chrome'], deviceScaleFactor: 2, viewport: { width: 1440, height: 1000 } } },
    { name: 'firefox', use: { ...devices['Desktop Firefox'], deviceScaleFactor: 2, viewport: { width: 1440, height: 1000 } } },
    { name: 'webkit', use: { ...devices['Desktop Safari'], deviceScaleFactor: 2, viewport: { width: 1440, height: 1000 } } },
    // Almindelig pc-skærm uden retina (1 fysisk pixel pr. CSS-pixel). Kør alene: --project=chromium-dpr1
    { name: 'chromium-dpr1', use: { ...devices['Desktop Chrome'], deviceScaleFactor: 1, viewport: { width: 1440, height: 1000 } } },
  ],
  webServer: {
    command: `npx vite --port ${PORT} --strictPort`,
    port: PORT,
    reuseExistingServer: false,
    timeout: 60_000,
  },
});
