import { expect, test, type Page } from '@playwright/test';
import { personKreds, PERSONS, slaegtRpc, SOURCES, TABLE_FIXTURES } from './fixtures';

// 5c-2 + B11 (spec 2026-10-29 §4.3-4.4, §7): koordinater fra public_person_source_coordinates og fakta fra
// public_person_facts. Én hermetisk catch-all for ALLE PostgREST-kald (som family-sources.spec.ts), så intet når
// nettet. Person 1 har placement »15a«; person 3 har ingen prosa, men fakta.
// 6e-1 (spec 2026-11-12 §5.2-5.5): `toUdgaver` giver person 4 en 1939-række (person 9, kilde 3) med fakta og
// biografi, så detaljen viser den valgte udgave forrest og den anden som note. Person 9 foldes ind i 4 ad den
// rigtige vej (final review C8): en afklaret samme_som-kant (subjekt = alias 9, objekt = kanonisk 4), og RPC'erne
// svarer kun for de id'er, detaljen faktisk sender.
// forsink: fakta- og biografisvarene venter på dette løfte (#607 pkt 3a: siden skal ikke hoppe, når de kommer).
// redaktion: person 3 får en titel, redaktøren har skrevet uden registreret kilde (#552); 'fejl' = opslaget af den fejler.
type Opts = { factsStatus?: number; toUdgaver?: boolean; forsink?: Promise<void>; redaktion?: 'kildetekst' | 'fejl' };

const RECORD_1939 = 'record-07565168-b903-4444-9189-43d62d5c6ed6';
const faktum = (o: Record<string, unknown>): Record<string, unknown> => ({
  conclusion_status: 'afklaret', chosen: true, vaerdi_tekst: null, date_raw: null, date_min: null, date_max: null,
  date_qualifier: null, date_certainty: null, side: null, ...o,
});
const fra2012 = { source_id: 1, source_label: 'DAA 2012-14', record_ref: 'r4', record_label: 'II-4', citation_label: 'DAA 2012-14, s. 40' };
const fra1939 = { source_id: 3, source_label: 'DAA 1939', record_ref: 'r9', record_label: RECORD_1939, citation_label: 'DAA 1939, s. 541' };
const TO_UDGAVER_FAKTA = [
  faktum({ person_id: 4, fact_id: 41, assertion_id: 41, faktatype: 'fødsel', date_raw: '1. maj 1730', ...fra2012 }),
  faktum({ person_id: 9, fact_id: 91, assertion_id: 91, faktatype: 'fødsel', date_raw: '1 Maj 1730', ...fra1939 }),
  faktum({ person_id: 9, fact_id: 92, assertion_id: 92, faktatype: 'død', date_raw: '1790', ...fra1939 }),
  // Dåben er uenig mellem udgaverne: den anden udgave står som note »… skriver: …« under linjen.
  faktum({ person_id: 4, fact_id: 43, assertion_id: 43, faktatype: 'dåb', date_raw: '3. maj 1730', ...fra2012 }),
  faktum({ person_id: 9, fact_id: 93, assertion_id: 93, faktatype: 'dåb', date_raw: '4 Maj 1730', ...fra1939 }),
];
const bio = (personId: number, sourceId: number, aar: number, label: string, ref: string, recordLabel: string, tekst: string) => ({
  person_id: personId, source_id: sourceId, source_year: aar, record_order: 1, source_record_ref: ref, source_label: label,
  record_label: recordLabel, narrative_text: tekst, citation_label: '', provenance_kind: 'source_record',
});
// Alias-rækken fra 1939: samme levetid som person 4, så foldningen ikke karantæneres.
const PERSON_9 = { ...PERSONS[3], id: 9, visning_navn: 'Person 9', visning_fuldt_navn: 'Person 9 af Testslægten' };
const SAMME_SOM = { id: 900, subjekt_id: 9, objekt_id: 4 };
const TO_UDGAVER_BIO = [
  bio(4, 1, 2012, 'DAA 2012-14', 'r4', 'II-4', 'Biografi fra 2012-14-udgaven.'),
  bio(9, 3, 1939, 'DAA 1939', 'r9', RECORD_1939, 'Biografi fra 1939-udgaven.'),
];

async function mockSupabase(page: Page, kald: { coords: number; legacy: number; facts: unknown[] }, opts: Opts = {}): Promise<void> {
  const koord = (person_id: number, source_id: number, legacy_line_code: string, printed_number: number, printed_number_label: string) => ({
    person_id, source_id, legacy_line_code, printed_number, printed_number_label,
    generation_local: 3, generation_global: 7, kuld_label: null, provenance_kind: 'placement',
  });
  const koordinater = [koord(1, 1, 'I', 15, '15a'), ...(opts.toUdgaver ? [koord(4, 1, 'II', 4, '4'), koord(9, 3, 'II', 3, '3')] : [])];
  const kilder = [...SOURCES, { id: 3, slags: 'DAA-udgave', titel: 'Danmarks Adels Aarbog', udgave: 'DAA 1939', aar: 1939, ekstern: null }];
  await page.route('**/rest/v1/**', async (route) => {
    const url = new URL(route.request().url());
    const sti = url.pathname.split('/rest/v1/')[1] ?? '';
    const svar = (body: unknown, status = 200) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(body) });
    if (sti === 'rpc/narrative_record_contract_version') return svar(2);
    if (sti === 'person_source_coordinate_legacy') { kald.legacy++; return svar([]); }
    // Kodereview 36 P2: klienten kalder den samlede funktion (ét jsonb-array); rækkefunktionen er kun fallback.
    if (sti === 'rpc/public_person_source_coordinates_samlet' || sti === 'rpc/public_person_source_coordinates') {
      kald.coords++;
      return svar(koordinater);
    }
    if (sti === 'rpc/public_person_kreds') {
      return svar(personKreds(route, { koordinater, ...(opts.toUdgaver ? { person: [...PERSONS, PERSON_9], sammeSom: [SAMME_SOM], source: kilder } : {}) }));
    }
    if (sti === 'rpc/public_person_facts') {
      if (opts.forsink) await opts.forsink;
      const body = route.request().postDataJSON();
      kald.facts.push(body);
      if (opts.factsStatus) return svar({ message: 'fejl' }, opts.factsStatus);
      const ids = ((body?.p_person_ids ?? []) as unknown[]).map(String);
      // som RPC'en: kun rækker for de efterspurgte id'er (medlemskontrakten afgør, hvilke id'er detaljen sender)
      if (opts.toUdgaver && ids.some((i) => i === '4' || i === '9')) {
        return svar(TO_UDGAVER_FAKTA.filter((r) => ids.includes(String(r.person_id))));
      }
      const titel = faktum({ person_id: 3, fact_id: 32, assertion_id: 32, faktatype: 'titel', vaerdi_tekst: 'eksempelamtmand',
        source_id: null, source_label: null, record_ref: null, record_label: null, citation_label: null });
      return svar(ids.includes('3') ? [...(opts.redaktion ? [titel] : []), {
        person_id: 3, fact_id: 31, faktatype: 'død', conclusion_status: 'afklaret', assertion_id: 31, chosen: true,
        vaerdi_tekst: null, date_raw: '1780', date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
        source_id: 1, source_label: 'DAA 2012-14', side: null, record_ref: 'r3', record_label: 'II-3',
        citation_label: 'DAA 2012-14, s. 12',
      }] : []);
    }
    if (sti === 'rpc/public_person_bio_source_versions_v2' && opts.toUdgaver) {
      if (opts.forsink) await opts.forsink;
      const ids = ((route.request().postDataJSON()?.p_person_ids ?? []) as unknown[]).map(String);
      return svar(TO_UDGAVER_BIO.filter((b) => ids.includes(String(b.person_id))));
    }
    // Kildeopslaget (#552): hvem har skrevet de påstande, der hverken har kilde eller bogpost.
    if (opts.redaktion && sti === 'assertion' && url.searchParams.get('id') === 'in.(32)') {
      if (opts.redaktion === 'fejl') return svar({ message: 'fejl' }, 500);
      return svar([{ id: 32, uforanderlig: false, citation: [{ citat_tekst: 'kirkebogen for Eksempelby', source_id: null }] }]);
    }
    if (sti.startsWith('rpc/')) return svar(slaegtRpc(sti, opts.toUdgaver ? { person: [...PERSONS, PERSON_9], sammeSom: [SAMME_SOM] } : {}) ?? []);
    // »Kilde i Aarbogen« for en person uden bogens nummer (person 3) udledes af evidenslaget fact → assertion →
    // citation → source (fetchProveniens i web/src/data/public.ts) — samme citation, som fakta-RPC'en ovenfor
    // læser sin kilde fra. Kun personens egne opslag (subjekt_id/target_id/assertion_id i.(…)) besvares.
    if (sti === 'fact' && url.searchParams.get('subjekt_id') === 'in.(3)') return svar([{ id: 31, subjekt_id: 3 }]);
    if (sti === 'assertion' && url.searchParams.get('target_id') === 'in.(31)') return svar([{ id: 31, target_id: 31 }]);
    if (sti === 'citation' && url.searchParams.get('assertion_id') === 'in.(31)') {
      return svar([{ assertion_id: 31, side: '12', side_trykt: '12', source: { titel: 'Danmarks Adels Aarbog', udgave: 'DAA 2012-14' } }]);
    }
    if (opts.toUdgaver && sti === 'person') return svar([...PERSONS, PERSON_9]);
    if (opts.toUdgaver && sti === 'relation' && url.searchParams.get('rolle') === 'eq.samme_som') return svar([SAMME_SOM]);
    if (opts.toUdgaver && sti === 'conclusion' && url.searchParams.get('target_type') === 'eq.relation'
      && url.searchParams.get('status') === 'eq.afklaret') return svar([{ target_id: SAMME_SOM.id }]);
    if (sti === 'source' && opts.toUdgaver) return svar(kilder);
    return svar(TABLE_FIXTURES[sti.split('?')[0]] ?? []);
  });
}

test('koordinater fra placement-RPC\'en med bogstavsuffiks; legacy-viewet kaldes aldrig', async ({ page }) => {
  const kald = { coords: 0, legacy: 0, facts: [] as unknown[] };
  await mockSupabase(page, kald);
  // Koordinaterne bruges af livsrejse-kortet i stamtræets panel (personsiden har intet kort).
  await page.goto('/slaegt/reventlow/stamtrae?fokus=1');
  await expect(page.getByText('Linje I, nr. 15a').first()).toBeVisible({ timeout: 10_000 });
  expect(kald.coords).toBeGreaterThan(0);
  expect(kald.legacy).toBe(0);
});

// Projektejeren 2026-11-19 (cb75e13a, docs/decisions.md »kilden står kun nederst«): kilden står ikke længere under
// hvert faktum; »Kilde i Aarbogen« nederst på siden bærer den. Faktumets kilde skal derfor stå dér.
test('person uden prosa viser fakta, og kilden står i »Kilde i Aarbogen«', async ({ page }) => {
  const kald = { coords: 0, legacy: 0, facts: [] as unknown[] };
  await mockSupabase(page, kald);
  await page.goto('/person/3');
  await expect(page.getByText('Fakta', { exact: true })).toBeVisible({ timeout: 10_000 });
  await expect(page.getByText('1780', { exact: true })).toBeVisible();
  const kilde = page.locator('footer').filter({ hasText: 'Kilde i Aarbogen' });
  await expect(kilde).toContainText('Danmarks Adels Aarbog');
  await expect(kilde).toContainText('s. 12');
  await expect(kilde.getByText('Ingen kildehenvisning registreret.')).toHaveCount(0);
  // ingen kildelinje under faktummet, og ingen arbejdsgangsmærker
  await expect(page.getByText('DAA 2012-14, s. 12 · II-3')).toHaveCount(0);
  await expect(page.getByText('bundet til bogens post')).toHaveCount(0);
  const ids = (kald.facts[0] as { p_person_ids: unknown[] }).p_person_ids.map(String);
  expect(ids).toContain('3');
});

test('fejl fra fakta-RPC\'en giver »Fakta kunne ikke hentes«, resten af detaljen står', async ({ page }) => {
  const kald = { coords: 0, legacy: 0, facts: [] as unknown[] };
  await mockSupabase(page, kald, { factsStatus: 500 });
  await page.goto('/person/3');
  await expect(page.getByText('Fakta kunne ikke hentes')).toBeVisible({ timeout: 10_000 });
  await expect(page.getByText('Person 3', { exact: false }).first()).toBeVisible();
});

// Projektejeren 2026-11-19 (7ed9fca6): enighed mellem udgaverne (»✓ også i …«) vises ikke; kun uenighed som
// »<udgave> skriver: …« under linjen, og det, kun den anden udgave har, under »Kun i <udgave>«.
test('to udgaver: den valgte forrest, den anden som note; ingen tekniske postnøgler i siden', async ({ page }) => {
  const kald = { coords: 0, legacy: 0, facts: [] as unknown[] };
  await mockSupabase(page, kald, { toUdgaver: true });
  await page.goto('/person/4');
  await expect(page.getByText('DAA 1939 skriver: 4. maj 1730')).toBeVisible({ timeout: 10_000 });
  await expect(page.getByText('3. maj 1730', { exact: true })).toBeVisible();
  await expect(page.getByText(/også i/)).toHaveCount(0);
  // detaljen beder om begge medlems-id'er (medlemskontrakten), ikke kun det kanoniske
  const sendt = (kald.facts as { p_person_ids: unknown[] }[]).map((b) => b.p_person_ids.map(String).sort());
  expect(sendt).toContainEqual(['4', '9']);
  await expect(page.getByText('Biografi fra 2012-14-udgaven.')).toBeVisible();
  await expect(page.getByText('1. maj 1730', { exact: true })).toBeVisible();
  await expect(page.getByText('Kun i DAA 1939')).toBeVisible();
  await expect(page.getByText('Død: 1790')).toBeVisible();
  expect(await page.content()).not.toMatch(/record-[0-9a-f]{8}-|legacy-source:/);

  await page.getByRole('button', { name: 'DAA 1939', exact: true }).click();
  await expect(page.getByText('Biografi fra 1939-udgaven.')).toBeVisible();
  await expect(page.getByText('1. maj 1730', { exact: true })).toBeVisible();
  await expect(page.getByText('DAA 2012-14 skriver: 3. maj 1730')).toBeVisible();
  await expect(page.getByText(/også i/)).toHaveCount(0);
  await expect(page.getByText('Du ser en tidligere udgave.', { exact: true })).toBeVisible();
  // Kilden pr. faktum er væk (cb75e13a); begge udgavers poster står i »Kilde i Aarbogen« nederst.
  const kilde = page.locator('footer').filter({ hasText: 'Kilde i Aarbogen' });
  await expect(kilde).toContainText('Linje II, nr. 4');
  await expect(kilde).toContainText('Linje II, nr. 3');
  await expect(page.getByText('DAA 1939, s. 541')).toHaveCount(0);
  expect(await page.content()).not.toMatch(/record-[0-9a-f]{8}-|legacy-source:/);
});

// #607 pkt 3a: fakta-boksen står over biografien. Mens detaljen hentes, holder en pladsholder dens plads, så biografien
// ikke skubbes ned, når fakta kommer (før: hele fakta-boksens højde, typisk 100-200 px).
test('personsiden hopper ikke, når fakta kommer', async ({ page }) => {
  const kald = { coords: 0, legacy: 0, facts: [] as unknown[] };
  let slip!: () => void;
  const forsink = new Promise<void>((r) => { slip = r; });
  await mockSupabase(page, kald, { toUdgaver: true, forsink });
  await page.goto('/person/4');
  const biografi = page.getByRole('heading', { name: 'Biografi' });
  await expect(biografi).toBeVisible({ timeout: 10_000 });
  await expect(page.getByTestId('fakta-pladsholder')).toBeVisible();
  const foer = (await biografi.boundingBox())!.y;
  slip();
  await expect(page.getByText('Biografi fra 2012-14-udgaven.')).toBeVisible();
  await expect(page.getByTestId('fakta-pladsholder')).toHaveCount(0);
  const efter = (await biografi.boundingBox())!.y;
  console.log(`[3a] biografiens overskrift flyttede sig ${Math.round(efter - foer)} px`);
  expect(Math.abs(efter - foer)).toBeLessThan(60);
});

// #552 (spec 2026-12-23 §6.1): hvem der har skrevet en oplysning uden kilde og bogpost, hentes med påstandens citationer.
test('oplysning uden registreret kilde: ét opslag af, hvem der har skrevet den', async ({ page }) => {
  await mockSupabase(page, { coords: 0, legacy: 0, facts: [] }, { redaktion: 'kildetekst' });
  const opslag: string[] = [];
  page.on('request', (r) => { if (r.url().includes('/rest/v1/assertion?') && r.url().includes('citation')) opslag.push(decodeURIComponent(r.url())); });
  await page.goto('/person/3');
  await expect(page.getByText('eksempelamtmand')).toBeVisible({ timeout: 10_000 });
  expect(opslag).toHaveLength(1);
  expect(opslag[0]).toContain('select=id,uforanderlig,citation(citat_tekst,source_id)&citation.source_id=is.null&id=in.(32)');
});

test('fejler kildeopslaget, står fakta stadig', async ({ page }) => {
  await mockSupabase(page, { coords: 0, legacy: 0, facts: [] }, { redaktion: 'fejl' });
  await page.goto('/person/3');
  await expect(page.getByText('eksempelamtmand')).toBeVisible({ timeout: 10_000 });
  await expect(page.getByText('1780', { exact: true })).toBeVisible();
  await expect(page.getByText('Fakta kunne ikke hentes')).toHaveCount(0);
});

// #883 B0: er et barn i familien skjult, må gæsten se vielsen, men ikke kilden (citation svarer tomt).
test('en vielse uden kilde vises med dato og sted og uden note om en udgave', async ({ page }) => {
  await mockSupabase(page, { coords: 0, legacy: 0, facts: [] });
  const vielse = { id: 71, subjekt_id: 1, subjekt_type: 'family', faktatype: 'vielse', sted_id: 81, place: { navn: 'Eksempelby Kirke', type: 'kirke', parent_id: null } };
  const tabeller: Record<string, { gaelder: (q: URLSearchParams) => boolean; raekker: unknown[] }> = {
    fact: { gaelder: (q) => q.get('subjekt_type') === 'eq.family' && q.get('faktatype') !== 'eq.skilsmisse', raekker: [vielse] },
    conclusion: { gaelder: (q) => q.get('target_id') === 'in.(71)', raekker: [{ target_id: 71, valgt_assertion_id: 72 }] },
    assertion: { gaelder: (q) => /in\.\(7[12]\)/.test(q.get('target_id') ?? q.get('id') ?? ''), raekker: [{ id: 72, target_id: 71, date_min: '1725-10-24', date_max: '1725-10-24', date_qualifier: null, date_raw: '24/10 1725' }] },
  };
  await page.route('**/rest/v1/**', (route) => {
    const url = new URL(route.request().url());
    const tabel = tabeller[url.pathname.split('/rest/v1/')[1] ?? ''];
    return tabel?.gaelder(url.searchParams)
      ? route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(tabel.raekker) }) : route.fallback();
  });
  await page.goto('/person/1');
  await expect(page.getByText('⚭ 24. okt. 1725 · Eksempelby Kirke')).toBeVisible({ timeout: 10_000 });
  await expect(page.getByText(/skriver:/)).toHaveCount(0);
});
