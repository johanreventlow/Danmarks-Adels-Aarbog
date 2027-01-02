import { expect, test, type Page } from '@playwright/test';
import type { HistorikPostRef, HistorikSaet } from '../../packages/core/src/fortrydelse';
import { logIndSomRedaktoer, mockRedaktion, type RedMock } from './fixtures';

// Redaktionens etape 2e (#552) i en rigtig browser: de hurtige huller på web. Sted for en vielse skiftes fra familiearket, og en
// ejer rettes fra godsets side. Begge gemmes, ses på siden og fortrydes igen. Alle Supabase-kald er mocket (fixtures.ts); en
// prøve slutter med at kræve, at intet ukendt er læst, og at netop de ventede skrivekald er sendt. Alt er opdigtet.

const kvittering = (page: Page) => page.locator('[data-kvittering]');

// Ét gemt ændringssæt, som rører to poster; derfor spørger »Fortryd«, før hele ændringen rulles tilbage.
// `handling` er det navn, databasen giver sættet: for de fleste RPC'er navnet selv, for en stedflytning »sted_flyt_fakta«.
function tilladMedFortryd(mock: RedMock, rpc: string, handling: string, poster: HistorikPostRef[], skriv: () => void): void {
  const saet = (id: number, handling: string | null, reverterer_id: number | null): HistorikSaet => ({
    id, tidspunkt: '2026-01-02T10:00:00Z', aktoer: 'Eksempelredaktør', operation: handling ?? 'fortryd', handling,
    reverteret_af: null, reverterer_id, antal_poster: poster.length, poster, tekstpublicering: [],
    // En fortrydelses eget sæt har ingen hændelser og derfor ingen linjer.
    antal_linjer: handling ? 1 : 0,
    linjer: handling ? [{ slags: 'relation', op: 'UPDATE', om: null, modpart: null, felt: 'relation', foer: null, efter: null }] : [],
  });
  const foer = { ...mock.tabeller };
  mock.tillad[rpc] = () => { skriv(); return { body: null, saet: saet(900501, handling, null) }; };
  mock.tillad.red_fortryd_change_set = () => {
    mock.tabeller = { ...foer };
    return { body: { reversal_change_set: 900599, divergenser: 0 }, saet: saet(900599, null, 900501) };
  };
}

async function fortryd(page: Page): Promise<void> {
  await kvittering(page).getByRole('button', { name: 'Fortryd' }).click();
  await page.getByRole('button', { name: 'Fortryd hele ændringen' }).click();
}

const skrivekald = (mock: RedMock) => mock.skrivninger.map((s) => s.navn);

test('skift_vielsessted: stedet for en vielse skiftes fra familiearket, ses på arket og kan fortrydes', async ({ page }) => {
  const mock = await mockRedaktion(page);
  const vielse = { id: 900072, faktatype: 'vielse', subjekt_type: 'family', subjekt_id: 900071, sted_id: 900061, place: { navn: 'Eksempel-lunden' } };
  mock.tabeller.family = [{ id: 900071, type: null }];
  mock.tabeller.family_member = [900001, -2].map((person_id) => ({ family_id: 900071, person_id, rolle: 'partner', ordinal: 1, konfidens: 'sikker' }));
  mock.tabeller.fact = [...mock.tabeller.fact, vielse];
  tilladMedFortryd(mock, 'red_flyt_fakta_sted', 'sted_flyt_fakta', [{ type: 'place', id: 900061, navn: 'Eksempel-lunden' }, { type: 'place', id: 900062, navn: 'Eksempelby' }], () => {
    mock.tabeller.fact = mock.tabeller.fact.map((f) => (f.id === vielse.id ? { ...vielse, sted_id: 900062, place: { navn: 'Eksempelby' } } : f));
  });
  await logIndSomRedaktoer(page, '/redaktion/family/900071');

  const skift = page.getByRole('button', { name: 'Skift sted for vielse' });
  await expect(page.getByText('Vielse · Eksempel-lunden')).toBeVisible();
  await skift.click();
  const dialog = page.getByRole('dialog', { name: 'Skift sted' });
  await dialog.getByPlaceholder('Søg på navn').fill('Eksempelby');
  await dialog.getByRole('option', { name: /Eksempelby/ }).click();
  await dialog.getByRole('button', { name: 'Skift sted', exact: true }).click();

  await expect(dialog).toHaveCount(0);
  // Arkets egen linje; stednavnene står også i kvitteringen.
  await expect(page.getByText('Vielse · Eksempelby')).toBeVisible();
  expect(mock.skrivninger[0].body).toMatchObject({ p_fact_ids: [900072], p_til: 900062, p_detalje: null });

  await fortryd(page);
  await expect(page.getByText('Vielse · Eksempel-lunden')).toBeVisible();
  expect(skrivekald(mock)).toEqual(['red_flyt_fakta_sted', 'red_fortryd_change_set']);
  expect(mock.ukendte).toEqual([]);
});

test('ret_ejer_fra_gods: en ejers periode rettes fra godsets side, ses i ejerlisten og kan fortrydes', async ({ page }) => {
  const mock = await mockRedaktion(page);
  mock.tabeller.conclusion = [...mock.tabeller.conclusion, { target_type: 'relation', target_id: 900021, valgt_assertion_id: 900211, status: 'afklaret' }];
  tilladMedFortryd(mock, 'red_ret_ejerforhold', 'red_ret_ejerforhold', [{ type: 'person', id: 900001, navn: 'Eksempel Nielsen' }, { type: 'estate', id: 900031, navn: 'Eksempelgård' }], () => {
    mock.tabeller.relation = mock.tabeller.relation.map((r) => (r.id === 900021 ? { ...r, periode_raw: '1742-1750' } : r));
  });
  await logIndSomRedaktoer(page, '/redaktion/estate/900031');

  const ejere = page.locator('[data-ejerliste]');
  await expect(ejere).toContainText('1740-1750');
  await ejere.getByRole('button', { name: 'Ret Eksempel Nielsen' }).click();
  const form = ejere.getByRole('group', { name: 'Ret ejerforholdet for Eksempel Nielsen' });
  await form.getByLabel('Periode, som bogen skriver den (valgfri)').fill('1742-1750');
  await form.getByRole('button', { name: 'Gem', exact: true }).click();

  await expect(form).toHaveCount(0);
  await expect(ejere).toContainText('1742-1750');
  expect(mock.skrivninger[0].body).toEqual({ p_relation_id: 900021, p_rolle: 'ejer', p_periode_raw: '1742-1750' });

  await fortryd(page);
  await expect(ejere).toContainText('1740-1750');
  expect(skrivekald(mock)).toEqual(['red_ret_ejerforhold', 'red_fortryd_change_set']);
  expect(mock.ukendte).toEqual([]);
});

test('fjern_forhold: et forhold uden børn fjernes fra personens side og kan fortrydes', async ({ page }) => {
  const mock = await mockRedaktion(page);
  mock.tabeller.family = [{ id: 900071, type: 'vielse' }];
  mock.tabeller.family_member = [900001, -2].map((person_id) => ({ family_id: 900071, person_id, rolle: 'partner', ordinal: 1, konfidens: 'sikker' }));
  tilladMedFortryd(mock, 'red_slet_familie', 'red_slet_familie', [{ type: 'person', id: 900001, navn: 'Eksempel Nielsen' }, { type: 'person', id: -2, navn: 'Eksempel Hansen' }], () => {
    mock.tabeller.family = []; mock.tabeller.family_member = [];
  });
  await logIndSomRedaktoer(page, '/redaktion/person/900001');

  const fjern = page.getByRole('button', { name: 'Fjern forholdet' });
  await fjern.click();
  await page.getByRole('dialog', { name: 'Fjern forholdet?' }).getByRole('button', { name: 'Fjern forholdet' }).click();
  await expect(fjern).toHaveCount(0);
  expect(mock.skrivninger[0].body).toEqual({ p_family_id: 900071 });

  await fortryd(page);
  await expect(fjern).toBeVisible();
  expect(skrivekald(mock)).toEqual(['red_slet_familie', 'red_fortryd_change_set']);
  expect(mock.ukendte).toEqual([]);
});

test('opret_vaaben: et våben oprettes fra søgefeltet, og dets side åbnes', async ({ page }) => {
  const mock = await mockRedaktion(page);
  mock.tabeller.coat_of_arms = [];
  tilladMedFortryd(mock, 'red_opret_vaaben', 'red_opret_vaaben', [], () => {
    mock.tabeller.coat_of_arms = [{ id: 900081, blasonering: 'En opdigtet stjerne' }];
  });
  const opret = mock.tillad.red_opret_vaaben;
  mock.tillad.red_opret_vaaben = (...a) => ({ ...opret(...a), body: 900081 });
  await logIndSomRedaktoer(page, '/redaktion/arms');

  await page.getByPlaceholder('Søg…').fill('En opdigtet stjerne');
  await page.getByRole('button', { name: '+ Opret våben »En opdigtet stjerne«' }).click();
  await expect(page).toHaveURL(/\/redaktion\/arms\/900081$/);
  await expect(page.getByText('Våben for', { exact: true })).toBeVisible();
  expect(mock.skrivninger[0].body).toEqual({ p_blasonering: 'En opdigtet stjerne' });
  expect(mock.ukendte).toEqual([]);
});

test('våben på en person: sættes for efterkommerne, står på listen, og kan fortrydes', async ({ page }) => {
  const mock = await mockRedaktion(page);
  mock.tabeller.coat_of_arms = [{ id: 900081, blasonering: 'En opdigtet stjerne' }];
  const baerere: object[] = [];
  await page.route('**/rest/v1/rpc/public_personvaaben', (route) =>
    route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ baerere, arvinger: [] }) }));
  tilladMedFortryd(mock, 'red_relation', 'red_relation', [], () => {
    mock.tabeller.relation = [...mock.tabeller.relation, { id: 900082, subjekt_type: 'person', subjekt_id: -1, objekt_type: 'coat_of_arms', objekt_id: 900081, rolle: 'vaaben' }];
    baerere.push({ relation_id: 900082, person_id: -1, vaaben_id: 900081, nedarves: true, navn: 'Eksempel Prøvesen', slaegter: [] });
  });
  const tilbage = mock.tillad.red_fortryd_change_set;
  mock.tillad.red_fortryd_change_set = (...a) => { baerere.length = 0; return tilbage(...a); };
  await logIndSomRedaktoer(page, '/redaktion/arms/900081');

  const felt = page.getByRole('textbox', { name: 'Find person' });
  await felt.fill('eksempel');
  await page.getByRole('button', { name: /^Eksempel .* · #/ }).first().click();
  const gem = page.getByRole('button', { name: 'Sæt våben' });
  await expect(gem).toBeDisabled();
  await page.getByLabel('Våbnet gælder').selectOption('vaaben');
  await gem.click();
  const linje = page.getByText('Eksempel Prøvesen og efterkommerne i mandslinjen');
  await expect(linje).toBeVisible();
  expect(mock.skrivninger[0].body).toMatchObject({ p_subjekt_type: 'person', p_objekt_type: 'coat_of_arms', p_objekt_id: '900081', p_rolle: 'vaaben' });

  await kvittering(page).getByRole('button', { name: 'Fortryd' }).click(); // rører én post: ingen ekstra bekræftelse
  await expect(linje).toHaveCount(0);
  expect(mock.ukendte).toEqual([]);
});
