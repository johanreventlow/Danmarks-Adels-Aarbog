import { expect, test, type Locator, type Page } from '@playwright/test';
import type { HistorikSaet } from '../../packages/core/src/fortrydelse';
import { logIndSomRedaktoer, mockRedaktion, type RedMock } from './fixtures';

// Redaktionens etape 1 (#552) i en rigtig browser: kvittering, spørgsmål før sletning og advarsel før ugemt tekst går tabt.
// Alle Supabase-kald er mocket (fixtures.ts, mockRedaktion). Mocken afviser og REGISTRERER enhver skrivning (en red_*-rpc uden
// kendt læsesvar, POST/PATCH/DELETE mod en tabel, skrivninger til storage) og enhver læsning, den ikke kender; en prøve
// slutter derfor med at kræve to tomme lister. Så er »0 skrivekald« et bevis og ikke et hul i mocken. De forløb, der skal
// gemme, tillader netop de RPC'er, de venter (`mock.tillad`).
// Personen, redaktøren og alle id'er er opdigtede (»Eksempel«-navne; negative id'er, og fra 900001 hvor der skrives).

async function aabnPerson(page: Page, id = -1): Promise<RedMock> {
  const mock = await mockRedaktion(page);
  await logIndSomRedaktoer(page, `/redaktion/person/${id}`);
  await expect(page.getByText(`id ${id}`, { exact: true })).toBeVisible();
  return mock;
}

const oevetilstand = (page: Page) => page.getByRole('button', { name: 'Øvetilstand', exact: true });
const baand = (page: Page) => page.getByRole('region', { name: 'Øvetilstand' });
// Redaktøren starter med skrivning slået til. Det kræves, hvor en »Annullér« skal bevises: i øvetilstand sendes intet kald
// alligevel, så en Annullér, der ved en fejl udførte handlingen, ville ikke kunne ses.
async function skrivningErSlaaetTil(page: Page): Promise<void> {
  await expect(oevetilstand(page)).toHaveAttribute('aria-pressed', 'false');
  await expect(baand(page)).toHaveCount(0);
}
async function slaaOevetilstandTil(page: Page): Promise<void> {
  await skrivningErSlaaetTil(page);
  await oevetilstand(page).click();
  await expect(oevetilstand(page)).toHaveAttribute('aria-pressed', 'true');
  await expect(baand(page)).toContainText('Øvetilstand: intet bliver gemt');
}

// Hvert skrivekald bærer netop én handlingsnøgle. Svaret er nøglerne i kaldenes rækkefølge.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
function noegler(mock: RedMock): string[] {
  return mock.skrivninger.map((s) => {
    expect(s.noegler, s.navn).toHaveLength(1);
    expect(s.noegler[0], s.navn).toMatch(UUID);
    return s.noegler[0];
  });
}

// Ændringssæt, som red_min_handling og red_historik svarer med (kontrakten: antal_linjer, poster uden slettede poster).
const saet = (id: number, handling: string | null, over: Partial<HistorikSaet> = {}): HistorikSaet => ({
  id, tidspunkt: '2026-01-02T10:00:00Z', aktoer: 'Eksempelredaktør', operation: handling ?? 'fortryd', handling,
  reverteret_af: null, reverterer_id: null, antal_poster: 1, poster: [{ type: 'person', id: 900001, navn: 'Eksempel Nielsen' }],
  // En fortrydelses eget sæt (uden handling) har ingen hændelser og derfor ingen linjer.
  linjer: handling === null ? [] : [{ slags: 'oplysning', op: 'UPDATE', om: 'død', modpart: null, felt: 'død', foer: '1780', efter: '1782' }],
  antal_linjer: handling === null ? 0 : 1, tekstpublicering: [], ...over,
});
const tilladRetDoed = (mock: RedMock) => { mock.tillad.red_edit_oplysning = () => ({ body: { ny_assertion_id: 900113, citation_id: 900301 }, saet: saet(900501, 'red_edit_oplysning') }); };
const tilladFortryd = (mock: RedMock, fortrudt: HistorikSaet) => {
  mock.tillad.red_fortryd_change_set = () => ({
    body: { reversal_change_set: 900599, divergenser: 0 },
    saet: saet(900599, null, { reverterer_id: fortrudt.id, poster: fortrudt.poster, antal_poster: fortrudt.antal_poster }),
  });
};
async function retDoed(page: Page, fra: string, til: string): Promise<Locator> {
  await doedeKort(page).click();
  // Kun en rettelse af den gældende påstand giver historiklinjen »1780 → 1782«.
  await expect(oplysningsraekke(page, fra).getByText('konklusion', { exact: true })).toBeVisible();
  await oplysningsraekke(page, fra).getByTitle('Redigér').click();
  const form = page.getByRole('group', { name: 'Redigér oplysning' });
  await form.getByPlaceholder('Værdi').fill(til);
  await form.getByText('Gem ændring', { exact: true }).click();
  return form;
}

// Intet er skrevet, og intet ukendt er læst.
function ingenSkrivning(mock: RedMock): void {
  expect(mock.skrivekald).toEqual([]);
  expect(mock.ukendte).toEqual([]);
}

// Ingen kvittering vises: intet er sket, hverken som øvelse eller som gemt.
const ingenKvittering = (page: Page) => expect(kvittering(page)).toHaveText('');

const doedeKort = (page: Page) => page.getByText('Død', { exact: true });
// Oplysningsrækken (kortet med ✎ og 🗑) for en given værdi: den inderste div, der både har værdien og knapperne.
const oplysningsraekke = (page: Page, vaerdi: string): Locator =>
  page.locator('div').filter({ has: page.getByText(vaerdi, { exact: true }) }).filter({ has: page.getByTitle('Redigér') }).last();
const kvittering = (page: Page) => page.locator('[data-kvittering]');

test('øvetilstand er fra ved start; slået til gemmes intet: formularen står, kvitteringen siger det, og »Slå fra« slår den fra igen', async ({ page }) => {
  const mock = await aabnPerson(page);
  await slaaOevetilstandTil(page);
  await doedeKort(page).click();
  await expect(page.getByText('Sted: Eksempel-kirken')).toBeVisible(); // #775: dødsfaktummets sted står på kortet
  await oplysningsraekke(page, '1761').getByTitle('Redigér').click();
  const form = page.getByRole('group', { name: 'Redigér oplysning' });
  await form.getByPlaceholder('Værdi').fill('1762');
  await form.getByText('Gem ændring', { exact: true }).click();
  await expect(kvittering(page)).toContainText('Øvetilstand: ville rette død til »1762«. Intet er gemt.');
  // Formularen med den rettede tekst står stadig; intet er lukket eller nulstillet.
  await expect(form).toBeVisible();
  await expect(form.getByPlaceholder('Værdi')).toHaveValue('1762');
  await expect(kvittering(page).getByRole('button', { name: 'Fortryd' })).toHaveCount(0);
  await baand(page).getByRole('button', { name: 'Slå fra' }).click();
  await skrivningErSlaaetTil(page);
  ingenSkrivning(mock);
});

test('slet egen oplysning: spørger først, »Annullér« og Escape skriver intet, og fokus vender tilbage', async ({ page }) => {
  const mock = await aabnPerson(page);
  await skrivningErSlaaetTil(page);
  await doedeKort(page).click();
  const slet = page.getByRole('button', { name: 'Slet oplysningen 1761' });
  // Bogens egen oplysning (1760) er importeret og har ingen papirkurv; kun redaktørens egen kan slettes.
  await expect(page.getByRole('button', { name: 'Slet oplysningen 1760' })).toHaveCount(0);
  await slet.focus();
  await slet.click();
  const dialog = page.getByRole('dialog', { name: 'Slet oplysningen?' });
  await expect(dialog).toContainText('Felt: Død');
  await expect(dialog).toContainText('Værdi: 1761');
  await expect(dialog).toContainText('Kilde: ingen kilde');
  await expect(dialog).toContainText('Kan fortrydes i kvitteringen og under Historik.');
  await expect(dialog.getByRole('button', { name: 'Annullér' })).toBeFocused();
  await dialog.getByRole('button', { name: 'Annullér' }).click();
  await expect(dialog).toHaveCount(0);
  await expect(slet).toBeFocused();
  await ingenKvittering(page);
  ingenSkrivning(mock);
  // Escape annullerer også.
  await slet.click();
  await expect(dialog).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(dialog).toHaveCount(0);
  await ingenKvittering(page);
  ingenSkrivning(mock);
});

test('positiv kontrol: bekræftes sletningen, sendes netop det ventede skrivekald', async ({ page }) => {
  const mock = await aabnPerson(page);
  await skrivningErSlaaetTil(page);
  await doedeKort(page).click();
  await page.getByRole('button', { name: 'Slet oplysningen 1761' }).click();
  await page.getByRole('dialog', { name: 'Slet oplysningen?' }).getByRole('button', { name: 'Slet oplysning' }).click();
  await expect.poll(() => mock.skrivekald).toEqual(['rpc red_slet_oplysning {"p_assertion_id":900102}']);
  noegler(mock);
  expect(mock.ukendte).toEqual([]);
});

test('slet egen oplysning og bekræft i øvetilstand: kvitteringen siger, at intet er slettet, og intet skrives', async ({ page }) => {
  const mock = await aabnPerson(page);
  await slaaOevetilstandTil(page);
  await doedeKort(page).click();
  await page.getByRole('button', { name: 'Slet oplysningen 1761' }).click();
  await page.getByRole('dialog', { name: 'Slet oplysningen?' }).getByRole('button', { name: 'Slet oplysning' }).click();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  await expect(kvittering(page)).toContainText('Øvetilstand: ville');
  await expect(kvittering(page)).toContainText('Intet er gemt');
  ingenSkrivning(mock);
});

test('ugemt tekst: et klik på en anden person spørger, »Bliv« beholder teksten, og tilbageknappen stiller samme spørgsmål', async ({ page }) => {
  const mock = await mockRedaktion(page);
  // Start på person -3 og gå til -1 via listen, så historikken har en indgang at gå tilbage til.
  await logIndSomRedaktoer(page, '/redaktion/person/-3');
  await expect(page.getByText('id -3', { exact: true })).toBeVisible();
  await page.getByText('Eksempel Hansen', { exact: true }).first().click();
  await expect(page.getByText('id -1', { exact: true })).toBeVisible();
  await doedeKort(page).click();
  await oplysningsraekke(page, '1761').getByTitle('Redigér').click();
  const felt = page.getByRole('group', { name: 'Redigér oplysning' }).getByPlaceholder('Værdi');
  await felt.fill('1763');

  await page.getByText('Eksempel Jensen', { exact: true }).first().click();
  const spoergsmaal = page.getByRole('dialog', { name: 'Du har ugemte ændringer' });
  await expect(spoergsmaal).toContainText('Oplysning: Død');
  await expect(spoergsmaal.getByRole('button', { name: 'Bliv' })).toBeFocused();
  await spoergsmaal.getByRole('button', { name: 'Bliv' }).click();
  await expect(spoergsmaal).toHaveCount(0);
  await expect(page).toHaveURL(/\/redaktion\/person\/-1$/);
  await expect(page.getByText('id -1', { exact: true })).toBeVisible();
  await expect(felt).toHaveValue('1763');

  // Tilbageknappen: samme spørgsmål, og »Bliv« lader både adresse, person og tekst stå.
  await page.goBack();
  await expect(spoergsmaal).toBeVisible();
  await expect(spoergsmaal).toContainText('Oplysning: Død');
  await spoergsmaal.getByRole('button', { name: 'Bliv' }).click();
  await expect(spoergsmaal).toHaveCount(0);
  await expect(page).toHaveURL(/\/redaktion\/person\/-1$/);
  await expect(felt).toHaveValue('1763');
  ingenSkrivning(mock);
});

test('bogens embede har ingen »Fjern«-knap og siger hvorfor; redaktørens eget embede spørger, og »Annullér« skriver intet', async ({ page }) => {
  const mock = await aabnPerson(page);
  await skrivningErSlaaetTil(page);
  await expect(page.getByText('Eksempel-kancelliet', { exact: true })).toBeVisible();
  await expect(page.getByText('Fra bogen', { exact: true })).toBeVisible();
  await expect(page.getByText('Bogens udsagn slettes ikke. Er det læst forkert, rettes det.')).toBeVisible();
  await expect(page.getByRole('button', { name: /^Fjern Eksempel-kancelliet/ })).toHaveCount(0);
  const eget = page.getByRole('button', { name: /^Fjern Eksempel-rådet/ });
  await expect(eget).toHaveCount(1);
  await eget.click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toContainText('Navn: Eksempel-rådet');
  await expect(dialog).toContainText('Kan fortrydes under Historik.');
  await dialog.getByRole('button', { name: 'Annullér' }).click();
  await expect(dialog).toHaveCount(0);
  await ingenKvittering(page);
  ingenSkrivning(mock);
  // Positiv kontrol: bekræftes det, sendes netop det ventede skrivekald.
  await eget.click();
  await page.getByRole('dialog', { name: 'Fjern embedet?' }).getByRole('button', { name: 'Fjern embedet' }).click();
  await expect.poll(() => mock.skrivekald).toEqual(['rpc red_slet_relation {"p_relation_id":900024}']);
  noegler(mock);
});

test('billedvindue: »Fjern billedet herfra« ligger øverst, og »Annullér« skriver intet og lader vinduet stå', async ({ page }) => {
  const mock = await aabnPerson(page);
  await skrivningErSlaaetTil(page);
  await page.getByRole('img', { name: 'Eksempelportræt' }).first().click();
  await page.getByRole('button', { name: 'Fjern tilknytning' }).click();
  const dialog = page.getByRole('dialog', { name: 'Fjern billedet herfra?' });
  await expect(dialog).toBeVisible();
  await expect(dialog).toContainText('Billede: Eksempelportræt');
  await expect(dialog).toContainText('Kan fortrydes under Historik.');
  // Øverst: det, der ligger i midten af dialogen, hører til dialogen og er ikke dækket af billedvinduet.
  const daekket = await dialog.evaluate((el) => {
    const r = el.getBoundingClientRect();
    const top = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2);
    return !(top && el.contains(top));
  });
  expect(daekket).toBe(false);
  await expect(dialog.getByRole('button', { name: 'Annullér' })).toBeFocused();
  await dialog.getByRole('button', { name: 'Annullér' }).click();
  await expect(dialog).toHaveCount(0);
  // Billedvinduet er stadig åbent: dets egen knap er der endnu, og fokus er vendt tilbage til knappen, der åbnede dialogen.
  await expect(page.getByRole('button', { name: 'Fjern tilknytning' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Fjern tilknytning' })).toBeFocused();
  await ingenKvittering(page);
  ingenSkrivning(mock);
  // Positiv kontrol: bekræftes det, sendes netop det ventede skrivekald.
  await page.getByRole('button', { name: 'Fjern tilknytning' }).click();
  await page.getByRole('dialog', { name: 'Fjern billedet herfra?' }).getByRole('button', { name: 'Fjern billedet' }).click();
  await expect.poll(() => mock.skrivekald).toEqual(['rpc red_slet_relation {"p_relation_id":900043}']);
  noegler(mock);
});

test('ret dødsår → kvittering → »Fortryd«: netop sættets id fortrydes, og hver handling har sin egen nøgle', async ({ page }) => {
  const mock = await aabnPerson(page, 900001);
  tilladRetDoed(mock);
  tilladFortryd(mock, saet(900501, 'red_edit_oplysning'));
  await retDoed(page, '1780', '1782');
  await kvittering(page).getByRole('button', { name: 'Fortryd', exact: true }).click();
  await expect(kvittering(page)).toContainText('Fortrudt:');
  await expect(kvittering(page).getByRole('button', { name: 'Fortryd', exact: true })).toHaveCount(0);
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_edit_oplysning', 'red_fortryd_change_set']);
  expect(mock.skrivninger[1].body).toEqual({ p_change_set_id: 900501, p_force: false });
  const [ret, fortryd] = noegler(mock);
  expect(fortryd).not.toBe(ret);
  expect(mock.ukendte).toEqual([]);
});

test('»Træk tilbage« på redaktionens eget ejerforhold: spørger først, »Annullér« skriver intet, bogens kan ikke trækkes tilbage', async ({ page }) => {
  const mock = await aabnPerson(page, 900001);
  await skrivningErSlaaetTil(page);
  await expect(page.getByText('Tilføjet af redaktionen · DAA Eksempel 1900, s. 34')).toBeVisible();
  await expect(page.getByText('Fra bogen', { exact: true })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Træk tilbage Eksempelholm/ })).toHaveCount(0);
  const traek = page.getByRole('button', { name: 'Træk tilbage Eksempelgård · ejer · 1740-1750' });
  await traek.click();
  const dialog = page.getByRole('dialog', { name: 'Træk ejerforholdet tilbage?' });
  await expect(dialog).toContainText('Gods: Eksempelgård');
  await expect(dialog).toContainText('Kan fortrydes under Historik.');
  await dialog.getByRole('button', { name: 'Annullér' }).click();
  await expect(dialog).toHaveCount(0);
  await ingenKvittering(page);
  ingenSkrivning(mock);

  mock.tillad.red_slet_relation = () => ({ saet: saet(900502, 'red_slet_relation', {
    linjer: [{ slags: 'relation', op: 'DELETE', om: 'ejer', modpart: 'Eksempelgård', felt: 'ejer', foer: 'Eksempelgård', efter: null }],
    antal_poster: 2, poster: [{ type: 'estate', id: 900031, navn: 'Eksempelgård' }, { type: 'person', id: 900001, navn: 'Eksempel Nielsen' }],
  }) });
  await traek.click();
  await dialog.getByRole('button', { name: 'Træk tilbage' }).click();
  await expect(kvittering(page).getByRole('button', { name: 'Fortryd', exact: true })).toBeVisible();
  expect(mock.skrivninger.map((s) => [s.navn, s.body])).toEqual([['red_slet_relation', { p_relation_id: 900021 }]]);
  noegler(mock);
  expect(mock.ukendte).toEqual([]);
});

test('»Se historik« i kvitteringen efter et personskift går til den person, der blev rettet, og viser ændringen', async ({ page }) => {
  const mock = await aabnPerson(page, 900001);
  tilladRetDoed(mock);
  await retDoed(page, '1780', '1782');
  await expect(kvittering(page).getByRole('button', { name: 'Fortryd', exact: true })).toBeVisible();
  // Formularen er lukket efter gemningen, så skiftet stiller intet spørgsmål.
  await page.getByText('Eksempel Jensen', { exact: true }).first().click();
  await expect(page.getByText('id -2', { exact: true })).toBeVisible();
  await kvittering(page).getByRole('button', { name: 'Se historik' }).click();
  await expect(page).toHaveURL(/\/redaktion\/person\/900001$/);
  await expect(page.locator('#historik')).toBeFocused();
  await expect(page.getByText('Rettede død: 1780 → 1782', { exact: true })).toBeVisible();
  noegler(mock);
  expect(mock.ukendte).toEqual([]);
});

test('to felter på et billede er én handling: begge skrivekald bærer samme nøgle', async ({ page }) => {
  const mock = await aabnPerson(page, 900001);
  // Hvert kald får sit eget sæt, som i databasen: blev der slået op, ville der være noget at tilbyde »Fortryd« på.
  let nr = 0;
  mock.tillad.red_upsert_fakta = (b) => {
    nr++;
    return {
      body: { fact_id: 900900 + nr, assertion_id: 900910 + nr, citation_id: 900920 + nr, conclusion_id: 900930 + nr },
      saet: saet(900503 + nr * 10, 'red_upsert_fakta', {
        poster: [{ type: 'media', id: 900051, navn: 'Eksempelmaleri' }],
        linjer: [{ slags: 'oplysning', op: 'INSERT', om: String(b.p_faktatype), modpart: null, felt: String(b.p_faktatype), foer: null, efter: null }],
      }),
    };
  };
  await page.getByRole('img', { name: 'Eksempelmaleri' }).first().click();
  await page.getByLabel('Beskrivelse', { exact: true }).fill('Eksempel på en beskrivelse');
  await page.getByLabel('Alt-tekst', { exact: true }).fill('Eksempel på en alt-tekst');
  await page.getByRole('button', { name: 'Gem kilde & beskrivelse' }).click();
  await expect.poll(() => mock.skrivninger.length).toBe(2);
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_upsert_fakta', 'red_upsert_fakta']);
  const [foerste, anden] = noegler(mock);
  expect(anden).toBe(foerste);
  // Handlingen har flere sæt, så kvitteringen lover ikke »Fortryd« fra ét af dem.
  await expect(kvittering(page)).not.toHaveText('');
  // Et opslag starter lige efter kvitteringen. Ventetiden gør et forkert opslag sandsynligt at se, men beviser ikke fraværet.
  await page.waitForTimeout(1000);
  expect(mock.kald.filter((k) => k.endsWith('rpc/red_min_handling'))).toEqual([]);
  await expect(kvittering(page).getByRole('button', { name: 'Fortryd', exact: true })).toHaveCount(0);
  expect(mock.ukendte).toEqual([]);
});

test('»Slet sted…« → »Fortryd«: kvitteringen fortryder netop det sæt, der slettede stedet', async ({ page }) => {
  const mock = await mockRedaktion(page);
  // Det slettede sted står ikke i sættets poster (kontrakten): sættet rører ingen post, der findes.
  const slettet = saet(900503, 'red_slet_sted', {
    antal_poster: 0, poster: [],
    linjer: [{ slags: 'sted', op: 'DELETE', om: null, modpart: null, felt: 'tekst', foer: null, efter: null }],
  });
  mock.tillad.red_slet_sted = () => {
    const sted = mock.steder;
    mock.steder = sted.filter((s) => s.id !== 900061);
    mock.tillad.red_fortryd_change_set = () => {
      mock.steder = sted;
      return { body: { reversal_change_set: 900599, divergenser: 0 }, saet: saet(900599, null, { reverterer_id: 900503, poster: [{ type: 'place', id: 900061, navn: 'Eksempel-lunden' }] }) };
    };
    return { body: { id: 900061, navneformer: 0 }, saet: slettet };
  };
  await logIndSomRedaktoer(page, '/redaktion/steder');
  await skrivningErSlaaetTil(page);
  await page.getByRole('button', { name: 'Alle', exact: true }).click();
  const raekke = page.getByRole('button', { name: /^Eksempel-lunden/ });
  await raekke.click();
  await page.getByRole('button', { name: 'Slet sted…' }).click();
  await page.getByRole('dialog', { name: 'Slet Eksempel-lunden?' }).getByRole('button', { name: 'Slet sted' }).click();
  await expect(kvittering(page)).toContainText('Stedet er slettet.');
  await expect(raekke).toHaveCount(0);
  // Et slettet sted har ingen historik at gå til.
  await expect(kvittering(page).getByRole('button', { name: 'Se historik' })).toHaveCount(0);
  await kvittering(page).getByRole('button', { name: 'Fortryd', exact: true }).click();
  await expect(kvittering(page)).toContainText('Fortrudt:');
  await expect(raekke).toBeVisible();
  expect(mock.skrivninger.map((s) => [s.navn, s.body])).toEqual([
    ['red_slet_sted', { p_id: 900061 }],
    ['red_fortryd_change_set', { p_change_set_id: 900503, p_force: false }],
  ]);
  const [slet, fortryd] = noegler(mock);
  expect(fortryd).not.toBe(slet);
  expect(mock.ukendte).toEqual([]);
});

test('PT409 på et sted: konflikten forklares, det indtastede står der endnu, og intet kaldes gemt', async ({ page }) => {
  const mock = await mockRedaktion(page);
  // En anden redaktør flytter punktet, efter vi åbnede stedet. Som databasen afvises kun, hvis de forventede værdier i kaldet
  // ikke passer på stedet, som det står nu (PT409, HTTP 409).
  mock.tillad.red_placer_sted = (b) => {
    mock.steder = mock.steder.map((s) => (s.id === 900062 ? { ...s, lat: 56.5, lon: 9.5 } : s));
    const nu = mock.steder.find((s) => s.id === 900062)!;
    const forventet = b.p_forventet_lat !== undefined || b.p_forventet_tom === true;
    if (!forventet || (b.p_forventet_lat === nu.lat && b.p_forventet_lon === nu.lon)) return {};
    return { status: 409, body: { code: 'PT409', details: null, hint: null, message: 'STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det' } };
  };
  await logIndSomRedaktoer(page, '/redaktion/steder');
  await page.getByRole('button', { name: 'Alle', exact: true }).click();
  await page.getByRole('button', { name: /^Eksempelby/ }).click();
  const felt = page.getByLabel('Koordinat (bredde, længde)');
  await felt.fill('55.700000, 10.900000');
  await page.getByRole('button', { name: 'Gem', exact: true }).click();
  await expect(page.getByRole('alert').filter({ hasText: 'stedet er ændret af en anden, siden du åbnede det' })).toBeVisible();
  await expect(page.getByText(/Ændret imens: nu 56\.500000, 9\.500000/)).toBeVisible();
  await expect(felt).toHaveValue('55.700000, 10.900000');
  await ingenKvittering(page);
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_placer_sted']);
  expect(mock.skrivninger[0].body).toMatchObject({ p_place_id: 900062, p_lat: 55.7, p_lon: 10.9, p_forventet_lat: 55.1, p_forventet_lon: 10.2, p_forventet_sikkerhed: 'sikker', p_forventet_qid: null });
  noegler(mock);
  expect(mock.ukendte).toEqual([]);
});

test('PT409 på et gods: konflikten forklares ved formularen, »Hent igen« viser det nye navn, og intet kaldes gemt', async ({ page }) => {
  const mock = await mockRedaktion(page);
  // En anden redaktør omdøber godset, efter vi åbnede det. Prøvens egen rute går forud for mockens faste godsliste.
  let navn = 'Eksempelgård';
  // Kun den ufiltrerede liste besvares her; alle filtrerede opslag går videre til mocken.
  await page.route('**/rest/v1/estate?**', (route) => (
    [...new URL(route.request().url()).searchParams.keys()].every((k) => ['select', 'order', 'offset', 'limit'].includes(k))
      ? route.fulfill({ json: [{ id: 900031, navn, slags: 'gods' }] })
      : route.fallback()));
  mock.tillad.red_saet_estate = () => {
    navn = 'Eksempel-herregården';
    return { status: 409, body: { code: 'PT409', details: null, hint: null, message: 'GODS_AENDRET_IMENS: godset er ændret af en anden, siden du åbnede det' } };
  };
  await logIndSomRedaktoer(page, '/redaktion/estate/900031');
  await skrivningErSlaaetTil(page);
  const felt = page.getByRole('textbox', { name: 'Navn', exact: true });
  await expect(felt).toHaveValue('Eksempelgård');
  await felt.fill('Eksempelslottet');
  await page.getByRole('button', { name: 'Gem navn og art' }).click();
  const konflikt = page.getByRole('alert').filter({ hasText: 'Godset er ændret af en anden, siden du åbnede det.' });
  await expect(konflikt).toBeVisible();
  await konflikt.getByRole('button', { name: 'Hent igen' }).click();
  await expect(page.getByText(/Ændret imens: nu »Eksempel-herregården«/)).toBeVisible();
  await expect(felt).toHaveValue('Eksempelslottet');
  await ingenKvittering(page);
  expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_saet_estate']);
  expect(mock.skrivninger[0].body).toMatchObject({ p_estate_id: 900031, p_navn: 'Eksempelslottet' });
  noegler(mock);
  expect(mock.ukendte).toEqual([]);
});

test('kontrol af mocken: en skrivning, der ikke er tilladt, registreres som skrivekald og afvises', async ({ page }) => {
  const mock = await aabnPerson(page);
  await skrivningErSlaaetTil(page);
  await doedeKort(page).click();
  await oplysningsraekke(page, '1761').getByTitle('Redigér').click();
  const form = page.getByRole('group', { name: 'Redigér oplysning' });
  await form.getByPlaceholder('Værdi').fill('1762');
  await form.getByText('Gem ændring', { exact: true }).click();
  await expect.poll(() => mock.skrivekald.length).toBeGreaterThan(0);
  expect(mock.skrivekald[0]).toMatch(/^rpc red_/);
  // Mocken afviste skrivningen, så formularen står (intet blev gemt), og kvitteringen kalder det ikke gemt.
  await expect(kvittering(page)).not.toContainText('rettet');
});

test('kontrol af mocken: en læsning, den ikke kender, registreres og afvises i stedet for at give et tomt svar', async ({ page }) => {
  const mock = await aabnPerson(page);
  const status = await page.evaluate(async () => (await fetch('/rest/v1/eksempel_ukendt_tabel')).status);
  expect(status).toBe(500);
  expect(mock.ukendte).toEqual([expect.stringContaining('eksempel_ukendt_tabel')]);
  // Et filter, mocken ikke forstår, og andre Supabase-stier afvises også, i stedet for at få et for bredt eller tomt svar.
  expect(await page.evaluate(async () => (await fetch('/rest/v1/relation?and=(id.eq.1)')).status)).toBe(500);
  expect(await page.evaluate(async () => (await fetch('/functions/v1/eksempel')).status)).toBe(500);
  expect(mock.ukendte).toHaveLength(3);
});
