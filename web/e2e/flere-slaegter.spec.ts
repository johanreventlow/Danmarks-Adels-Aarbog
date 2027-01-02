import { expect, test, type Page } from '@playwright/test';
import { kredsSvar, personRaekke, raekker, skemaFor, type Raekker } from '../src/test/kredsSvar';
import { SLAEGT, slaegtRpc, TABLE_FIXTURES } from './fixtures';

// Flere slægter i samme register (docs/superpowers/specs/2026-12-25-flere-slaegter-visning-design.md). Alt undtagen navnet på standardslægten er opdigtet.
// Reventlow: 1 ⚭ 2 (uden linje). Ask: 11 ⚭ 12 (uden linje), barn 13. Asks eneste linje hedder som slægten (kode S9).
// Person 3 er født i både Reventlow og Ask. Databasen svarer det samme i alle tilstande; kun slægtens status skifter, og de tre af Asks
// personer, der ikke også er Reventlows, er skjult for alle andre end redaktøren, så længe slægten ikke er udgivet.
type Status = 'inactive' | 'historical' | 'afventer';
const person = (id: number, navn: string, foedt: number) => ({
  id, visning_navn: navn, visning_fuldt_navn: navn, visning_foedt: String(foedt), visning_doed: String(foedt + 60), visning_floruit: null,
  visning_titel: '', koen: id % 2 ? 'mand' : 'kvinde', privat: false, levende: false,
});
const PERSONER = [
  person(1, 'Otto Eksempel', 1700), person(2, 'Karen Prøvesen', 1702), person(3, 'Holger Tosidet', 1730),
  person(11, 'Asger Eksempel', 1600), person(12, 'Berta Prøvesen', 1605), person(13, 'Ellen Eksempel', 1640),
];
const led = (family_id: number, person_id: number, rolle: 'partner' | 'barn') => ({ family_id, person_id, rolle, ordinal: 1, konfidens: 'sikker' });
const FAMILIE = [led(1, 1, 'partner'), led(1, 2, 'partner'), led(2, 11, 'partner'), led(2, 12, 'partner'), led(2, 13, 'barn')];
const linje = (id: number, slaegt_id: number, kode: string | null, navn: string, rod: number | null) => ({
  id, source_id: 1, kode, navn, canonical_label: navn, slaegt_id, slaegtsnavn: rod ? null : navn, parent_lineage_id: rod,
});
const LINJER = [
  linje(10, 1, null, 'Reventlow', null), linje(14, 1, 'I', 'Den gamle linje', 10), linje(15, 1, 'II', 'Den unge linje', 10),
  linje(20, 2, null, 'Ask', null), linje(21, 2, 'S9', 'Ask', 20),
];
const SKEMA = skemaFor(LINJER);
const sted = (person_id: number, kode: string, nr: number) => ({
  person_id, source_id: 1, legacy_line_code: kode, printed_number: nr, printed_number_label: String(nr),
  generation_local: null, generation_global: null, kuld_label: null, provenance_kind: 'placement',
});
const KOORDINATER = [sted(1, 'I', 1), sted(3, 'II', 2), sted(3, 'S9', 3), sted(11, 'S9', 1), sted(13, 'S9', 2)];
// Med `udenLinje`: 14 regnes af bogen til Ask uden nummer og linje, og 16 er hans kone. De har ingen forbindelse til Asks øvrige.
const UDEN_LINJE = [{ person_id: 14, slaegt_id: 2 }];
const MED_14 = {
  personer: [...PERSONER, person(14, 'Frode Unummereret', 1610), person(16, 'Gerda Indgift', 1612)],
  familie: [...FAMILIE, led(3, 14, 'partner'), led(3, 16, 'partner')],
};
const SKJOLD = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 40 48"><path d="M2 2h36v24q0 14-18 20Q2 40 2 26z" fill="#c9a227" stroke="#5a1020" stroke-width="3"/></svg>';
const REDAKTOER = { epost: 'redaktoer@e2e.invalid', uid: 'e2e-redaktoer', token: 'e2e-opdigtet-adgang' };

async function mock(page: Page, status: Status, listen: 'ok' | 'tom' | 'fejl' | 'haenger' = 'ok', udenLinje: false | 'med feltet' | 'aeldre database' = false) {
  const { personer: PERSONER_NU, familie: FAMILIE_NU } = udenLinje ? MED_14 : { personer: PERSONER, familie: FAMILIE };
  const medlemmer = udenLinje === 'med feltet' ? UDEN_LINJE : undefined;
  if (udenLinje) {
    await page.route('**/storage/v1/**', (route) => (route.request().method() === 'POST'
      ? route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify((route.request().postDataJSON() as { paths: string[] }).paths.map((p) => ({ error: null, path: p, signedURL: `/object/sign/media/${p}?e2e=1` }))) })
      : route.fulfill({ status: 200, contentType: 'image/svg+xml', body: SKJOLD })));
  }
  let slip = () => {};
  const fri = new Promise<void>((r) => { slip = r; });
  const tilstand = { status, listen, kald: [] as string[], slip };
  await page.route('**/auth/v1/**', (route) => {
    const sti = new URL(route.request().url()).pathname.split('/auth/v1/')[1];
    if (sti === 'logout') return route.fulfill({ status: 204 });
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({
      access_token: REDAKTOER.token, token_type: 'bearer', expires_in: 3600, expires_at: Math.floor(Date.now() / 1000) + 3600, refresh_token: 'e2e-opdigtet-fornyelse',
      user: { id: REDAKTOER.uid, email: REDAKTOER.epost, aud: 'authenticated', role: 'authenticated', app_metadata: {}, user_metadata: {}, created_at: '2020-01-01T00:00:00Z' },
    }) });
  });
  await page.route('**/rest/v1/**', async (route) => {
    const req = route.request();
    const sti = new URL(req.url()).pathname.split('/rest/v1/')[1] ?? '';
    tilstand.kald.push(sti);
    const json = (body: unknown, kode = 200) => route.fulfill({ status: kode, contentType: 'application/json', body: JSON.stringify(body) });
    const redaktoer = req.headers().authorization === `Bearer ${REDAKTOER.token}`;
    const personer = PERSONER_NU.filter((p) => p.id < 10 || redaktoer || tilstand.status === 'historical');
    const synlig = (id: number) => personer.some((p) => p.id === id);
    const familie = FAMILIE_NU.filter((m) => synlig(m.person_id));
    const koordinater = KOORDINATER.filter((k) => synlig(k.person_id));
    if (sti === 'slaegt') {
      if (tilstand.listen === 'haenger') await fri;
      else if (tilstand.listen !== 'ok') return tilstand.listen === 'tom' ? json([]) : json({ code: '57014', message: 'opdigtet' }, 500);
      return json([SLAEGT, { id: 2, slug: 'ask', navn: 'Ask', sorteringsnavn: 'Ask', status: tilstand.status }]);
    }
    if (sti === 'profiles') return json({ rolle: 'redaktion' });
    if (sti === 'lineage') return json(LINJER);
    if (sti === 'lineage_scheme') return json(SKEMA.skemaer);
    if (sti === 'lineage_scheme_entry') return json(SKEMA.skemaindgange);
    if (sti === 'lineage_scheme_entry_lineage') return json(SKEMA.skemalinjer);
    if (sti === 'person') return json(personer);
    if (sti === 'family_member') return json(familie);
    if (sti === 'estate') return json([{ id: 7, navn: 'Eksempelgård', slags: 'gods', sted_id: null, godssted_id: null }]);
    if (udenLinje) {
      const q = new URL(req.url()).searchParams;
      if (sti === 'coat_of_arms') return json([{ id: 9, blasonering: 'Et opdigtet gyldent skjold', note: null }]);
      if (sti === 'relation' && q.get('rolle') === 'eq.vaaben') return json([{ subjekt_type: 'slaegt', subjekt_id: 2, objekt_id: 9 }]);
      if (sti === 'relation' && q.get('rolle') === 'eq.afbildet' && q.get('objekt_type') === 'eq.coat_of_arms') {
        return json([{ subjekt_id: 90, objekt_id: 9, periode_raw: null, kvalifikator: { maerke: true } }]);
      }
      if (sti === 'media' && q.get('id')?.includes('90')) return json([{ id: 90, slags: 'våben', titel: 'Opdigtet skjold', storage_path: 'e2e/90.png', maa_publiceres: true, upload_status: 'klar' }]);
    }
    if (sti === 'rpc/narrative_record_contract_version') return json(2);
    if (sti === 'rpc/public_personvaaben') return json({ baerere: [], arvinger: [] });
    if (sti.startsWith('rpc/public_person_source_coordinates')) return json(koordinater);
    if (sti === 'rpc/public_person_kreds') {
      return json(kredsSvar(raekker({
        personer: personer.map(personRaekke), familiemedlemmer: familie as Raekker['familiemedlemmer'], kilder: TABLE_FIXTURES.source as Raekker['kilder'],
        koordinater: koordinater as Raekker['koordinater'], ...SKEMA, ...(medlemmer ? { slaegter_uden_linje: medlemmer } : {}),
      }), (req.postDataJSON() as { p_person_id: string }).p_person_id));
    }
    return json(slaegtRpc(sti, { person: personer, family_member: familie, ...(medlemmer ? { medlem_uden_linje: medlemmer } : {}) }) ?? TABLE_FIXTURES[sti] ?? []);
  });
  return tilstand;
}

// Forsidens fil fra dengang, slægten var udgivet: den må ikke vise dens personer, når den er skjult igen.
const bio = (id: number, tekst: string) => ({ person_id: id, source_id: 1, source_year: 2012, record_order: 1, source_record_ref: `r${id}`, source_label: 'DAA 2012-14',
  record_label: 'Post', narrative_text: `${tekst} ${'Resten af den opdigtede tekst gør den lang nok til et blad på forsiden. '.repeat(8)}`, citation_label: 'DAA 2012-14', provenance_kind: 'source_record' });
const GAMMEL_FIL = {
  version: 3, genereret: new Date().toISOString(), personIder: PERSONER.map((p) => String(p.id)),
  bios: { komplet: true, data: { kontrakt: 2, fejlede: [], rows: [
    bio(1, 'Otto drev en opdigtet mølle ved en opdigtet å og skrev breve om vejret til sine naboer gennem mange år.'),
    bio(11, 'Asger af slægten Ask byggede en opdigtet bro over en opdigtet å og førte regnskab med alle, der gik over den.')] } },
  haendelser: { komplet: true, data: { rows: [], narrativer: [], sources: [] } },
  livsdato: { komplet: true, data: { facts: [], conclusions: [], assertions: [] } },
  historier: { komplet: true, data: { rows: [], kilder: [], sources: [] } },
  naevnt: { komplet: true, data: [[], [], []] }, billeder: { komplet: true, data: [] },
};

const register = (page: Page) => page.getByRole('region', { name: 'Slægtsregistret' });
async function logInd(page: Page) {
  await page.getByRole('button', { name: 'Log ind' }).first().click();
  const dialog = page.getByRole('dialog', { name: 'Log ind' });
  await dialog.getByLabel('E-mail').fill(REDAKTOER.epost);
  await dialog.getByLabel('Adgangskode').fill('opdigtet-kode');
  await dialog.getByRole('button', { name: 'Log ind' }).click();
  await expect(dialog).toHaveCount(0);
}

for (const status of ['inactive', 'afventer'] as const) {
  test(`${status}, gæst: siden er som før, og den skjulte slægt nævnes ingen steder`, async ({ page }) => {
    test.setTimeout(90_000); // fire sider i træk
    await mock(page, status);
    await page.route('**/api/forside-data', (route) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(GAMMEL_FIL) }));
    await page.goto('/');
    await expect(page.getByText(/opdigtet mølle/).first()).toBeVisible({ timeout: 30_000 });
    await expect(register(page).getByText('3 personer · 2 linjer')).toBeVisible({ timeout: 30_000 });
    await expect(register(page).getByRole('link', { name: /Reventlow/ })).toBeVisible();
    await expect(page.locator('body')).not.toContainText(/\bAsk\b|Asger|S9/);
    await page.goto('/slaegt/reventlow/stamtrae');
    await expect(page.getByRole('heading', { level: 1, name: 'Stamtræ' })).toBeVisible({ timeout: 30_000 });
    await expect(page.locator('body')).not.toContainText(/\bAsk\b|S9/);
    // Holger har en linje i begge slægter; kun den synlige står der.
    await page.goto('/person/3');
    await expect(page.getByText('Slægten Reventlow · Den unge linje')).toBeVisible({ timeout: 30_000 });
    await page.waitForLoadState('networkidle');
    await expect(page.locator('body')).not.toContainText(/\bAsk\b|S9/);
    await page.goto('/soeg');
    await expect(page.getByRole('button', { name: 'Hele slægten' })).toBeVisible({ timeout: 30_000 });
    await expect(page.locator('body')).not.toContainText(/\bAsk\b|S9/);
  });
}

test('ikke udgivet, gæst, og slægtslisten hænger: Reventlow nævnes straks, den skjulte slægt aldrig', async ({ page }) => {
  const t = await mock(page, 'inactive', 'haenger');
  await page.goto('/person/3'); // Holger har en linje i begge slægter
  await expect(page.getByText('Slægten Reventlow · Den unge linje')).toBeVisible({ timeout: 30_000 });
  await expect.poll(() => t.kald.includes('slaegt'), { timeout: 15_000 }).toBe(true); // siden venter nu på listen
  await expect(page.getByRole('link', { name: 'Vis i stamtræet' }).first()).toHaveAttribute('href', '/slaegt/reventlow/stamtrae?fokus=3');
  await expect(page.locator('body')).not.toContainText(/\bAsk\b|S9/);
  t.slip();
  await page.waitForLoadState('networkidle');
  await expect(page.getByText('Slægten Reventlow · Den unge linje')).toBeVisible();
  await expect(page.locator('body')).not.toContainText(/\bAsk\b|S9/);
});

test('ikke udgivet, gæst: adressen findes ikke, og slægtens data hentes ikke', async ({ page }) => {
  const t = await mock(page, 'inactive');
  await page.goto('/slaegt/ask');
  await expect(page.getByRole('heading', { level: 1, name: /findes ikke/ })).toBeVisible({ timeout: 30_000 });
  expect(t.kald.filter((k) => k !== 'slaegt')).toEqual([]);
  await expect(page).toHaveTitle(/findes ikke|Danmarks Adels Aarbog/);
  await expect(page).not.toHaveTitle(/Ask/);
});

test('ikke udgivet, redaktør: ser slægten mærket efter login, og den er væk igen efter logout', async ({ page }) => {
  await mock(page, 'inactive');
  await page.goto('/');
  await expect(register(page).getByRole('link', { name: /Reventlow/ })).toBeVisible({ timeout: 30_000 });
  await logInd(page);
  const kort = register(page).getByRole('link', { name: /Ask/ });
  await expect(kort).toContainText('Ikke udgivet', { timeout: 30_000 });
  await expect(kort).toContainText('4 personer');
  await kort.click();
  await expect(page).toHaveURL('/slaegt/ask');
  await expect(page.getByRole('heading', { level: 1, name: 'Ask' })).toBeVisible();
  await expect(page.getByText('Ikke udgivet').first()).toBeVisible();
  await page.goto('/person/12'); // en ægtefælle uden linje
  await expect(page.getByText('Ask: ikke udgivet')).toBeVisible({ timeout: 30_000 });
  await page.goto('/');
  await expect(register(page).getByRole('link', { name: /Ask/ })).toBeVisible({ timeout: 30_000 });
  await page.getByRole('button', { name: /Log ud/ }).first().click();
  await expect(page.getByRole('button', { name: 'Log ind' }).first()).toBeVisible();
  await expect(register(page).getByRole('link', { name: /Ask/ })).toHaveCount(0);
});

test('udgivet, gæst: slægten har sine egne sider, og Reventlow sine', async ({ page }) => {
  const t = await mock(page, 'historical');
  await page.goto('/');
  await expect(register(page).getByRole('link', { name: /Ask/ })).toContainText('4 personer', { timeout: 30_000 });
  await expect(register(page).getByRole('link', { name: /Reventlow/ })).toContainText('3 personer · 2 linjer');
  await expect(page.locator('body')).not.toContainText(/uddød|Ikke udgivet/i);

  await page.goto('/slaegt/ask');
  await expect(page.getByText(/4 personer · 0 besiddelser/)).toBeVisible({ timeout: 30_000 });
  await page.goto('/slaegt/reventlow');
  await expect(page.getByText(/3 personer · 0 besiddelser/)).toBeVisible({ timeout: 30_000 }); // godset har ingen ejer og hører ikke under en slægt
  await page.goto('about:blank'); // så forsidens sene kald ikke tælles med
  t.kald.length = 0;
  await page.goto('/slaegt/ask/stamtrae');
  await expect(page.getByRole('heading', { level: 1, name: 'Stamtræ' })).toBeVisible({ timeout: 30_000 });
  await expect(page.getByText('Asger Eksempel').first()).toBeVisible();
  await expect(page.getByText('Otto Eksempel')).toHaveCount(0);
  expect(t.kald[0]).toBe('slaegt'); // ét kald først; hele slægtens data, når den findes
  expect(t.kald.filter((k) => k === 'slaegt')).toHaveLength(1);
  await expect(page.getByRole('link', { name: 'Præsensliste' })).toHaveCount(0);

  await page.goto('/slaegt/reventlow/stamtrae');
  await expect(page.getByText('Otto Eksempel').first()).toBeVisible({ timeout: 30_000 });
});

test('udgivet: personsiden siger personens egen slægt, og stamtræet følger med', async ({ page }) => {
  await mock(page, 'historical');
  const trae = () => page.getByRole('link', { name: /stamtræet/ }).first();
  await page.goto('/person/11');
  await expect(page.getByText('Slægten Ask', { exact: true })).toBeVisible({ timeout: 30_000 }); // linjen, der hedder som slægten, nævnes ikke
  await expect(trae()).toHaveAttribute('href', '/slaegt/ask/stamtrae?fokus=11');
  await page.goto('/person/12');
  await expect(trae()).toHaveAttribute('href', '/slaegt/ask/stamtrae?fokus=12', { timeout: 30_000 });
  await expect(page.getByText(/^Slægten /)).toHaveCount(0);
  await page.goto('/person/3');
  await expect(page.getByText('Slægterne Ask, Reventlow · Den unge linje')).toBeVisible({ timeout: 30_000 });
  await expect(trae()).toHaveAttribute('href', '/slaegt/ask/stamtrae?fokus=3');
  await trae().click();
  await expect(page.getByRole('heading', { level: 1, name: 'Stamtræ' })).toBeVisible({ timeout: 30_000 });
  await expect(page).toHaveURL('/slaegt/ask/stamtrae?fokus=3');
});

test('udgivet: den, bogen regner til slægten uden linje, står på slægtens sider og har dens navn og våben', async ({ page }, info) => {
  test.setTimeout(90_000); // fire sider i træk
  await mock(page, 'historical', 'ok', 'med feltet');
  await page.goto('/slaegt/ask');
  await expect(page.getByText(/6 personer · /)).toBeVisible({ timeout: 30_000 }); // de fire fra før, Frode og hans kone
  await expect(page.getByText(/linjer/)).toHaveCount(0); // linjetallet er uændret: Asks eneste linje er slægten selv
  await page.waitForLoadState('networkidle');
  await info.attach('slaegtsside', { body: await page.screenshot({ fullPage: true }), contentType: 'image/png' });
  await page.goto('/person/14');
  await expect(page.getByText('Slægten Ask', { exact: true })).toBeVisible({ timeout: 30_000 });
  await expect(page.locator('aside img[src*="e2e/90.png"]')).toBeVisible();
  await expect(page.getByRole('link', { name: /stamtræet/ }).first()).toHaveAttribute('href', '/slaegt/ask/stamtrae?fokus=14');
  await info.attach('personside', { body: await page.screenshot({ fullPage: true }), contentType: 'image/png' });
  await page.goto('/person/16'); // hans kone har ikke selv slægtens navn, men står i dens stamtræ
  await expect(page.getByRole('link', { name: /stamtræet/ }).first()).toHaveAttribute('href', '/slaegt/ask/stamtrae?fokus=16', { timeout: 30_000 });
  await expect(page.getByText(/^Slægten /)).toHaveCount(0);
});

test('udgivet, ældre database uden feltet: personerne uden linje står som før', async ({ page }) => {
  await mock(page, 'historical', 'ok', 'aeldre database');
  await page.goto('/slaegt/ask');
  await expect(page.getByText(/4 personer · /)).toBeVisible({ timeout: 30_000 });
  await page.goto('/person/14');
  await expect(page.getByRole('heading', { level: 1, name: 'Frode Unummereret' })).toBeVisible({ timeout: 30_000 });
  await expect(page.getByText(/^Slægten /)).toHaveCount(0);
});

test('udgivet: søgningen kan afgrænses til en slægt og dens linje og siger slægten ved hvert fund', async ({ page }, info) => {
  await mock(page, 'historical');
  await page.goto('/soeg?q=Eksempel');
  await expect(page.getByRole('button', { name: 'Alle slægter' })).toBeVisible({ timeout: 30_000 });
  await expect(page.getByRole('button', { name: 'Den gamle linje' })).toHaveCount(0); // først når én slægt er valgt
  await expect(page.getByRole('link', { name: /Asger Eksempel/ })).toContainText('Ask');
  await expect(page.getByRole('link', { name: /Otto Eksempel/ })).toContainText('Reventlow · Den gamle linje');
  await expect(page.locator('main')).not.toContainText(/Reventlow · Reventlow|Ask · Ask/);
  const valg = page.getByRole('group', { name: 'Slægt' });
  await valg.getByRole('button', { name: 'Ask' }).click();
  await expect(page.getByRole('status')).toHaveText('2 personer');
  await valg.getByRole('button', { name: 'Reventlow' }).click();
  await expect(page).toHaveURL(/slaegt=ask,reventlow/);
  await valg.getByRole('button', { name: 'Ask' }).click();
  await page.getByRole('button', { name: 'Den gamle linje' }).click();
  await expect(page.getByRole('status')).toHaveText('1 person');
  await page.reload(); // valget står i adressen
  await expect(page.getByRole('button', { name: 'Den gamle linje' })).toHaveAttribute('aria-pressed', 'true', { timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('afgraenset.png') });
});

test('udgivet: slægten er selv et fund, og »Søg i Ask« finder de samme personer, som dens forside tæller', async ({ page }, info) => {
  await mock(page, 'historical');
  await page.goto('/soeg?q=ask');
  const fund = page.getByRole('region', { name: 'Resultater' }).getByRole('link', { name: 'Ask', exact: true });
  await expect(fund).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('slaegt-som-fund.png') });
  await fund.click();
  await expect(page.getByText(/^4 personer · /)).toBeVisible({ timeout: 30_000 });
  await page.getByRole('link', { name: 'Søg i Ask' }).click();
  await expect(page.getByRole('status')).toHaveText('4 personer');
  await expect(page.getByRole('link', { name: /Berta Prøvesen/ })).toBeVisible(); // ægtefællen uden slægt
  await page.setViewportSize({ width: 390, height: 844 });
  await expect(page.getByRole('group', { name: 'Valgte slægter' }).getByRole('button', { name: 'Ask' })).toBeVisible();
  await page.screenshot({ path: info.outputPath('telefon.png') });
});

for (const listen of ['tom', 'fejl'] as const) {
  test(`slægtslisten er ${listen}: Reventlow virker, menuen siger det, og en ny slægts adresse kan prøves igen`, async ({ page }) => {
    const t = await mock(page, 'historical', listen);
    await page.goto('/');
    await expect(register(page).getByRole('link', { name: /Reventlow/ })).toContainText('personer', { timeout: 30_000 });
    await expect(register(page).getByRole('link', { name: /Ask/ })).toHaveCount(0);
    await page.getByRole('link', { name: 'Slægter', exact: true }).first().click();
    await expect(page.getByText('De øvrige slægter kunne ikke hentes.')).toBeVisible();
    await page.goto('/slaegt/ask');
    await expect(page.getByText('Slægterne kunne ikke hentes.')).toBeVisible({ timeout: 30_000 });
    t.listen = 'ok';
    await page.getByRole('button', { name: 'Prøv igen' }).click();
    await expect(page.getByRole('heading', { level: 1, name: 'Ask' })).toBeVisible({ timeout: 30_000 });
  });
}

test('skrivemåder: redaktøren opretter én, slægtens side viser den, og søgningen finder på tværs; fjernet er alt som før', async ({ page }, info) => {
  test.setTimeout(90_000);
  await mock(page, 'historical');
  let former: { id: number; tekst: string }[] = [];
  const skrevet: unknown[] = [];
  const json = (body: unknown) => ({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  await page.route(/\/rest\/v1\/(fact|conclusion|assertion)\?/, (route) => {
    const url = new URL(route.request().url());
    if (url.pathname.endsWith('/fact')) return route.fulfill(json(url.searchParams.get('faktatype') === 'eq.navneform' ? former.map((f) => ({ id: f.id, subjekt_id: 20 })) : []));
    if (url.pathname.endsWith('/conclusion')) return route.fulfill(json(former.map((f) => ({ target_id: f.id, valgt_assertion_id: f.id + 100 }))));
    return route.fulfill(json(former.map((f) => ({ id: f.id + 100, vaerdi_tekst: f.tekst }))));
  });
  await page.route('**/rest/v1/rpc/red_tilfoej_navneform', (route) => {
    const args = route.request().postDataJSON() as { p_form: string };
    skrevet.push(args);
    former = [...former, { id: 500 + former.length, tekst: args.p_form }];
    return route.fulfill(json({ fact_id: 500 }));
  });
  await page.route('**/rest/v1/rpc/red_tilbagetraek_fakta', (route) => { former = []; return route.fulfill(json(null)); });

  await page.goto('/soeg?q=Asger%20Ask');
  await expect(page.getByText('Ingen hedder »Asger Ask«')).toBeVisible({ timeout: 30_000 });
  await logInd(page);
  await page.goto('/redaktion/slaegt/21');
  const afsnit = page.getByRole('region', { name: 'Skrivemåder af Ask' });
  await expect(afsnit).toBeVisible({ timeout: 30_000 });
  await afsnit.getByLabel(/Ny skrivemåde/).fill('Eksempel');
  await afsnit.getByLabel('Kilde').selectOption({ index: 1 });
  await afsnit.getByLabel('Trykt side').fill('55');
  await page.screenshot({ path: info.outputPath('redaktion.png'), fullPage: true });
  await afsnit.getByRole('button', { name: 'Tilføj skrivemåde' }).click();
  await expect(afsnit.getByRole('button', { name: 'Fjern skrivemåden Eksempel' })).toBeVisible();
  expect(skrevet).toEqual([expect.objectContaining({ p_lineage_id: 20, p_form: 'Eksempel', p_side_trykt: '55' })]);

  await page.goto('/slaegt/ask');
  await expect(page.getByText('Skrives også Eksempel')).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('slaegt.png') });
  await page.goto('/soeg?q=Asger%20Ask');
  await expect(page.getByRole('link', { name: /Asger Eksempel/ })).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('soeg.png') });

  await page.goto('/redaktion/slaegt/21');
  await afsnit.getByRole('button', { name: 'Fjern skrivemåden Eksempel' }).click();
  await page.getByRole('button', { name: 'Fjern skrivemåden', exact: true }).click();
  await expect(afsnit.getByRole('button', { name: /Fjern skrivemåden/ })).toHaveCount(0);
});

test('våben på en person: både bæreren og en arving viser det på personsiden', async ({ page }) => {
  await mock(page, 'historical', 'ok', 'med feltet');
  // Reventlow har intet våben i prøven, så billedet kan kun komme fra personen selv.
  let svar: { baerere: object[]; arvinger: number[][] } = { baerere: [], arvinger: [] };
  await page.route('**/rest/v1/rpc/public_personvaaben', (route) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(svar) }));
  const vaaben = page.locator('aside img[src*="e2e/90.png"]');
  await page.goto('/person/1');
  await expect(page.getByText(/Den gamle linje/).first()).toBeVisible({ timeout: 30_000 });
  await page.waitForLoadState('networkidle');
  await expect(vaaben).toHaveCount(0);
  for (const nyt of [
    { baerere: [{ relation_id: 1, person_id: 1, vaaben_id: 9, nedarves: false, navn: 'Otto Eksempel', slaegter: [1] }], arvinger: [] },
    { baerere: [], arvinger: [[1, 9]] },
  ]) {
    svar = nyt;
    await page.reload();
    await expect(vaaben).toBeVisible();
  }
});
