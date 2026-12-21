import { expect, test, type Locator, type Page } from '@playwright/test';
import { logIndSomRedaktoer, mockRedaktion, type RedMock } from './fixtures';

// Redaktionens etape 1 (#552) i en rigtig browser: kvittering, spørgsmål før sletning og advarsel før ugemt tekst går tabt.
// Alle Supabase-kald er mocket (fixtures.ts, mockRedaktion). Mocken afviser og REGISTRERER enhver skrivning (en red_*-rpc uden
// kendt læsesvar, POST/PATCH/DELETE mod en tabel, skrivninger til storage) og enhver læsning, den ikke kender; en prøve
// slutter derfor med at kræve to tomme lister. Så er »0 skrivekald« et bevis og ikke et hul i mocken.
// Personen, redaktøren og alle id'er er opdigtede (negative id'er, »Eksempel«-navne).

async function aabnPerson(page: Page): Promise<RedMock> {
  const mock = await mockRedaktion(page);
  await logIndSomRedaktoer(page);
  await expect(page.getByText('id -1', { exact: true })).toBeVisible();
  return mock;
}

// Intet er skrevet, og intet ukendt er læst.
function ingenSkrivning(mock: RedMock): void {
  expect(mock.skrivekald).toEqual([]);
  expect(mock.ukendte).toEqual([]);
}

// Annullér og Escape skal bevises MED skrivning slået til: i øvetilstand sendes intet kald alligevel, så en Annullér, der
// ved en fejl udførte handlingen, ville ikke kunne ses. Her er øvetilstanden slået fra, så et udført kald ville ramme mocken.
async function slaaOevetilstandFra(page: Page): Promise<void> {
  const baand = page.getByRole('region', { name: 'Øvetilstand' });
  await baand.getByRole('button', { name: 'Slå fra' }).click();
  await expect(baand).toHaveCount(0);
}
// Det ventede skrivekald, når en relation fjernes. Skriveren afviser id'er, der ikke er positive bigint (parsePostgresBigintId),
// så de opdigtede negative id'er falder igennem til red_suggest med art »sletRelation«; med et rigtigt id ville det være
// red_slet_relation. Begge tæller som netop det ventede ene skrivekald.
const RELATION_SLETTET = /^rpc red_(slet_relation \{"p_relation_id":-\d+\}|suggest .*"p_art":"sletRelation")/;
// Ingen kvittering vises: intet er sket, hverken som øvelse eller som gemt.
const ingenKvittering = (page: Page) => expect(kvittering(page)).toHaveText('');

const doedeKort = (page: Page) => page.getByText('Død', { exact: true });
// Oplysningsrækken (kortet med ✎ og 🗑) for en given værdi: den inderste div, der både har værdien og knapperne.
const oplysningsraekke = (page: Page, vaerdi: string): Locator =>
  page.locator('div').filter({ has: page.getByText(vaerdi, { exact: true }) }).filter({ has: page.getByTitle('Redigér') }).last();
const kvittering = (page: Page) => page.locator('[data-kvittering]');

test('ret dødsår i øvetilstand: formularen bliver stående, kvitteringen siger, at intet er gemt, og intet skrives', async ({ page }) => {
  const mock = await aabnPerson(page);
  await expect(page.getByRole('region', { name: 'Øvetilstand' })).toContainText('Øvetilstand: intet bliver gemt');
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
  ingenSkrivning(mock);
});

test('slet egen oplysning (øvetilstand slået fra): spørger først, »Annullér« og Escape skriver intet, og fokus vender tilbage', async ({ page }) => {
  const mock = await aabnPerson(page);
  await slaaOevetilstandFra(page);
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
  await expect(dialog).toContainText('Kan endnu ikke fortrydes herfra.');
  await expect(dialog).not.toContainText('historik');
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

test('positiv kontrol: bekræftes sletningen (øvetilstand slået fra), sendes netop det ventede skrivekald', async ({ page }) => {
  const mock = await aabnPerson(page);
  await slaaOevetilstandFra(page);
  await doedeKort(page).click();
  await page.getByRole('button', { name: 'Slet oplysningen 1761' }).click();
  await page.getByRole('dialog', { name: 'Slet oplysningen?' }).getByRole('button', { name: 'Slet oplysning' }).click();
  await expect.poll(() => mock.skrivekald).toEqual(['rpc red_slet_oplysning {"p_assertion_id":-112}']);
  expect(mock.ukendte).toEqual([]);
});

test('slet egen oplysning og bekræft i øvetilstand: kvitteringen siger, at intet er slettet, og intet skrives', async ({ page }) => {
  const mock = await aabnPerson(page);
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
  await slaaOevetilstandFra(page);
  await expect(page.getByText('Eksempel-kancelliet', { exact: true })).toBeVisible();
  await expect(page.getByText('Fra bogen', { exact: true })).toBeVisible();
  await expect(page.getByText('Bogens udsagn slettes ikke. Er det læst forkert, rettes det.')).toBeVisible();
  await expect(page.getByRole('button', { name: /^Fjern Eksempel-kancelliet/ })).toHaveCount(0);
  const eget = page.getByRole('button', { name: /^Fjern Eksempel-rådet/ });
  await expect(eget).toHaveCount(1);
  await eget.click();
  const dialog = page.getByRole('dialog');
  await expect(dialog).toContainText('Navn: Eksempel-rådet');
  await expect(dialog).toContainText('Kan endnu ikke fortrydes herfra.');
  await dialog.getByRole('button', { name: 'Annullér' }).click();
  await expect(dialog).toHaveCount(0);
  await ingenKvittering(page);
  ingenSkrivning(mock);
  // Positiv kontrol: bekræftes det, sendes netop det ventede skrivekald.
  await eget.click();
  await page.getByRole('dialog', { name: 'Fjern embedet?' }).getByRole('button', { name: 'Fjern embedet' }).click();
  await expect.poll(() => mock.skrivekald).toEqual([expect.stringMatching(RELATION_SLETTET)]);
});

test('billedvindue (øvetilstand slået fra): »Fjern billedet herfra« ligger øverst, og »Annullér« skriver intet og lader vinduet stå', async ({ page }) => {
  const mock = await aabnPerson(page);
  await slaaOevetilstandFra(page);
  await page.getByRole('img', { name: 'Eksempelportræt' }).first().click();
  await page.getByRole('button', { name: 'Fjern tilknytning' }).click();
  const dialog = page.getByRole('dialog', { name: 'Fjern billedet herfra?' });
  await expect(dialog).toBeVisible();
  await expect(dialog).toContainText('Billede: Eksempelportræt');
  await expect(dialog).toContainText('Kan endnu ikke fortrydes herfra.');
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
  await expect.poll(() => mock.skrivekald).toEqual([expect.stringMatching(RELATION_SLETTET)]);
});

test('kontrol af mocken: en rigtig skrivning (øvetilstand slået fra) registreres som skrivekald', async ({ page }) => {
  const mock = await aabnPerson(page);
  await page.getByRole('region', { name: 'Øvetilstand' }).getByRole('button', { name: 'Slå fra' }).click();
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
