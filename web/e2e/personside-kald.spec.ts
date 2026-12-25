import { expect, test, type Page } from '@playwright/test';
import { COORDINATE_ROWS, PERSONS, personKreds, SLAEGT, slaegtRpc, stedfakta, TABLE_FIXTURES } from './fixtures';
import { kredsSvar, personRaekke, raekker, skemaFor, type Raekker } from '../src/test/kredsSvar';

// Personsiden henter personens kreds, ikke hele slægten (#622 trin 4). Opdigtede data; ingen kald når nettet.
const STED = { id: 10, navn: 'Testrup Kirke', lat: 55.5, lon: 11.5, parent_id: null, type: 'bygning', koord_sikkerhed: null };
const FAKTA = [{ id: 101, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødsel', sted_id: 10, place: { navn: STED.navn, type: 'bygning' } }];

/** Alle kald fra databasen, i rækkefølge. `udenKreds`: funktionen er der ikke endnu, så siden bruger hele slægtens model. */
async function kald(page: Page, udenKreds = false, klienter: (string | undefined)[] = []): Promise<string[]> {
  const set: string[] = [];
  await page.route('**/rest/v1/**', (route) => {
    const url = new URL(route.request().url());
    const sti = url.pathname.split('/rest/v1/')[1] ?? '';
    set.push(sti);
    if (sti === 'rpc/public_person_kreds') klienter.push(route.request().headers()['x-client-info']);
    if (sti === 'rpc/public_person_kreds' && udenKreds) {
      return route.fulfill({ status: 404, contentType: 'application/json', body: JSON.stringify({ code: 'PGRST202', message: 'opdigtet' }) });
    }
    const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route)
      : sti === 'place' ? [STED] : sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null' ? stedfakta(url, FAKTA) : TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
  return set;
}
const vist = async (page: Page) => {
  await page.goto('/person/1');
  await expect(page.getByRole('heading', { level: 1, name: 'Person 1 af Testslægten' })).toBeVisible({ timeout: 15_000 });
  await expect(page.getByRole('button', { name: 'Forstør kortet' })).toBeVisible({ timeout: 20_000 });
  await page.waitForLoadState('networkidle');
};

test('en gæst på en personside: ét kald til kredsen og intet til hele slægtens tabeller, heller ikke til kortet', async ({ page }) => {
  const klienter: (string | undefined)[] = [];
  const nu = await kald(page, false, klienter);
  await vist(page);
  expect(nu.filter((s) => s === 'rpc/public_person_kreds')).toHaveLength(1);
  expect(nu.filter((s) => s === 'rpc/narrative_record_contract_version')).toHaveLength(1);
  expect(klienter).toEqual([undefined]); // startfilens kald, ikke appens: supabase-js sætter altid x-client-info
  expect(nu.filter((s) => ['person', 'family_member', 'source', 'lineage', 'estate', 'rpc/public_person_source_coordinates_samlet', 'rpc/public_slaegt_personer', 'rpc/public_slaegt_familier'].includes(s))).toEqual([]);

  const anden = await page.context().newPage();
  const foer = await kald(anden, true);
  await vist(anden);
  expect(foer).toContain('rpc/public_slaegt_personer');
  // Før kredsen fandtes: alt undtagen de forgæves kald til den (startfilens og appens eget).
  const uden = foer.filter((s) => s !== 'rpc/public_person_kreds').length;
  console.log(`[622] kald på en personside: ${uden} før, ${nu.length} nu`);
  expect(nu.length).toBeLessThan(uden);
  expect(nu.length).toBeLessThanOrEqual(19);
});

test('en person med linje i en ny slægt: slægten nævnes først, når listen har bekræftet den, og der er ikke flere kald', async ({ page }) => {
  const linjer = [
    { id: 20, source_id: 1, kode: null, navn: 'Ask', canonical_label: 'Ask', slaegt_id: 2, slaegtsnavn: 'Ask', parent_lineage_id: null },
    { id: 21, source_id: 1, kode: 'I', navn: 'Ask til Skov', canonical_label: 'Ask til Skov', slaegt_id: 2, slaegtsnavn: null, parent_lineage_id: 20 },
  ];
  const kilder = TABLE_FIXTURES.source as Raekker['kilder'];
  let slip!: () => void;
  const fri = new Promise<void>((r) => { slip = r; });
  const set: string[] = [];
  await page.route('**/rest/v1/**', async (route) => {
    const sti = new URL(route.request().url()).pathname.split('/rest/v1/')[1] ?? '';
    set.push(sti);
    if (sti === 'slaegt') await fri;
    const body = sti === 'rpc/narrative_record_contract_version' ? 2
      : sti === 'rpc/public_person_kreds' ? kredsSvar(raekker({
        personer: PERSONS.map(personRaekke), kilder, koordinater: COORDINATE_ROWS as Raekker['koordinater'], ...skemaFor(linjer),
      }), 1)
      : sti === 'slaegt' ? [SLAEGT, { id: 2, slug: 'ask', navn: 'Ask', sorteringsnavn: null, status: 'historical' }]
      : TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
  await page.goto('/person/1');
  await expect(page.getByRole('heading', { level: 1, name: 'Person 1 af Testslægten' })).toBeVisible({ timeout: 15_000 });
  await expect.poll(() => set.includes('slaegt'), { timeout: 15_000 }).toBe(true);
  await expect(page.locator('body')).not.toContainText(/\bAsk\b/); // slægtslisten er stadig på vej
  slip();
  await expect(page.getByText(/Slægten Ask · Ask til Skov/)).toBeVisible();
  await expect(page.getByRole('link', { name: 'Til slægtens forside' })).toHaveAttribute('href', '/slaegt/ask');
  await expect(page.getByRole('link', { name: 'Vis i stamtræet' })).toHaveAttribute('href', '/slaegt/ask/stamtrae?fokus=1');
  await page.waitForLoadState('networkidle');
  expect(set.filter((s) => s === 'slaegt')).toHaveLength(1);
  expect(set.filter((s) => ['person', 'rpc/public_slaegt_personer', 'rpc/public_slaegt_familier'].includes(s))).toEqual([]);
  expect(set.length).toBeLessThanOrEqual(19);
});

// Far (1) med tolv børn, så siden kan rulles; Hans (3) er det første.
const PERSONER = Array.from({ length: 14 }, (_, i) => ({
  id: i + 1, visning_navn: `Eksempel ${i + 1}`, visning_fuldt_navn: `Eksempel ${i + 1} Prøvesen`, visning_foedt: String(i < 2 ? 1700 : 1730 + i),
  visning_doed: String(i < 2 ? 1760 : 1790 + i), visning_titel: '', koen: 'mand', privat: false,
}));
const FAMILIE = PERSONER.map((p, i) => ({ family_id: 1, person_id: p.id, rolle: i < 2 ? 'partner' : 'barn', ordinal: i + 1, konfidens: 'sikker' }));

test('klik fra far til søn: navnet straks, samme overskrift på samme sted, når familien lander, og Tilbage lander, hvor læseren var', async ({ page }) => {
  await page.setViewportSize({ width: 1100, height: 500 });
  let slip!: () => void;
  const fri = new Promise<void>((r) => { slip = r; });
  await page.route('**/rest/v1/**', async (route) => {
    const sti = new URL(route.request().url()).pathname.split('/rest/v1/')[1] ?? '';
    if (sti === 'rpc/public_person_kreds' && String(route.request().postDataJSON().p_person_id) === '3') await fri;
    const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route, { person: PERSONER, family_member: FAMILIE })
      : sti === 'person' ? PERSONER : sti === 'family_member' ? FAMILIE : slaegtRpc(sti, { person: PERSONER, family_member: FAMILIE }) ?? TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
  const flade = page.locator('main[data-scroll]');
  const top = () => flade.evaluate((el) => el.scrollTop);
  const overskrift = page.getByRole('heading', { level: 1 });
  const familie = page.locator('section').filter({ has: page.getByRole('heading', { name: 'Familie' }) });
  await page.goto('/person/1');
  await expect(overskrift).toHaveText('Eksempel 1 Prøvesen', { timeout: 15_000 });
  const soen = familie.getByRole('link', { name: /Eksempel 3 Prøvesen/ });
  await soen.scrollIntoViewIfNeeded();
  await flade.evaluate((el) => { el.scrollTop += 150; });
  await page.waitForTimeout(100);
  const foer = await top();
  expect(foer).toBeGreaterThan(100);
  await soen.click();

  await expect(overskrift).toHaveText('Eksempel 3 Prøvesen');
  await expect(page.locator('h1 + p').filter({ hasText: /1732.*1792/ })).toBeVisible();
  await expect(familie).toHaveText(/^FamilieHenter …$/);
  await expect(page.getByText(/Ingen børn|Ikke registreret/)).toHaveCount(0);
  await expect.poll(top).toBe(0);
  await expect(flade).toBeFocused();
  await overskrift.evaluate((el) => { (window as unknown as { h: Element }).h = el; });
  const plads = await overskrift.boundingBox();
  slip();
  await expect(familie.getByRole('link', { name: /Eksempel 1 Prøvesen/ })).toBeVisible();
  expect(await overskrift.evaluate((el) => (window as unknown as { h: Element }).h === el)).toBe(true);
  expect(await overskrift.boundingBox()).toEqual(plads);
  await expect(flade).toBeFocused();
  expect(await top()).toBe(0);

  await page.goBack();
  await expect(overskrift).toHaveText('Eksempel 1 Prøvesen');
  await expect.poll(async () => Math.abs(await top() - foer)).toBeLessThanOrEqual(2);
});

const BIO = Array.from({ length: 12 }, () => 'Et opdigtet levned, som fylder flere linjer på en telefon.').join(' ');
for (const [flade, bredde] of [['bred skærm', 1280], ['telefon', 390]] as const) {
  test(`${flade}: klik videre henter teksten samtidig med kredsen, hver ting én gang, og siden hopper ikke`, async ({ page }) => {
    await page.setViewportSize({ width: bredde, height: 1800 }); // hele siden på skærmen, så ethvert hop tæller
    await page.addInitScript(() => {
      const w = window as unknown as { hop: number }; w.hop = 0;
      new PerformanceObserver((l) => { for (const e of l.getEntries() as unknown as { value: number; hadRecentInput: boolean }[]) if (!e.hadRecentInput) w.hop += e.value; })
        .observe({ type: 'layout-shift', buffered: true });
    });
    const hop = () => page.evaluate(() => (window as unknown as { hop: number }).hop);
    let slip!: () => void, slipTekst!: () => void;
    const fri = new Promise<void>((r) => { slip = r; }), friTekst = new Promise<void>((r) => { slipTekst = r; });
    const set: string[] = [];
    await page.route('**/rest/v1/**', async (route) => {
      const url = new URL(route.request().url());
      const sti = url.pathname.split('/rest/v1/')[1] ?? '';
      const om3 = (route.request().postData() ?? '').includes('3');
      set.push(`${sti}${url.search}${route.request().postData() ?? ''}`);
      if (sti === 'rpc/public_person_kreds' && om3) await fri;
      if (sti === 'rpc/public_person_bio_source_versions_v2' && om3) await friTekst;
      const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route, { person: PERSONER, family_member: FAMILIE })
        : sti === 'rpc/public_person_bio_source_versions_v2' ? [{ person_id: om3 ? 3 : 1, source_id: 1, source_year: 2012, record_order: 1, source_record_ref: 'p-1',
          source_label: 'DAA 2012-14', record_label: 'I-1', citation_label: 'DAA 2012-14, s. 4', narrative_text: BIO, provenance_kind: 'source_record' }]
        : TABLE_FIXTURES[sti] && sti !== 'person' && sti !== 'family_member' ? TABLE_FIXTURES[sti] : [];
      return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
    });
    const familie = page.locator('section').filter({ has: page.getByRole('heading', { name: 'Familie' }) });
    await page.goto('/person/1');
    await expect(page.getByText('Et opdigtet levned').first()).toBeVisible({ timeout: 15_000 });
    await page.waitForLoadState('networkidle');
    set.length = 0;
    const foer = await hop();
    await familie.getByRole('link', { name: /Eksempel 3 Prøvesen/ }).click();
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Eksempel 3 Prøvesen');
    await expect.poll(() => set.filter((s) => s.startsWith('rpc/public_person_bio_source_versions_v2'))).toHaveLength(1); // kredsen har ikke svaret endnu
    await page.waitForTimeout(700); // ud over det halve sekund, hvor browseren ikke tæller hop efter et klik
    await expect(page.getByText('Et opdigtet levned')).toHaveCount(0);
    slip();
    await page.waitForTimeout(400);
    slipTekst();
    await expect(page.getByText('Et opdigtet levned').first()).toBeVisible();
    await expect(familie.getByRole('link', { name: /Eksempel 1 Prøvesen/ })).toBeVisible();
    await page.waitForLoadState('networkidle');
    await page.waitForTimeout(300);
    const efter = await hop() - foer;
    console.log(`[622] klik videre, ${flade}: ${set.length} kald, hop ${efter.toFixed(4)}`);
    expect(set.filter((s, i) => set.indexOf(s) !== i)).toEqual([]);
    expect(efter).toBeLessThan(0.1);
  });
}
