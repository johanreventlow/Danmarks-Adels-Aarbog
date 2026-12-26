import { expect, test, type Page } from '@playwright/test';
import type { HistorikSaet } from '../../packages/core/src/fortrydelse';
import { EMBEDE_ORG, logIndSomRedaktoer, mockRedaktion, REDAKTOER, SAMLET, tilfoejSamletPerson, tilladEmbeder, type RedMock } from './fixtures';

// Den samlede personside i redaktionen (#552, etape 2) i en rigtig browser: fra linjen til formularen, kvitteringen og
// fortrydelsen. Alle Supabase-kald er mocket som i redaktion-tillid.spec.ts, og personen er opdigtet. Skrivningerne ændrer
// prøvens egne tabeller, så det, siden viser bagefter, kun kan komme fra en ny hentning.

const NY_PAASTAND = 900500;
const saet = (id: number, over: Partial<HistorikSaet>): HistorikSaet => ({
  id, tidspunkt: '2026-01-02T10:00:00Z', aktoer: 'Eksempelredaktør', operation: 'fortryd', handling: null, reverteret_af: null, reverterer_id: null,
  antal_poster: 1, poster: [{ type: 'person', id: SAMLET.ny, navn: 'Eksempel Holger' }], linjer: [], antal_linjer: 0, tekstpublicering: [], ...over,
});

// Som databasen: en ny påstand med sin kilde bliver den valgte, og leveårene følger med. Fortrydelsen sætter det hele tilbage.
function tilladRetOgFortryd(mock: RedMock): void {
  mock.tillad.red_edit_oplysning = (b) => {
    const foer = { ...mock.tabeller };
    const t = mock.tabeller;
    t.assertion = [...t.assertion, { id: NY_PAASTAND, target_type: 'fact', target_id: SAMLET.doedFakta, vaerdi_tekst: b.p_vaerdi, date_raw: b.p_date_raw,
      date_min: b.p_date_min, date_max: b.p_date_max, date_qualifier: null, uforanderlig: false }];
    t.citation = [...t.citation, { assertion_id: NY_PAASTAND, source_id: SAMLET.kildeNy, side: null, side_trykt: b.p_side_trykt, citat_tekst: null, citat_dato: null,
      kvalitet: 'sekundær', source: { titel: 'Eksempel-aarbogen', udgave: 'DAA Eksempel 1950', slags: 'DAA-udgave' } }];
    t.conclusion = t.conclusion.map((k) => (k.target_type === 'fact' && k.target_id === SAMLET.doedFakta ? { ...k, valgt_assertion_id: NY_PAASTAND } : k));
    t.person = t.person.map((p) => (p.id === SAMLET.ny ? { ...p, visning_doed: String(b.p_vaerdi) } : p));
    mock.tillad.red_fortryd_change_set = () => {
      mock.tabeller = foer;
      return { body: { reversal_change_set: 900599, divergenser: 0 }, saet: saet(900599, { reverterer_id: 900501 }) };
    };
    return { body: { ny_assertion_id: NY_PAASTAND, citation_id: 900700 }, saet: saet(900501, {
      operation: 'red_edit_oplysning', handling: 'red_edit_oplysning', antal_linjer: 1,
      linjer: [{ slags: 'oplysning', op: 'UPDATE', om: 'død', modpart: null, felt: 'død', foer: '1780', efter: '1782' }],
    }) };
  };
}

// Tæller, hver gang siden tømmes og viser »Henter personen…«. Læsningerne forsinkes, så et blink ikke kan være for kort til at ses.
async function holdOejeMedBlink(page: Page): Promise<() => Promise<number>> {
  await page.route('**/rest/v1/**', async (route) => {
    if (route.request().method() === 'GET') await new Promise((r) => setTimeout(r, 150));
    await route.fallback();
  });
  await page.evaluate(() => {
    const w = window as unknown as { blink: number };
    w.blink = 0;
    new MutationObserver(() => { if (document.body.innerText.includes('Henter personen…')) w.blink++; }).observe(document.body, { childList: true, subtree: true, characterData: true });
  });
  return () => page.evaluate(() => (window as unknown as { blink: number }).blink);
}

const kvittering = (page: Page) => page.locator('[data-kvittering]');
const doed = (page: Page) => page.getByRole('region', { name: 'Liv' }).getByRole('listitem').filter({ hasText: /^Død/ });

for (const [navn, viewport] of [['computer', { width: 1280, height: 800 }], ['telefon', { width: 390, height: 844 }]] as const) {
  test(`ret_doed_fra_linje_til_fortryd, ${navn}`, async ({ page }) => {
    await page.setViewportSize(viewport);
    const mock = await mockRedaktion(page);
    tilfoejSamletPerson(mock);
    tilladRetOgFortryd(mock);
    if (navn === 'computer') { // vejen ind: linket fra den gamle personskærm
      await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}`);
      await page.getByRole('link', { name: 'Åbn samlet' }).click();
      await expect(page).toHaveURL(new RegExp(`/redaktion/person/${SAMLET.ny}/samlet$`));
    } else { // på en telefon dækker menuen og personlisten den gamle personskærm, så adressen åbnes direkte
      await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
    }
    await expect(page.getByText('* 1710 † 1780', { exact: true })).toBeVisible();
    await expect(doed(page)).toContainText('1780');
    // En redaktør starter med skrivning slået til.
    await expect(page.getByRole('button', { name: 'Øvetilstand', exact: true })).toHaveAttribute('aria-pressed', 'false');
    const blink = await holdOejeMedBlink(page);

    await page.getByRole('button', { name: 'Ret Død', exact: true }).click();
    const panel = page.getByRole('dialog', { name: 'Ret: Død' });
    await panel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
    await panel.getByLabel('Oplysning', { exact: true }).fill('1782');
    await panel.getByLabel('Kilde', { exact: true }).selectOption({ label: 'DAA Eksempel 1950' });
    await panel.getByLabel('Trykt side').fill('12');
    await panel.getByRole('radio', { name: 'Min vurdering, med henvisning til bogen' }).check();
    await expect(panel.getByTestId('laeserne-ser')).toHaveText('Læserne ser den på siden og i leveårene');
    await panel.getByRole('button', { name: 'Gem', exact: true }).click();

    // Panelet lukker, og siden viser databasens nye svar ved siden af bogens ord.
    await expect(panel).toHaveCount(0);
    await expect(page.getByText('* 1710 † 1782', { exact: true })).toBeVisible();
    await expect(doed(page)).toContainText('Redaktionens oplysning');
    await expect(doed(page)).toContainText('DAA Eksempel 1950 skriver: 1780');
    await expect(page.getByRole('button', { name: 'Ret Død', exact: true })).toBeFocused();
    await expect(kvittering(page)).toContainText('Leveårene ændrede sig fra * 1710 † 1780 til * 1710 † 1782');

    await kvittering(page).getByRole('button', { name: 'Fortryd', exact: true }).click();
    await expect(kvittering(page)).toContainText('Fortrudt:');
    await expect(page.getByText('* 1710 † 1780', { exact: true })).toBeVisible();
    await expect(doed(page)).toContainText('1780');
    await expect(doed(page)).not.toContainText('Redaktionens oplysning');

    expect(await blink()).toBe(0);
    expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_edit_oplysning', 'red_fortryd_change_set']);
    expect(mock.skrivninger[0].body).toMatchObject({ p_assertion_id: SAMLET.doedPaastand, p_vaerdi: '1782', p_date_raw: '1782', p_date_min: '1782-01-01', p_date_max: '1782-12-31',
      p_source_id: SAMLET.kildeNy, p_side_trykt: '12' });
    expect(mock.skrivninger[1].body).toEqual({ p_change_set_id: 900501, p_force: false });
    expect(mock.skrivekald).toHaveLength(2);
    expect(mock.ukendte).toEqual([]);
  });
}

test('telefon: står kvitteringen der endnu, kan knapperne i arket stadig nås', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  const mock = await mockRedaktion(page);
  tilfoejSamletPerson(mock);
  tilladRetOgFortryd(mock);
  await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
  const panel = page.getByRole('dialog', { name: 'Ret: Død' });
  await page.getByRole('button', { name: 'Ret Død', exact: true }).click();
  await panel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
  await panel.getByLabel('Oplysning', { exact: true }).fill('1782');
  await panel.getByLabel(/^Note/).fill('Eksempelnote');
  await panel.getByRole('button', { name: 'Gem', exact: true }).click();
  await expect(kvittering(page).getByRole('button', { name: 'Fortryd', exact: true })).toBeVisible();
  await expect(panel).toHaveCount(0);
  // Næste rettelse: et klik rammer kun knappen, hvis kvitteringen ikke ligger over den.
  await page.getByRole('button', { name: 'Ret Titel', exact: true }).click();
  const titel = page.getByRole('dialog', { name: 'Ret: Titel' });
  await titel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
  await expect(kvittering(page)).toContainText('Leveårene');
  await titel.getByRole('button', { name: 'Annullér' }).click({ timeout: 5000 });
  await expect(titel).toHaveCount(0);
  expect(mock.ukendte).toEqual([]);
});

test('uden rollen redaktion er der hverken link eller samlet side', async ({ page }) => {
  const mock = await mockRedaktion(page);
  tilfoejSamletPerson(mock);
  mock.tabeller.profiles = [{ id: REDAKTOER.uid, rolle: 'medlem' }];
  await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
  await expect(page.getByText(`id ${SAMLET.ny}`, { exact: true })).toBeVisible(); // den gamle personskærm
  await expect(page.getByRole('link', { name: 'Åbn samlet' })).toHaveCount(0);
  await expect(page.getByRole('region', { name: 'Liv' })).toHaveCount(0);
  expect(mock.skrivekald).toEqual([]);
  expect(mock.ukendte).toEqual([]);
});

// Embeder (#552, etape 2b): attrappen svarer som databasens red_tilfoej_embede, red_ret_embede og red_slet_relation.
const embeder = (page: Page) => page.getByRole('region', { name: 'Embeder' });
const kvitteringsTekst = (page: Page) => kvittering(page).getByTestId('kvittering-tekst');

async function udfyldTilfoej(page: Page) {
  await page.getByRole('button', { name: 'Tilføj et embede', exact: true }).click();
  const panel = page.getByRole('dialog', { name: 'Tilføj et embede' });
  await panel.getByLabel('Organisation', { exact: true }).fill('Eksempel');
  await panel.getByRole('button', { name: /^Eksempelregimentet/ }).click();
  await panel.getByLabel('Rolle', { exact: true }).fill('amtmand');
  await panel.getByLabel('Periode, som bogen skriver den (valgfri)').fill('1730–47');
  await panel.getByLabel('Kilde', { exact: true }).selectOption({ label: 'DAA Eksempel 1950' });
  await panel.getByLabel('Trykt side').fill('14');
  await panel.getByLabel('Bogens ordlyd').fill('Eksempelamtmand 1730–47');
  return panel;
}
const TILFOEJET = {
  p_person_id: SAMLET.ny, p_organisation_id: EMBEDE_ORG.id, p_rolle: 'amtmand', p_periode_raw: '1730–47', p_naevnt_som: false,
  p_source_id: SAMLET.kildeNy, p_side_trykt: '14', p_citat: 'Eksempelamtmand 1730–47',
};

test('tilfoej_ret_fjern_embede', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  const mock = await mockRedaktion(page);
  tilfoejSamletPerson(mock);
  tilladEmbeder(mock);
  await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
  await expect(embeder(page)).toContainText('Ingen embeder.');
  await expect(page.getByRole('button', { name: 'Øvetilstand', exact: true })).toHaveAttribute('aria-pressed', 'false');

  const panel = await udfyldTilfoej(page);
  await expect(panel.getByText('Læserne ser: amtmand · Eksempelregimentet, 1730–47', { exact: true })).toBeVisible();
  await panel.getByRole('button', { name: 'Gem', exact: true }).click();
  await expect(panel).toHaveCount(0);
  await expect(embeder(page).getByRole('listitem')).toContainText(['amtmand · Eksempelregimentet']);
  await expect(kvitteringsTekst(page)).toHaveText('Embede tilføjet');
  await expect(kvittering(page)).toContainText('Læserne ser: amtmand · Eksempelregimentet, 1730–47');
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_tilfoej_embede']);
  expect(mock.skrivninger[0].body).toEqual(TILFOEJET);
  const relation = mock.tabeller.relation.find((r) => r.objekt_id === EMBEDE_ORG.id)!;
  const paastand = mock.tabeller.assertion.find((a) => a.target_type === 'relation' && a.target_id === relation.id)!;

  await embeder(page).getByRole('button', { name: 'Ret amtmand · Eksempelregimentet, 1730–47', exact: true }).click();
  const ret = page.getByRole('dialog', { name: 'Ret: amtmand · Eksempelregimentet, 1730–47' });
  await ret.getByLabel('Rolle', { exact: true }).fill('overamtmand');
  await ret.getByRole('button', { name: 'Gem', exact: true }).click();
  await expect(ret).toHaveCount(0);
  await expect(embeder(page).getByRole('listitem')).toContainText(['overamtmand · Eksempelregimentet']);
  await expect(kvitteringsTekst(page)).toHaveText('Embede rettet');
  await expect(kvittering(page)).toContainText('Læserne ser: overamtmand · Eksempelregimentet, 1730–47');
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_tilfoej_embede', 'red_ret_embede']);
  expect(mock.skrivninger[1].body).toEqual({
    p_relation_id: relation.id, p_rolle: 'overamtmand', p_periode_raw: '1730–47', p_naevnt_som: false,
    p_forventet: { rolle: 'amtmand', periode_raw: '1730–47', period_type: null, valgt_assertion_id: String(paastand.id) },
  });

  // Det rettede er stadig redaktionens eget og kan fjernes.
  await embeder(page).getByRole('button', { name: 'Fjern overamtmand · Eksempelregimentet, 1730–47', exact: true }).click();
  const spoerg = page.getByRole('dialog', { name: 'Fjern embedet?' });
  await expect(spoerg).toContainText('Embede: overamtmand · Eksempelregimentet, 1730–47');
  await expect(spoerg).toContainText('Udgave: DAA Eksempel 1950');
  await expect(spoerg).toContainText('Læserne ser det ikke længere.');
  await spoerg.getByRole('button', { name: 'Fjern embedet', exact: true }).click();
  await expect(spoerg).toHaveCount(0);
  await expect(embeder(page)).toContainText('Ingen embeder.');
  await expect(kvitteringsTekst(page)).toHaveText('Embede fjernet');
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_tilfoej_embede', 'red_ret_embede', 'red_slet_relation']);
  expect(mock.skrivninger[2].body).toEqual({ p_relation_id: relation.id });
  expect(mock.skrivekald).toHaveLength(3);
  expect(mock.ukendte).toEqual([]);
});

test('findes embedet i forvejen, siger kvitteringen, at intet er ændret', async ({ page }) => {
  const mock = await mockRedaktion(page);
  tilfoejSamletPerson(mock);
  tilladEmbeder(mock);
  mock.tillad.red_tilfoej_embede(TILFOEJET); // står der, før siden åbnes
  const foer = mock.tabeller.relation;
  await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
  await expect(embeder(page).getByRole('listitem')).toHaveCount(1);
  const panel = await udfyldTilfoej(page);
  await panel.getByRole('button', { name: 'Gem', exact: true }).click();
  await expect(panel).toHaveCount(0);
  await expect(kvitteringsTekst(page)).toHaveText('Embedet stod der i forvejen med samme kilde. Intet er ændret.');
  await expect(kvittering(page)).not.toContainText('Embede tilføjet');
  await expect(embeder(page).getByRole('listitem')).toHaveCount(1);
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_tilfoej_embede']);
  expect(mock.skrivninger[0].body).toEqual(TILFOEJET);
  expect(mock.tabeller.relation).toEqual(foer);
  expect(mock.ukendte).toEqual([]);
});
