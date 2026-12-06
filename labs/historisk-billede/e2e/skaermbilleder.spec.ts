import { mkdirSync } from 'node:fs';
import { test, expect } from '@playwright/test';

// Tager skærmbilleder af Sammenlign-fanen for udvalgte testbilleder (til visuel vurdering).
// Ikke en regressionstest. Billeder: skaermbilleder/<browser>/<navn>.png (gitignoreret).
// Vælg billeder med LAB_BILLEDER="Titel 1|Titel 2" (dele af titlen).

const titler = (process.env.LAB_BILLEDER ?? 'lensgrevelige linje|Reventlows grundvåben|C. D. Reventlow|Pederstrup|kobberstik, Lahde|Tinkturer')
  .split('|').map(s => s.trim()).filter(Boolean);
const bredde = process.env.LAB_BREDDE ?? '384';

test('sammenlign-skærmbilleder', async ({ page, browserName }) => {
  const dir = `skaermbilleder/${browserName}`;
  mkdirSync(dir, { recursive: true });
  const fejl: string[] = [];
  page.on('console', msg => { if (msg.type() === 'error') fejl.push(msg.text()); });
  page.on('pageerror', err => fejl.push(String(err)));
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Historisk billedlaboratorium' })).toBeVisible();
  await page.waitForTimeout(800);
  const breddeValg = page.getByLabel(/bredde/i).first();
  if (await breddeValg.count()) await breddeValg.selectOption(bredde).catch(() => undefined);
  for (const titel of titler) {
    const knap = page.locator('.sample-button', { hasText: titel }).first();
    if (!(await knap.count())) { console.log(`springer over (findes ikke): ${titel}`); continue; }
    await knap.click();
    await page.waitForTimeout(1500);
    const navn = titel.toLowerCase().replace(/[^a-z0-9æøå]+/g, '-').replace(/^-|-$/g, '');
    await page.locator('.work-area').screenshot({ path: `${dir}/${navn}.png` });
  }
  console.log(`konsolfejl: ${fejl.length ? fejl.join('\n') : 'ingen'}`);
});
