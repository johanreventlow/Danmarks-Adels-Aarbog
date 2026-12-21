import { expect, test, type Page } from '@playwright/test';
import { PERSONS, TABLE_FIXTURES } from './fixtures';

// Mocker ALLE Supabase-kald på netværksniveau: tabeller fra TABLE_FIXTURES (ukendte → []), med feedets egne
// personer nedenfor, og RPC'er fra RPC nedenfor.
//
// Forsidens minimumskrav (spec docs/superpowers/specs/2026-11-24-forside-minimumskrav-design.md, projektejeren
// 24/11): et personkort kræver noget at fortælle (biografi på mindst 200 tegn, titel, embede, hændelse eller billede),
// »Nævnt i Aarbogen«-kortene er slået fra (19d8c0b5, krav 7), og kortene viser ikke bogens placering (§) (9f07cd70,
// #458). Feedets personer er derfor delt i tre:
//   1–41  titel og biografi af varierende længde → forsideværdige blade over flere uddelinger,
//   42    biografi på 170 tegn uden titel → under minimumskravet, intet kort,
//   43–44 hverken tekst eller titel → intet kort, kun talt med i registeret.
// Egen personliste her, så fixtures.ts' PERSONS (1–8; person-facts bruger id 9 som alias) ikke vokser.
const ANTAL_MED_KORT = 41;
const LANG_BIO = (n: number) =>
  `Person ${n} blev født på slægtens gamle gods og voksede op midt i egnens landbrug og skovbrug. Senere i livet `
  + 'virkede personen som embedsmand ved hoffet og deltog i flere af tidens vigtige forhandlinger om riget.';
const KORT_BIO =
  'Personen overtog godset efter sin fars død og drev det gennem en urolig periode med krig og misvækst. Indsatsen for slægtens økonomi huskes stadig i egnens lokalhistorie.';

const FEED_PERSONS = Array.from({ length: ANTAL_MED_KORT + 3 }, (_, i) => ({
  ...PERSONS[0],
  id: i + 1,
  visning_navn: `Person ${i + 1}`,
  visning_fuldt_navn: `Person ${i + 1} af Testslægten`,
  visning_foedt: String(1700 + i),
  visning_doed: String(1760 + i),
  visning_titel: i < ANTAL_MED_KORT ? 'greve' : '',
  koen: i % 2 === 0 ? 'mand' : 'kvinde',
}));
const MED_KORT = FEED_PERSONS.slice(0, ANTAL_MED_KORT).map((p) => p.visning_fuldt_navn);
const UDEN_KORT = FEED_PERSONS.slice(ANTAL_MED_KORT).map((p) => p.visning_fuldt_navn);

const bioRaekke = (id: number, tekst: string) => ({
  person_id: id, source_id: 1, source_year: 2012, record_order: 1, source_record_ref: `e2e-rec-${id}`,
  source_label: 'DAA 2012-14', record_label: `Post ${id}`, citation_label: 'DAA 2012-14', provenance_kind: 'source_record',
  narrative_text: tekst,
});
const FEED_BIO_ROWS = [
  ...FEED_PERSONS.slice(0, ANTAL_MED_KORT).map((p) => bioRaekke(p.id, p.id % 3 === 0 ? KORT_BIO : LANG_BIO(p.id))),
  bioRaekke(ANTAL_MED_KORT + 1, KORT_BIO),
];
const FEED_COORDINATE_ROWS = FEED_PERSONS.map((p) => ({
  person_id: p.id, source_id: 1, legacy_line_code: 'I', printed_number: p.id, printed_number_label: String(p.id),
  generation_local: null, generation_global: null, kuld_label: null, provenance_kind: 'placement',
}));

const RPC: Record<string, unknown> = {
  narrative_record_contract_version: 2,
  public_person_bio_source_versions_v2: FEED_BIO_ROWS,
  public_person_source_coordinates: FEED_COORDINATE_ROWS,
  public_person_source_coordinates_samlet: FEED_COORDINATE_ROWS, // kodereview 36 P2: klientens ét-kalds-vej
};
const TABELLER: Record<string, unknown[]> = { ...TABLE_FIXTURES, person: FEED_PERSONS, narrative: [] };

async function mockSupabase(page: Page): Promise<void> {
  await page.route('**/rest/v1/**', async (route) => {
    const url = new URL(route.request().url());
    const sti = url.pathname.split('/rest/v1/')[1]?.split('?')[0] ?? '';
    const body = sti.startsWith('rpc/') ? (RPC[sti.slice(4)] ?? []) : (TABELLER[sti] ?? []);
    await route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
}

test.beforeEach(async ({ page }) => {
  await mockSupabase(page);
  const errors: string[] = [];
  page.on('pageerror', (e) => errors.push(String(e)));
  page.on('console', (msg) => { if (msg.type() === 'error') errors.push(msg.text()); });
  (page as unknown as { __consoleErrors: string[] }).__consoleErrors = errors;
});

test('et blad tæller først som set, når det har været på skærmen', async ({ page }) => {
  // Lav skærm: feedet ligger under kanten, til læseren ruller.
  await page.setViewportSize({ width: 390, height: 500 });
  await page.goto('/');
  const foersteKort = page.locator('[data-kort-id]').first();
  await expect(foersteKort).toBeAttached({ timeout: 15_000 });
  await page.waitForTimeout(500);
  const set = () => page.evaluate(() => Object.keys(JSON.parse(localStorage.getItem('daa_feed_seen') ?? '{}')));
  expect(await set()).toEqual([]);

  await foersteKort.scrollIntoViewIfNeeded();
  const id = await foersteKort.getAttribute('data-kort-id');
  await expect.poll(set).toContain(id);
});

test('hovedsiden uddeler alle forsideværdige blade ved rulning og uden huller i spalterne', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 600 });
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Slå op i Aarbogen' })).toBeVisible({ timeout: 10_000 });

  const feed = page.getByRole('feed');
  const kort = feed.getByRole('article');
  const knap = page.getByRole('button', { name: 'Vis flere blade' });
  const slut = page.getByText('Du har vendt alle dagens blade.');
  await expect(knap).toBeVisible({ timeout: 15_000 });
  await expect(slut).toHaveCount(0);

  const rullefelt = page.locator('[data-scroll]');
  for (let i = 0; i < 5 && await slut.count() === 0; i++) {
    const foer = await kort.count();
    await rullefelt.evaluate((el) => { el.scrollTop = el.scrollHeight; });
    await expect.poll(async () => await slut.count() > 0 || await kort.count() > foer).toBe(true);
  }
  await expect(slut).toBeVisible();
  await expect(knap).toHaveCount(0);

  const spalter = await kort.evaluateAll((elementer) => {
    const grupper = new Map<number, { top: number; bund: number }[]>();
    for (const el of elementer) {
      const { left, top, bottom } = el.getBoundingClientRect();
      const spalte = grupper.get(left) ?? [];
      spalte.push({ top, bund: bottom });
      grupper.set(left, spalte);
    }
    return [...grupper.values()];
  });
  expect(spalter).toHaveLength(2);
  for (const spalte of spalter) {
    spalte.sort((a, b) => a.top - b.top);
    for (let i = 1; i < spalte.length; i++) {
      const afstand = spalte[i].top - spalte[i - 1].bund;
      expect(afstand).toBeGreaterThanOrEqual(16);
      expect(afstand).toBeLessThanOrEqual(20);
    }
  }

  // Hver forsideværdig person har præcis ét kort (krav 6), og ingen andre har et; rækkefølgen er tilfældig pr. besøg.
  const profiler = feed.getByRole('link', { name: /^Åbn profil for / });
  await expect(profiler).toHaveCount(MED_KORT.length);
  const navne = (await profiler.evaluateAll((els) => els.map((e) => e.getAttribute('aria-label') ?? e.textContent ?? '')))
    .map((n) => n.replace(/^Åbn profil for /, ''));
  expect([...navne].sort()).toEqual([...MED_KORT].sort());
  for (const navn of UDEN_KORT) await expect(feed.getByRole('link', { name: `Åbn profil for ${navn}` })).toHaveCount(0);

  // De sparsomme personer samles i registeret i stedet for egne blade; ingen »Nævnt i Aarbogen« og ingen §-placering.
  await expect(feed.getByText(`${UDEN_KORT.length} personer i registeret uden eget blad`)).toBeVisible();
  await expect(feed.getByText('Nævnt i Aarbogen')).toHaveCount(0);
  await expect(feed.getByText(/§/)).toHaveCount(0);

  const errors = (page as unknown as { __consoleErrors: string[] }).__consoleErrors;
  expect(errors, `Konsol-fejl under kørslen:\n${errors.join('\n')}`).toEqual([]);
});
