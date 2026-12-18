import { expect, test, type Page } from '@playwright/test';
import { TABLE_FIXTURES } from './fixtures';

// Steder fase 3 (#602): bogens detalje (»koret«) ved begivenheden i livsrejsen. Opdigtede data; én hermetisk
// catch-all for alle PostgREST-kald, så intet når nettet. Person 1 har en fødsel med detalje og en dåb uden
// ved samme kirke.
const STED = { id: 10, navn: 'Testrup Kirke', lat: 55.5, lon: 11.5, parent_id: null, type: 'bygning', koord_sikkerhed: null };
const PLACE = { navn: 'Testrup Kirke', type: 'bygning' };
const FAKTA = [
  { id: 101, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødsel', sted_id: 10, place: PLACE },
  { id: 102, subjekt_type: 'person', subjekt_id: 1, faktatype: 'dåb', sted_id: 10, place: PLACE },
];
// #687: personsidens faktumlinje med stedet. Fødsel (detalje »koret«) og dåb (uden) har en dato; begravelsens tekst
// nævner allerede kirken, så stedet ikke gentages.
const faktum = (o: Record<string, unknown>) => ({
  person_id: 1, conclusion_status: 'afklaret', chosen: true, vaerdi_tekst: null, date_raw: null, date_min: null, date_max: null,
  date_qualifier: null, date_certainty: null, source_id: 1, source_label: 'DAA 2012-14', side: null, record_ref: 'r1',
  record_label: 'I-1', citation_label: 'DAA 2012-14, s. 1', ...o,
});
const PERSON_FAKTA = [
  faktum({ fact_id: 101, assertion_id: 101, faktatype: 'fødsel', date_raw: '29. juni 1700' }),
  faktum({ fact_id: 102, assertion_id: 102, faktatype: 'dåb', date_raw: '1. juli 1700' }),
  faktum({ fact_id: 103, assertion_id: 103, faktatype: 'begravelse', vaerdi_tekst: 'bisat i Testrup Kirke' }),
];
const FAKTA_MED_BEGRAVELSE = [...FAKTA, { id: 103, subjekt_type: 'person', subjekt_id: 1, faktatype: 'begravelse', sted_id: 10, place: PLACE }];

async function mockSupabase(page: Page, detaljer: { fact_id: number; detalje: string }[]): Promise<void> {
  await page.route('**/rest/v1/**', async (route) => {
    const url = new URL(route.request().url());
    const sti = (url.pathname.split('/rest/v1/')[1] ?? '').split('?')[0];
    const svar = (body: unknown) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
    if (sti === 'rpc/narrative_record_contract_version') return svar(2);
    if (sti === 'rpc/public_person_facts') {
      const ids = ((route.request().postDataJSON()?.p_person_ids ?? []) as unknown[]).map(String);
      return svar(ids.includes('1') ? PERSON_FAKTA : []);
    }
    if (sti.startsWith('rpc/')) return svar([]);
    if (sti === 'place') return svar([STED]);
    if (sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null') return svar(FAKTA_MED_BEGRAVELSE);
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

test('personsidens faktumlinje viser stedet med bogens detalje og gentager det ikke (#687)', async ({ page }) => {
  await mockSupabase(page, [{ fact_id: 101, detalje: 'koret' }]);
  await page.goto('/person/1');
  const sted = page.getByTestId('fakta-sted');
  await expect(sted.filter({ hasText: '· Testrup Kirke (koret)' })).toHaveCount(1, { timeout: 15_000 });
  await expect(sted.filter({ hasText: /^ · Testrup Kirke$/ })).toHaveCount(1);
  // begravelsens tekst nævner kirken i forvejen: ingen gentagelse
  await expect(page.getByText('bisat i Testrup Kirke')).toBeVisible();
  await expect(sted).toHaveCount(2);
});

test('uden detaljer vises ingen begivenhedsliste', async ({ page }) => {
  await mockSupabase(page, []);
  await page.goto('/person/1');
  await page.getByRole('button', { name: 'Forstør kortet' }).click({ timeout: 15_000 });
  await expect(page.getByRole('list', { name: 'Livsrejsens begivenheder' })).toHaveCount(0);
});
