import { expect, test, type Locator, type Page } from '@playwright/test';
import { logIndSomRedaktoer, medPersonside, mockRedaktion, SAMLET, tilfoejSamletPerson, type RedMock } from './fixtures';

// Hele vejen (#552, etape 2c, spec 2026-12-23 §6.1): redaktøren giver en bedre begravelsesdato på den samlede side, og læserne ser
// den på personsiden under bogens ord, uanset udgaven. En registreret kilde ses, redaktørens note aldrig. Alle Supabase-kald er mocket, og personen, datoerne og kilden er opdigtede.
// Læsersiden regner sine fakta af de samme tabeller, som skrivningen ændrer.

const BEGRAVELSE = { ny: 900117, gammel: 900116 };
const NY_PAASTAND = 900500;
const DATO = { ny: '2. maj 1781', gammel: '3. maj 1781', redaktionens: '4. maj 1781' };
const KIRKEBOG = { id: 900011, titel: 'Kirkebogen for Eksempelby', udgave: null, slags: 'kirkebog', aar: null };
const NOTE = 'Eksempelnote fra redaktøren';

// Begge udgaver har en begravelsesdato, og de er uenige. Kun prøvens egne tabeller ændres.
function medBegravelser(mock: RedMock): void {
  const t = mock.tabeller;
  const paastand = (faktum: number, dato: string, dag: string) => ({ id: faktum + 300, target_type: 'fact', target_id: faktum, vaerdi_tekst: null, date_raw: dato,
    date_min: dag, date_max: dag, date_qualifier: null, uforanderlig: true });
  t.fact = [...t.fact, { id: BEGRAVELSE.ny, faktatype: 'begravelse', subjekt_type: 'person', subjekt_id: SAMLET.ny, sted_id: null, place: null }];
  t.assertion = [...t.assertion.filter((a) => a.id !== BEGRAVELSE.gammel + 300),
    paastand(BEGRAVELSE.gammel, DATO.gammel, '1781-05-03'), paastand(BEGRAVELSE.ny, DATO.ny, '1781-05-02')];
  t.conclusion = [...t.conclusion, { target_type: 'fact', target_id: BEGRAVELSE.ny, valgt_assertion_id: BEGRAVELSE.ny + 300, status: 'afklaret' }];
  t.citation = [...t.citation, { ...t.citation.find((c) => c.assertion_id === SAMLET.doedPaastand)!, assertion_id: BEGRAVELSE.ny + 300 }];
}

// Som databasen: redaktørens påstand bliver den valgte, og kilden og noten bliver dens citation.
function tilladRet(mock: RedMock): void {
  mock.tillad.red_edit_oplysning = (b) => {
    const t = mock.tabeller;
    t.assertion = [...t.assertion, { id: NY_PAASTAND, target_type: 'fact', target_id: BEGRAVELSE.ny, vaerdi_tekst: b.p_vaerdi, date_raw: b.p_date_raw,
      date_min: b.p_date_min, date_max: b.p_date_max, date_qualifier: null, uforanderlig: false }];
    t.citation = [...t.citation, { assertion_id: NY_PAASTAND, source_id: b.p_source_id ?? null, side: b.p_side_trykt ?? null, side_trykt: b.p_side_trykt ?? null, citat_tekst: b.p_kilde_fritekst,
      citat_dato: null, kvalitet: b.p_source_id ? 'sekundær' : null, source: b.p_source_id ? KIRKEBOG : null }];
    t.conclusion = t.conclusion.map((k) => (k.target_type === 'fact' && k.target_id === BEGRAVELSE.ny ? { ...k, valgt_assertion_id: NY_PAASTAND } : k));
    return { body: { ny_assertion_id: NY_PAASTAND, citation_id: 900700 } };
  };
}

const oplysning = (page: Page): Locator => page.getByText(`Redaktionens oplysning: ${DATO.redaktionens}`, { exact: true });

// Bogens dato, redaktionens oplysning og en registreret kilde står i den rækkefølge under hinanden, alle inden for skærmens bredde.
async function staarUnder(page: Page, bogensDato: string, kilde: string | null): Promise<void> {
  const bog = page.getByText(bogensDato, { exact: true });
  await expect(page.getByText(NOTE)).toHaveCount(0);
  if (!kilde) await expect(page.getByText(/^Kilde: |ikke registreret/)).toHaveCount(0);
  const top: number[] = [];
  for (const l of [bog, oplysning(page), ...(kilde ? [page.getByText(kilde, { exact: true })] : [])]) {
    await expect(l).toHaveCount(1);
    await expect(l).toBeVisible();
    const b = (await l.boundingBox())!;
    top.push(b.y);
    expect(b.x).toBeGreaterThanOrEqual(0);
    expect(b.x + b.width).toBeLessThanOrEqual(page.viewportSize()!.width);
  }
  expect(top).toEqual([...top].sort((a, b) => a - b));
  expect(new Set(top).size).toBe(top.length);
  expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
}

for (const [navn, viewport] of [['computer', { width: 1280, height: 800 }], ['telefon', { width: 390, height: 844 }]] as const) for (const registreret of [true, false]) {
  const kilde = registreret ? `Kilde: ${KIRKEBOG.titel}, s. 12` : null;
  test(`bedre_oplysning_ses_paa_siden, ${navn}, ${registreret ? 'registreret kilde' : 'kun en note'}`, async ({ page }) => {
    await page.setViewportSize(viewport);
    const mock = await mockRedaktion(page);
    tilfoejSamletPerson(mock);
    medBegravelser(mock);
    mock.tabeller.source = [...mock.tabeller.source, KIRKEBOG];
    tilladRet(mock);
    await medPersonside(page, mock);
    await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);

    await page.getByRole('button', { name: 'Ret Begravet', exact: true }).click();
    const panel = page.getByRole('dialog', { name: 'Ret: Begravet' });
    await panel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
    await panel.getByLabel('Oplysning', { exact: true }).fill(DATO.redaktionens);
    await expect(panel.getByText('Læserne ser oplysningen. Noten vises ikke på siden.')).toBeVisible();
    if (registreret) {
      await panel.getByLabel('Kilde', { exact: true }).selectOption(String(KIRKEBOG.id));
      await panel.getByLabel('Trykt side').fill('12');
      await expect(panel.getByText('Læserne ser kilden, når oplysningen står som redaktionens')).toBeVisible();
    }
    await panel.getByLabel('Note (vises ikke på siden — skriv intet fortroligt)').fill(NOTE);
    await panel.getByRole('button', { name: 'Gem', exact: true }).click();
    await expect(panel).toHaveCount(0);
    expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_edit_oplysning']);
    expect(mock.skrivninger[0].body).toMatchObject({ p_assertion_id: BEGRAVELSE.ny + 300, p_vaerdi: DATO.redaktionens, p_kilde_fritekst: NOTE,
      ...(registreret ? { p_source_id: KIRKEBOG.id, p_side_trykt: '12' } : {}) });
    // Redaktøren kan stadig læse noten.
    await expect(page.getByText(`Note, som ikke vises på siden: ${NOTE}`)).toBeVisible();

    // Læserens side: den nyeste udgave først.
    await page.goto(`/person/${SAMLET.ny}`);
    await expect(oplysning(page)).toBeVisible({ timeout: 10_000 });
    await staarUnder(page, DATO.ny, kilde);
    await expect(page.getByText(`DAA Eksempel 1920 skriver: ${DATO.gammel}`)).toBeVisible();

    // Den ældre udgave: dens egen dato øverst, og redaktionens står der stadig.
    await page.getByRole('button', { name: 'DAA Eksempel 1920', exact: true }).click();
    await expect(page.getByText(`DAA Eksempel 1950 skriver: ${DATO.ny}`)).toBeVisible();
    await staarUnder(page, DATO.gammel, kilde);

    expect(mock.skrivekald).toHaveLength(1);
    expect(mock.ukendte).toEqual([]);
  });
}

// R40-05: kilden findes ikke på listen endnu. Den oprettes i det åbne vindue, vælges og gemmes med oplysningen, som beholder sit indhold.
for (const [navn, viewport] of [['computer', { width: 1280, height: 800 }], ['telefon', { width: 390, height: 844 }]] as const) {
  test(`ny_kilde_oprettes_og_ses_paa_siden, ${navn}`, async ({ page }) => {
    await page.setViewportSize(viewport);
    const mock = await mockRedaktion(page);
    tilfoejSamletPerson(mock);
    medBegravelser(mock);
    tilladRet(mock);
    mock.tillad.red_opret_kilde = () => {
      mock.tabeller.source = [...mock.tabeller.source, KIRKEBOG];
      return { body: KIRKEBOG.id };
    };
    await medPersonside(page, mock);
    await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);

    await page.getByRole('button', { name: 'Ret Begravet', exact: true }).click();
    const panel = page.getByRole('dialog', { name: 'Ret: Begravet' });
    await panel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
    await panel.getByLabel('Oplysning', { exact: true }).fill(DATO.redaktionens);
    await panel.getByRole('button', { name: '+ Ny kilde' }).click();
    await panel.getByLabel('Titel, som læserne skal se den').fill(KIRKEBOG.titel);
    const gruppe = panel.getByRole('group', { name: 'Ny kilde' });
    const b = (await gruppe.boundingBox())!;
    expect(b.x).toBeGreaterThanOrEqual(0);
    expect(b.x + b.width).toBeLessThanOrEqual(viewport.width);
    await panel.getByRole('button', { name: 'Opret kilden' }).click();
    await expect(panel.getByLabel('Kilde', { exact: true })).toHaveValue(String(KIRKEBOG.id));
    await expect(panel.getByLabel('Oplysning', { exact: true })).toHaveValue(DATO.redaktionens);
    await panel.getByLabel('Trykt side').fill('12');
    await panel.getByRole('button', { name: 'Gem', exact: true }).click();
    await expect(panel).toHaveCount(0);
    expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_opret_kilde', 'red_edit_oplysning']);
    expect(mock.skrivninger[0].body).toMatchObject({ p_titel: KIRKEBOG.titel, p_slags: 'kirkebog' });
    expect(mock.skrivninger[1].body).toMatchObject({ p_source_id: KIRKEBOG.id, p_side_trykt: '12' });

    await page.goto(`/person/${SAMLET.ny}`);
    await expect(oplysning(page)).toBeVisible({ timeout: 10_000 });
    await staarUnder(page, DATO.ny, `Kilde: ${KIRKEBOG.titel}, s. 12`);
    expect(mock.ukendte).toEqual([]);
  });
}
