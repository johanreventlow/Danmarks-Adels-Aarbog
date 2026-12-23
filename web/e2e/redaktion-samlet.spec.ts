import { expect, test, type Page } from '@playwright/test';
import type { HistorikSaet } from '../../packages/core/src/fortrydelse';
import { logIndSomRedaktoer, mockRedaktion, REDAKTOER, SAMLET, tilfoejSamletPerson, type RedMock } from './fixtures';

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
    await expect(panel.getByTestId('laeserne-ser')).toHaveText('Læserne ser den i leveårene');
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
