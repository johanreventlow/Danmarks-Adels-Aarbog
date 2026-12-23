import { expect, test } from '@playwright/test';
import { personKreds, TABLE_FIXTURES } from './fixtures';

// #622 trin 4, opgave 11a: biografien vises, mens embedernes og godsernes navne og kilderne er på vej, og siden hopper ikke, når de lander.
// Opdigtede data; ingen kald når nettet.
const BIO = [{ person_id: 1, source_id: 1, source_year: 2012, record_order: 1, source_record_ref: 'p-1', source_label: 'DAA 2012-14', record_label: 'I-1',
  citation_label: 'DAA 2012-14, s. 4', narrative_text: 'Et kort, opdigtet levned.', provenance_kind: 'source_record' }];
const rel = (id: number, objekt_type: string, objekt_id: number, rolle: string, periode_raw: string) => ({ id, subjekt_id: 1, objekt_type, objekt_id, rolle, periode_raw, period_type: null });
const EMBEDER = Array.from({ length: 9 }, (_, i) => rel(i + 1, 'organisation', i + 1, `Prøvehverv ${i + 1}`, String(1720 + i)));
const GODSER = [rel(21, 'estate', 1, 'ejer', '1755–'), rel(22, 'estate', 2, 'ejer', '')];
const SVAR: Record<string, unknown[]> = {
  organisation: EMBEDER.map((e) => ({ id: e.objekt_id, navn: 'Det opdigtede kollegium' })),
  assertion: [{ id: 31, target_id: 11 }], fact: [{ id: 11, subjekt_id: 1 }],
  citation: [{ assertion_id: 31, side: 's. 4', side_trykt: null, source: { titel: 'Prøvebog', udgave: 'Prøve 1901' } }],
};

for (const [flade, bredde] of [['bred skærm', 1280], ['telefon', 390]] as const) {
  for (const med of [true, false]) {
    test(`${flade}, ${med ? 'med' : 'uden'} embeder og besiddelser: teksten først, og siden hopper ikke`, async ({ page }) => {
      await page.setViewportSize({ width: bredde, height: 1800 }); // hele siden på skærmen, så ethvert hop tæller
      await page.addInitScript(() => {
        const w = window as unknown as { hop: number }; w.hop = 0;
        new PerformanceObserver((l) => { for (const e of l.getEntries() as unknown as { value: number; hadRecentInput: boolean }[]) if (!e.hadRecentInput) w.hop += e.value; })
          .observe({ type: 'layout-shift', buffered: true });
      });
      let slip!: () => void;
      const fri = new Promise<void>((r) => { slip = r; });
      await page.route('**/rest/v1/**', async (route) => {
        const url = new URL(route.request().url());
        const sti = url.pathname.split('/rest/v1/')[1] ?? '';
        if (sti === 'organisation' || sti === 'assertion') await fri;
        const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route)
          : sti === 'rpc/public_person_bio_source_versions_v2' ? BIO
          : sti === 'relation' ? (med && url.searchParams.get('objekt_type')?.includes('organisation') ? [...EMBEDER, ...GODSER] : [])
          : sti === 'fact' ? (url.searchParams.get('subjekt_type') === 'eq.person' && !url.searchParams.has('sted_id') && !url.searchParams.has('faktatype') ? SVAR.fact : [])
          : SVAR[sti] ?? TABLE_FIXTURES[sti] ?? [];
        return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
      });
      const hop = () => page.evaluate(() => (window as unknown as { hop: number }).hop);

      await page.goto('/person/1');
      await expect(page.getByText('Et kort, opdigtet levned.')).toBeVisible({ timeout: 15_000 });
      const embeder = page.locator('section').filter({ has: page.getByRole('heading', { name: 'Embeder og hverv' }) });
      const godser = page.locator('section').filter({ has: page.getByRole('heading', { name: 'Besiddelser' }) });
      const kilder = page.getByRole('contentinfo').or(page.locator('footer')).filter({ hasText: 'Kilde i Aarbogen' }).first();
      if (med) { await expect(embeder).toContainText('Henter …'); await expect(godser).toContainText('Henter …'); } else await expect(embeder).toHaveCount(0);
      await expect(kilder).toContainText('Henter …');
      await expect(page.getByText(/Ingen (embeder|besiddelser|kilde)/)).toHaveCount(0);
      await page.waitForTimeout(300);
      const foer = await hop();
      const hoejde = await embeder.or(kilder).first().evaluate((el) => el.getBoundingClientRect().height);

      slip();
      await expect(kilder).toContainText('Prøvebog');
      if (med) {
        await expect(embeder).toContainText('Det opdigtede kollegium');
        await expect(godser.getByRole('link', { name: 'Christianssæde' })).toBeVisible();
        expect(Math.abs(await embeder.evaluate((el) => el.getBoundingClientRect().height) - hoejde)).toBeLessThanOrEqual(1);
      }
      await page.waitForTimeout(300);
      const efter = await hop();
      console.log(`[622] hop, ${flade}, ${med ? 'med' : 'uden'}: ${foer.toFixed(4)} til teksten, ${(efter - foer).toFixed(4)} da resten landede`);
      expect(efter).toBeLessThan(0.1);
      expect(efter - foer).toBeLessThan(0.02);
    });
  }
}
