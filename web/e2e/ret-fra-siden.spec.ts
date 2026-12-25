import { expect, test, type Page } from '@playwright/test';
import { EMBEDE_ORG, logIndSomRedaktoer, medPersonside, mockRedaktion, SAMLET, tilfoejSamletPerson, tilladEmbeder, type RedMock } from './fixtures';

// »Ret« fra læsernes personside (#552, etape 2d): kontakten, linjen, arbejdsbordet og tilbage igen. Alle Supabase-kald er
// mocket, og personen er opdigtet. Læsersiden regner sine fakta af de samme tabeller, som skrivningen ændrer.

const NY_PAASTAND = 900500;
const SIDE = `/person/${SAMLET.ny}`;

function tilladRetDoed(mock: RedMock): void {
  mock.tillad.red_edit_oplysning = (b) => {
    const t = mock.tabeller;
    t.assertion = [...t.assertion, { id: NY_PAASTAND, target_type: 'fact', target_id: SAMLET.doedFakta, vaerdi_tekst: b.p_vaerdi, date_raw: b.p_date_raw,
      date_min: b.p_date_min, date_max: b.p_date_max, date_qualifier: null, uforanderlig: false }];
    t.citation = [...t.citation, { assertion_id: NY_PAASTAND, source_id: SAMLET.kildeNy, side: null, side_trykt: b.p_side_trykt, citat_tekst: null, citat_dato: null,
      kvalitet: 'sekundær', source: { titel: 'Eksempel-aarbogen', udgave: 'DAA Eksempel 1950', slags: 'DAA-udgave' } }];
    t.conclusion = t.conclusion.map((k) => (k.target_type === 'fact' && k.target_id === SAMLET.doedFakta ? { ...k, valgt_assertion_id: NY_PAASTAND } : k));
    t.person = t.person.map((p) => (p.id === SAMLET.ny ? { ...p, visning_doed: String(b.p_vaerdi) } : p));
    return { body: { ny_assertion_id: NY_PAASTAND, citation_id: 900700 } };
  };
}

async function klargoer(page: Page): Promise<RedMock> {
  const mock = await mockRedaktion(page);
  tilfoejSamletPerson(mock);
  await medPersonside(page, mock);
  return mock;
}

const kontakt = (page: Page) => page.getByRole('button', { name: 'Ret denne side', exact: true });

async function somRedaktoer(page: Page): Promise<void> {
  await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
  await expect(page.getByRole('region', { name: 'Liv' })).toBeVisible();
  await page.goto(SIDE);
  await expect(kontakt(page)).toHaveAttribute('aria-pressed', 'false', { timeout: 10_000 });
  await expect(page.getByRole('link', { name: /^Ret / })).toHaveCount(0);
  await kontakt(page).click();
  await expect(kontakt(page)).toHaveAttribute('aria-pressed', 'true');
}

const ingenVandretRul = async (page: Page) =>
  expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);

for (const [navn, viewport] of [['computer', { width: 1280, height: 800 }], ['telefon', { width: 390, height: 844 }]] as const) {
  test(`ret_doed_og_tilbage, ${navn}`, async ({ page }) => {
    await page.setViewportSize(viewport);
    const mock = await klargoer(page);
    tilladRetDoed(mock);
    await somRedaktoer(page);
    const ret = page.getByRole('link', { name: 'Ret Død', exact: true });
    await expect(ret).toBeVisible();
    if (navn === 'telefon') {
      for (const l of await page.getByRole('link', { name: /^Ret / }).all()) expect((await l.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      expect((await kontakt(page).boundingBox())!.height).toBeGreaterThanOrEqual(44);
    }
    await ingenVandretRul(page);

    await ret.click();
    await expect(page).toHaveURL(new RegExp(`/redaktion/person/${SAMLET.ny}/samlet`));
    const linje = page.getByRole('region', { name: 'Liv' }).getByRole('listitem').filter({ hasText: /^Død/ });
    await expect(linje).toBeInViewport();
    const panel = page.getByRole('dialog', { name: 'Ret: Død' });
    await expect(panel).toBeVisible();
    await panel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
    await panel.getByLabel('Oplysning', { exact: true }).fill('1782');
    await panel.getByLabel('Kilde', { exact: true }).selectOption({ label: 'DAA Eksempel 1950' });
    await panel.getByLabel('Trykt side').fill('12');
    await panel.getByRole('radio', { name: 'Min vurdering, med henvisning til bogen' }).check();
    await panel.getByRole('button', { name: 'Gem', exact: true }).click();
    await expect(panel).toHaveCount(0);

    await page.locator('[data-kvittering]').getByRole('link', { name: 'Tilbage til siden' }).click();
    await expect(page).toHaveURL(new RegExp(`${SIDE}\\?udgave=${SAMLET.kildeNy}$`));
    await expect(page.getByRole('button', { name: 'DAA Eksempel 1950', exact: true })).toHaveAttribute('aria-pressed', 'true');
    await expect(page.getByText('Redaktionens oplysning: 1782', { exact: true })).toBeVisible();
    await expect(kontakt(page)).toHaveAttribute('aria-pressed', 'true'); // husket i fanen
    expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_edit_oplysning']);
    expect(mock.ukendte).toEqual([]);
  });
}

test('tilbage_til_siden_viser_den_udgave_ret_blev_trykket_i', async ({ page }) => {
  const mock = await klargoer(page);
  await somRedaktoer(page);
  const gammel = page.getByRole('button', { name: 'DAA Eksempel 1920', exact: true });
  await gammel.click();
  await expect(gammel).toHaveAttribute('aria-pressed', 'true');
  await page.getByRole('link', { name: 'Ret Født', exact: true }).click();
  await page.getByRole('link', { name: 'Tilbage til siden' }).first().click();
  await expect(page).toHaveURL(new RegExp(`${SIDE}\\?udgave=${SAMLET.kildeGammel}$`));
  await expect(gammel).toHaveAttribute('aria-pressed', 'true');
  expect(mock.skrivekald).toEqual([]);
  expect(mock.ukendte).toEqual([]);
});

test('ret_embede', async ({ page }) => {
  const mock = await klargoer(page);
  tilladEmbeder(mock);
  mock.tillad.red_tilfoej_embede({ // står der, før siden åbnes
    p_person_id: SAMLET.ny, p_organisation_id: EMBEDE_ORG.id, p_rolle: 'amtmand', p_periode_raw: '1730–47', p_naevnt_som: false,
    p_source_id: SAMLET.kildeNy, p_side_trykt: '14', p_citat: 'Eksempelamtmand 1730–47',
  });
  await somRedaktoer(page);
  await page.getByRole('link', { name: 'Ret amtmand · Eksempelregimentet, 1730–47', exact: true }).click();
  const panel = page.getByRole('dialog', { name: /^Ret: amtmand · Eksempelregimentet/ });
  await panel.getByLabel('Rolle', { exact: true }).fill('overamtmand');
  await panel.getByRole('button', { name: 'Gem', exact: true }).click();
  await expect(panel).toHaveCount(0);
  await page.locator('[data-kvittering]').getByRole('link', { name: 'Tilbage til siden' }).click();
  await expect(page.getByRole('link', { name: 'Ret overamtmand · Eksempelregimentet, 1730–47', exact: true })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Ret amtmand · Eksempelregimentet, 1730–47', exact: true })).toHaveCount(0);
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_ret_embede']);
  expect(mock.ukendte).toEqual([]);
});

test('hvor_kommer_det_fra', async ({ page }) => {
  const mock = await klargoer(page);
  await somRedaktoer(page);
  const spoerg = page.getByRole('button', { name: 'Hvor kommer det fra? Leveår' });
  await spoerg.click();
  await expect(spoerg).toHaveAttribute('aria-expanded', 'true');
  await expect(page.getByText('Årene bygger på:')).toBeVisible();
  await page.getByRole('link', { name: 'Født', exact: true }).click();
  await expect(page).toHaveURL(new RegExp(`/redaktion/person/${SAMLET.ny}/samlet`));
  await expect(page.getByRole('dialog', { name: 'Ret: Født' })).toBeVisible();
  expect(mock.skrivekald).toEqual([]);
  expect(mock.ukendte).toEqual([]);
});

// Den ældre udgaves biografi hører til den ældre post: »Ret« må ikke åbne hovedpostens.
test('ret_biografien_aeldre_udgave', async ({ page }) => {
  const mock = await klargoer(page);
  await somRedaktoer(page);
  const ret = page.getByRole('link', { name: 'Ret biografien', exact: true });
  await expect(ret).toHaveAttribute('href', `/redaktion/person/${SAMLET.ny}`);
  await page.getByRole('button', { name: 'DAA Eksempel 1920', exact: true }).click();
  await expect(page.getByText(/Opdigtet tekst fra DAA Eksempel 1920/)).toBeVisible();
  await expect(ret).toHaveAttribute('href', `/redaktion/person/${SAMLET.gammel}`);
  await ret.click();
  await expect(page).toHaveURL(new RegExp(`/redaktion/person/${SAMLET.gammel}$`));
  await expect(page.getByText(`id ${SAMLET.gammel}`, { exact: true })).toBeVisible();
  expect(mock.skrivekald).toEqual([]);
  expect(mock.ukendte).toEqual([]);
});

test('gaest_ser_intet', async ({ page }) => {
  const mock = await klargoer(page);
  const filer: string[] = [];
  page.on('request', (r) => filer.push(new URL(r.url()).pathname));
  await page.goto(`${SIDE}?udgave=${SAMLET.kildeGammel}`);
  await expect(page.getByRole('button', { name: 'DAA Eksempel 1920', exact: true })).toHaveAttribute('aria-pressed', 'true', { timeout: 10_000 });
  await expect(kontakt(page)).toHaveCount(0);
  await expect(page.getByRole('link', { name: /^Ret |redaktionen/ })).toHaveCount(0);
  await expect(page.getByRole('button', { name: /Hvor kommer det fra/ })).toHaveCount(0);
  expect(filer.filter((f) => /RetLag/.test(f))).toEqual([]);
  expect(mock.skrivekald).toEqual([]);
  expect(mock.ukendte).toEqual([]);
});

// Slutreview F2: øvetilstand holder hele turen ud på læsersiden og tilbage.
test('oevetilstand_holder_paa_turen_til_laesersiden', async ({ page }) => {
  const mock = await klargoer(page);
  tilladRetDoed(mock);
  await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
  await expect(page.getByRole('region', { name: 'Liv' })).toBeVisible();
  await page.getByRole('button', { name: 'Øvetilstand', exact: true }).click();
  await page.goto(SIDE);
  await kontakt(page).click();
  await page.getByRole('link', { name: 'Ret Død', exact: true }).click();
  await expect(page.getByRole('region', { name: 'Øvetilstand' })).toBeVisible();
  const panel = page.getByRole('dialog', { name: 'Ret: Død' });
  await panel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
  await panel.getByLabel('Oplysning', { exact: true }).fill('1782');
  await panel.getByLabel('Kilde', { exact: true }).selectOption({ label: 'DAA Eksempel 1950' });
  await panel.getByLabel('Trykt side').fill('12');
  await panel.getByRole('radio', { name: 'Min vurdering, med henvisning til bogen' }).check();
  await panel.getByRole('button', { name: 'Gem', exact: true }).click();
  await expect(page.getByText(/Øvetilstand: ville/).first()).toBeVisible();
  expect(mock.skrivekald).toEqual([]);
  expect(mock.kald.filter((k) => k.includes('red_edit_oplysning'))).toEqual([]);
});
