// Skabelon til verify-skill'en. Kopiér til web/e2e/proev-tmp.spec.ts, ret den til ændringen, og slet kopien bagefter.
import { expect, test, type Page } from '@playwright/test';
import { personKreds, TABLE_FIXTURES } from './fixtures';

const UD = process.env.PROEV_UD ?? '/tmp';
const BASE = process.env.PROEV_BASE ?? ''; // tom = hjemmesiden; http://localhost:5394 = appens webudgave
const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
let fejl: string[] = [];

test.beforeEach(async ({ page }) => {
  fejl = [];
  page.on('pageerror', (e) => fejl.push(e.message));
  page.on('console', (m) => { if (m.type() === 'error') fejl.push(m.text()); });
  await page.route('https://e2e.invalid/**', (route) => {
    if (route.request().method() === 'OPTIONS') return route.fulfill({ status: 204, headers: CORS });
    const sti = new URL(route.request().url()).pathname.split('/rest/v1/')[1] ?? '';
    const body = sti === 'rpc/narrative_record_contract_version' ? 2
      : sti === 'rpc/public_person_kreds' ? personKreds(route)
      : TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', headers: CORS, body: JSON.stringify(body) });
  });
});

const billede = (page: Page, navn: string) => page.screenshot({ path: `${UD}/${navn}.png`, fullPage: true });

for (const bredde of [1280, 390, 320]) {
  test(`personside ${bredde} px`, async ({ page }) => {
    await page.setViewportSize({ width: bredde, height: 844 });
    await page.goto(`${BASE}/person/1`);
    await expect(page.getByText('Person 1 af Testslægten').last()).toBeVisible({ timeout: 15_000 });
    await billede(page, `person-${bredde}`);
    expect(await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth), 'vandret rulning').toBeLessThanOrEqual(0);
    expect(fejl).toEqual([]);
  });
}
