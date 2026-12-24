import { expect, test, type Page } from '@playwright/test';
import { personKreds, PERSONS, slaegtRpc, SOURCES, stedfakta, TABLE_FIXTURES } from './fixtures';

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
    if (sti === 'rpc/public_person_kreds') return svar(personKreds(route));
    if (sti.startsWith('rpc/')) return svar(TABLE_FIXTURES[sti] ?? []);
    if (sti === 'place') return svar([STED]);
    if (sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null') return svar(stedfakta(url, FAKTA_MED_BEGRAVELSE));
    if (sti === 'fact_steddetalje') {
      const liste = (navn: string) => url.searchParams.get(navn)?.match(/^in\.\((.*)\)$/)?.[1].split(',');
      const personer = liste('fact.subjekt_id'); // personsiden spørger på personen (#622), livsrejsen på fakta
      const ids = personer ? FAKTA_MED_BEGRAVELSE.filter((f) => personer.includes(String(f.subjekt_id))).map((f) => String(f.id)) : liste('fact_id') ?? [];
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

// #731: to trykte udgaver er uenige om stedet ved samme dato. Person 9 (1939) foldes ind i person 4 (2012-14) ad den
// rigtige vej (samme_som). Det nyeste faktum har detaljen »koret«, så livsrejsens liste vises. Opdigtede data.
const KIRKE = { id: 10, navn: 'Testrup Kirke', lat: 55.5, lon: 11.5, parent_id: null, type: 'bygning', koord_sikkerhed: null };
const SLOT = { id: 11, navn: 'Prøveholm Slot', lat: 55.9, lon: 12.1, parent_id: null, type: 'bygning', koord_sikkerhed: null };
const DATO = '29. juni 1700';
const raekke = (o: Record<string, unknown>) => ({
  conclusion_status: 'afklaret', chosen: true, vaerdi_tekst: null, date_raw: DATO, date_min: null, date_max: null,
  date_qualifier: null, date_certainty: null, side: null, faktatype: 'begravelse', ...o,
});
const UENIGE_FAKTA = [
  raekke({ person_id: 4, fact_id: 41, assertion_id: 41, source_id: 1, source_label: 'DAA 2012-14', record_ref: 'r4', record_label: 'II-4', citation_label: 'DAA 2012-14, s. 40' }),
  raekke({ person_id: 9, fact_id: 91, assertion_id: 91, source_id: 3, source_label: 'DAA 1939', record_ref: 'r9', record_label: 'II-9', citation_label: 'DAA 1939, s. 541' }),
];
const GEO_FAKTA = [
  { id: 41, subjekt_type: 'person', subjekt_id: 4, faktatype: 'begravelse', sted_id: 10, place: { navn: KIRKE.navn, type: 'bygning' } },
  { id: 91, subjekt_type: 'person', subjekt_id: 9, faktatype: 'begravelse', sted_id: 11, place: { navn: SLOT.navn, type: 'bygning' } },
];

async function mockUenighed(page: Page): Promise<void> {
  const person9 = { ...PERSONS[3], id: 9, visning_navn: 'Person 9', visning_fuldt_navn: 'Person 9 af Testslægten' };
  const sammeSom = { id: 900, subjekt_id: 9, objekt_id: 4 };
  const koord = (person_id: number, source_id: number, nr: number) => ({
    person_id, source_id, legacy_line_code: 'II', printed_number: nr, printed_number_label: String(nr),
    generation_local: 3, generation_global: 7, kuld_label: null, provenance_kind: 'placement',
  });
  const koordinater = [koord(4, 1, 4), koord(9, 3, 9)];
  const kilder = [...SOURCES, { id: 3, slags: 'DAA-udgave', titel: 'Danmarks Adels Aarbog', udgave: 'DAA 1939', aar: 1939, ekstern: null }];
  await page.route('**/rest/v1/**', async (route) => {
    const url = new URL(route.request().url());
    const sti = (url.pathname.split('/rest/v1/')[1] ?? '').split('?')[0];
    const svar = (body: unknown) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
    const ids = () => ((route.request().postDataJSON()?.p_person_ids ?? []) as unknown[]).map(String);
    if (sti === 'rpc/narrative_record_contract_version') return svar(2);
    if (sti === 'rpc/public_person_source_coordinates_samlet' || sti === 'rpc/public_person_source_coordinates') return svar(koordinater);
    if (sti === 'rpc/public_person_kreds') return svar(personKreds(route, { person: [...PERSONS, person9], sammeSom: [sammeSom], koordinater, source: kilder }));
    if (sti === 'rpc/public_person_facts') return svar(UENIGE_FAKTA.filter((r) => ids().includes(String(r.person_id))));
    if (sti.startsWith('rpc/')) return svar(slaegtRpc(sti, { person: [...PERSONS, person9], sammeSom: [sammeSom] }) ?? []);
    if (sti === 'person') return svar([...PERSONS, person9]);
    if (sti === 'relation' && url.searchParams.get('rolle') === 'eq.samme_som') return svar([sammeSom]);
    if (sti === 'conclusion' && url.searchParams.get('target_type') === 'eq.relation' && url.searchParams.get('status') === 'eq.afklaret') return svar([{ target_id: sammeSom.id }]);
    if (sti === 'source') return svar(kilder);
    if (sti === 'place') return svar([KIRKE, SLOT]);
    if (sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null') return svar(stedfakta(url, GEO_FAKTA));
    if (sti === 'fact_steddetalje') return svar([{ fact_id: 41, detalje: 'koret' }]);
    return svar(TABLE_FIXTURES[sti] ?? []);
  });
}

test('uenighed om sted: nyeste sted på linjen, note under den, og kun nyeste sted i livsrejsen (#731)', async ({ page }) => {
  await mockUenighed(page);
  await page.goto('/person/4');
  await expect(page.getByTestId('fakta-sted').filter({ hasText: '· Testrup Kirke (koret)' })).toHaveCount(1, { timeout: 15_000 });
  await expect(page.getByText('DAA 1939 har samme dato, men angiver stedet: Prøveholm Slot')).toBeVisible();
  await page.getByRole('button', { name: 'Forstør kortet' }).click();
  const liste = page.getByRole('list', { name: 'Livsrejsens begivenheder' });
  await expect(liste).toContainText('Begravelse · Testrup Kirke (koret)');
  await expect(liste).not.toContainText('Prøveholm Slot');
});
