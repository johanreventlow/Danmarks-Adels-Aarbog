import { expect, test, type Page } from '@playwright/test';
import { personRaekke } from '../src/test/kredsSvar';
import { SLAEGT, slaegtRpc, TABLE_FIXTURES } from './fixtures';

// Slægtens side og kort henter kun slægtens udsnit, når der er flere slægter (#622 punkt 1b, trin 2). Opdigtede data; ingen kald når nettet.
const NAVNE: Record<number, string> = { 1: 'Otto Eksempel', 2: 'Karen Prøvesen', 3: 'Asger Eksempel', 4: 'Berta Prøvesen' };
const personer = (ider: number[]) => ider.map((id) => personRaekke({ id, visning_navn: NAVNE[id], visning_fuldt_navn: NAVNE[id], visning_foedt: '1700', visning_doed: '1760' }));
const SLAEGTER = { 1: [1, 2], 2: [3, 4] } as Record<number, number[]>;
const familie = (ider: number[]) => ider.map((person_id) => ({ family_id: ider[0], person_id, rolle: 'partner', ordinal: 1, konfidens: 'sikker' }));
const linje = (id: number, slaegt_id: number, navn: string) => ({ id, source_id: 1, kode: null, navn, canonical_label: navn, slaegt_id, slaegtsnavn: navn, parent_lineage_id: null });
const udenLinje = (ider: number[]) => ider.map((person_id) => ({ person_id, slaegt_id: person_id < 3 ? 1 : 2 }));
const tom = { fakta: [], konklusioner: [], paastande: [] };
const udsnit = (id: number) => ({
  version: 1, slaegter: [id], kant: [], personer: personer(SLAEGTER[id]), familiemedlemmer: familie(SLAEGTER[id]), koordinater: [], slaegter_uden_linje: udenLinje(SLAEGTER[id]),
  ugifte_familier: [], samme_som: [], postmarkeringer: [], skilsmisser: tom, foedenavne: tom, adelsnavne: tom, foraeldre_ukendt: { ...tom, henvisninger: [] },
});
const ALLE = [1, 2, 3, 4];

/** Alle kald i rækkefølge. `fejl` er databasens svar på udsnittet i stedet for det rigtige; `helePaa` holder svaret på hele registret tilbage. */
async function mock(page: Page, fejl: () => { status: number; code: string } | null = () => null, helePaa: Promise<unknown> | null = null, familier = [...familie([1, 2]), ...familie([3, 4])]): Promise<string[]> {
  const set: string[] = [];
  await page.route('**/rest/v1/**', async (route) => {
    const url = new URL(route.request().url());
    const sti = url.pathname.split('/rest/v1/')[1] ?? '';
    set.push(sti);
    if (helePaa && sti === 'rpc/public_slaegt_personer') await helePaa;
    const json = (body: unknown, status = 200) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(body) });
    if (sti === 'slaegt') return json([SLAEGT, { id: 2, slug: 'ask', navn: 'Ask', sorteringsnavn: 'Ask', status: 'historical' }]);
    if (sti === 'rpc/public_slaegt_udsnit') {
      const f = fejl();
      return f ? json({ code: f.code, message: 'opdigtet' }, f.status) : json(udsnit(Number(url.searchParams.get('p_slaegt_id'))));
    }
    if (sti === 'rpc/public_besiddelse_slaegter') return json({ besiddelser: [{ estate_id: 7, slaegter: [2] }, { estate_id: 8, slaegter: [] }] });
    if (sti === 'estate') return json([7, 8].map((id) => ({ id, navn: `Prøvegård ${id}`, slags: 'gods', sted_id: null, godssted_id: id })));
    if (sti === 'place') return json([7, 8].map((id) => ({ id, navn: `Prøveby ${id}`, lat: 55 + id / 10, lon: 11, parent_id: null, type: 'by', koord_sikkerhed: 'sikker', wikidata_qid: null, koord_kilde: null })));
    if (sti === 'relation' && url.searchParams.get('objekt_type') === 'eq.estate' && url.searchParams.get('subjekt_type') === 'eq.person') {
      return json([{ id: 1, subjekt_id: 3, objekt_id: 7, rolle: 'ejer', periode_raw: null }]); // Asgers gård; den anden har ingen kendt ejer
    }
    if (sti === 'lineage') return json([linje(10, 1, 'Reventlow'), linje(20, 2, 'Ask')]);
    if (sti === 'rpc/narrative_record_contract_version') return json(2);
    return json(slaegtRpc(sti, { person: personer(ALLE), family_member: familier, medlem_uden_linje: udenLinje(ALLE) }) ?? TABLE_FIXTURES[sti] ?? []);
  });
  return set;
}
const antal = (set: string[], sti: string) => set.filter((s) => s === `rpc/${sti}`).length;
const HELE = ['public_slaegt_personer', 'public_slaegt_familier', 'public_person_source_coordinates_samlet'];
const hele = (set: string[]) => HELE.map((s) => antal(set, s));
const overskrift = '2 personer · 1 besiddelse';

for (const [slug, navn, fremmed] of [['reventlow', 'Reventlow', 'Asger Eksempel'], ['ask', 'Ask', 'Otto Eksempel']]) {
  test(`${navn}s side: ét udsnit, og ikke hele registret`, async ({ page }) => {
    const set = await mock(page);
    await page.goto(`/slaegt/${slug}`);
    await expect(page.getByText(slug === 'ask' ? overskrift : '2 personer · 0 besiddelser')).toBeVisible({ timeout: 15_000 }); // Prøvegård 8 har ingen ejer og hører ikke under en slægt
    await page.waitForLoadState('networkidle');
    expect([antal(set, 'public_slaegt_udsnit'), antal(set, 'public_besiddelse_slaegter'), ...hele(set)]).toEqual([1, 1, 0, 0, 0]);
    expect(set.filter((s) => s === 'slaegt')).toHaveLength(1);
    await expect(page.locator('body')).not.toContainText(fremmed);
  });
}

test('kortet viser slægtens besiddelser, uden hele registret', async ({ page }) => {
  const set = await mock(page);
  await page.goto('/slaegt/ask/besiddelser?visning=kort');
  await expect(page.getByText(/Ask/).first()).toBeVisible({ timeout: 15_000 });
  await expect(page.getByText('1 sted', { exact: true })).toBeVisible(); // kun Asks gård, ikke den uden kendt ejer
  await page.waitForLoadState('networkidle');
  expect([antal(set, 'public_slaegt_udsnit'), ...hele(set)]).toEqual([1, 0, 0, 0]);
});

test('fra slægtens side til søgningen hentes hele registret, og tilbage uden et nyt udsnit', async ({ page }) => {
  const set = await mock(page);
  await page.goto('/slaegt/ask');
  await expect(page.getByText(overskrift)).toBeVisible({ timeout: 15_000 });
  expect(hele(set)).toEqual([0, 0, 0]);
  await page.getByRole('link', { name: 'Personer', exact: true }).first().click();
  await expect.poll(() => hele(set)).toEqual([1, 1, 1]);
  await page.goBack();
  await expect(page.getByText(overskrift)).toBeVisible();
  expect(antal(set, 'public_slaegt_udsnit')).toBe(1);
});

test('databasen har ikke funktionen: siden virker med hele registret', async ({ page }) => {
  const set = await mock(page, () => ({ status: 404, code: 'PGRST202' }));
  await page.goto('/slaegt/ask');
  await expect(page.getByText(overskrift)).toBeVisible({ timeout: 15_000 });
  expect([antal(set, 'public_slaegt_udsnit'), ...hele(set)]).toEqual([1, 1, 1, 1]);
});

test('databasen er presset: ét genforsøg, så fejlskærmen uden det større kald, og »Prøv igen« virker', async ({ page }) => {
  let nede = true;
  const set = await mock(page, () => (nede ? { status: 500, code: '57014' } : null));
  await page.goto('/slaegt/ask');
  const igen = page.getByRole('button', { name: 'Prøv igen' });
  await expect(igen).toBeVisible({ timeout: 15_000 });
  expect([antal(set, 'public_slaegt_udsnit'), ...hele(set)]).toEqual([2, 0, 0, 0]);
  nede = false;
  await igen.click();
  await expect(page.getByText(overskrift)).toBeVisible({ timeout: 15_000 });
});

test.describe('stamtræet: slægten først, resten bagefter', () => {
  const aabn = async (page: Page, sti = '/slaegt/ask/stamtrae') => {
    let slip!: () => void;
    const set = await mock(page, () => null, new Promise<void>((r) => { slip = r; }));
    await page.goto(sti);
    const trae = page.getByRole('group', { name: /^Stamtræet\./ });
    await expect(trae.getByRole('link', { name: /Asger/ })).toBeVisible({ timeout: 15_000 });
    return { set, slip, trae };
  };
  test('træet vises, mens hele registret mangler, og står stille, når det kommer', async ({ page }) => {
    const { set, slip, trae } = await aabn(page);
    await expect.poll(() => hele(set)).toEqual([1, 1, 1]);
    expect([antal(set, 'public_slaegt_udsnit'), antal(set, 'public_besiddelse_slaegter')]).toEqual([1, 0]);
    await page.waitForTimeout(700); // træet glider på plads, når det åbner
    const kort = trae.getByRole('link', { name: /Asger/ }), foer = await kort.boundingBox(), sti = page.url();
    await expect(page.locator('body')).not.toContainText('Henter resten');
    slip();
    await page.waitForLoadState('networkidle');
    expect([await kort.boundingBox(), page.url()]).toEqual([foer, sti]);
    expect(antal(set, 'public_slaegt_udsnit')).toBe(1);
  });
  for (const bredde of [1280, 375]) {
    test(`»I familie?« venter med en besked, der kan fortrydes med tastaturet (${bredde} px)`, async ({ page }) => {
      await page.setViewportSize({ width: bredde, height: 800 });
      const { slip, trae } = await aabn(page);
      const spoerg = async () => {
        await page.getByRole('button', { name: 'I familie?' }).click();
        await trae.getByRole('link', { name: /Berta/ }).click();
      };
      await spoerg();
      const besked = page.getByRole('status').filter({ hasText: 'Henter resten af stamtræet' });
      await expect(besked).toBeInViewport();
      expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
      await besked.getByRole('button', { name: 'Fortryd' }).focus();
      await page.keyboard.press('Enter');
      await expect(besked).toBeHidden();
      await trae.getByRole('link', { name: /Berta/ }).click();
      await expect(besked).toBeVisible();
      slip();
      await expect(besked).toBeHidden();
      await expect(page.getByRole('link', { name: 'Se hele svaret' }).or(page.getByText(/ikke (fundet|registreret)|ingen/i)).first()).toBeVisible();
    });
  }
  test('Aarbogens kolonner kommer, når resten er hentet', async ({ page }) => {
    const { slip } = await aabn(page);
    await page.getByRole('button', { name: 'Aarbogen', exact: true }).click();
    await expect(page.getByRole('status').filter({ hasText: 'Henter…' })).toBeVisible();
    slip();
    await expect(page.getByRole('status').filter({ hasText: 'Henter…' })).toBeHidden();
    await expect(page.getByText('Asger Eksempel').first()).toBeVisible();
  });
  // Berta er født i Ask som Asgers datter og gift ind i Reventlow (#792).
  test('Aarbogen stopper ved en indgiftet, hendes slægt åbner med hende i midten, og Tilbage fører tilbage', async ({ page }) => {
    await mock(page, () => null, null, [...familie([1, 4]), ...familie([3]), { ...familie([3])[0], person_id: 4, rolle: 'barn' }]);
    await page.goto('/slaegt/reventlow/stamtrae?fokus=4');
    await page.getByRole('button', { name: 'Aarbogen', exact: true }).click();
    const vej = page.getByRole('link', { name: /slægt: Ask/ });
    await expect(vej).toBeVisible();
    await expect(page.getByText('Forældre', { exact: true })).toHaveCount(0);
    await vej.click();
    await expect(page).toHaveURL('/slaegt/ask/stamtrae?fokus=4');
    await expect(page.getByText('Forældre', { exact: true })).toBeVisible();
    await expect(vej).toHaveCount(0);
    await page.goBack();
    await expect(page).toHaveURL('/slaegt/reventlow/stamtrae?fokus=4');
    await expect(vej).toBeVisible();
  });
});
