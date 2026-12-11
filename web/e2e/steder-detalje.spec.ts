import { expect, test, type Page } from '@playwright/test';
import { TABLE_FIXTURES } from './fixtures';

// Steder fase 3 (#602): bogens detalje (»koret«) ved begivenheden i livsrejsen. Opdigtede data; én hermetisk
// catch-all for alle PostgREST-kald, så intet når nettet. Person 1 har en fødsel med detalje og en dåb uden
// ved samme kirke.
const STED = { id: 10, navn: 'Testrup Kirke', lat: 55.5, lon: 11.5, parent_id: null, type: 'bygning', koord_sikkerhed: null };
const FAKTA = [
  { id: 101, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødsel', sted_id: 10 },
  { id: 102, subjekt_type: 'person', subjekt_id: 1, faktatype: 'dåb', sted_id: 10 },
];

async function mockSupabase(page: Page, detaljer: { fact_id: number; detalje: string }[]): Promise<void> {
  await page.route('**/rest/v1/**', async (route) => {
    const url = new URL(route.request().url());
    const sti = (url.pathname.split('/rest/v1/')[1] ?? '').split('?')[0];
    const svar = (body: unknown) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
    if (sti === 'rpc/narrative_record_contract_version') return svar(2);
    if (sti.startsWith('rpc/')) return svar([]);
    if (sti === 'place') return svar([STED]);
    if (sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null') return svar(FAKTA);
    if (sti === 'fact_steddetalje') {
      const ids = url.searchParams.get('fact_id')?.match(/^in\.\((.*)\)$/)?.[1].split(',') ?? [];
      return svar(detaljer.filter(({ fact_id }) => ids.includes(String(fact_id))));
    }
    return svar(TABLE_FIXTURES[sti] ?? []);
  });
}

test('livsrejsens forstørrede kort viser begivenhederne med bogens detalje', async ({ page }) => {
  await mockSupabase(page, [{ fact_id: 101, detalje: 'koret' }]);
  await page.goto('/person/1');
  await page.getByRole('button', { name: 'Forstør kortet' }).click({ timeout: 15_000 });
  const liste = page.getByRole('list', { name: 'Livsrejsens begivenheder' });
  await expect(liste).toContainText('Fødsel 1700 · Testrup Kirke (koret)');
  await expect(liste).toContainText('Dåb · Testrup Kirke');
});

test('uden detaljer vises ingen begivenhedsliste', async ({ page }) => {
  await mockSupabase(page, []);
  await page.goto('/person/1');
  await page.getByRole('button', { name: 'Forstør kortet' }).click({ timeout: 15_000 });
  await expect(page.getByRole('list', { name: 'Livsrejsens begivenheder' })).toHaveCount(0);
});
