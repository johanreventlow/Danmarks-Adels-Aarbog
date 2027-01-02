import { expect, test, type Page } from '@playwright/test';
import { personKreds, TABLE_FIXTURES, logIndSomRedaktoer, mockRedaktion, type RedMock } from './fixtures';

// Routerens navigationsvagt (#552, web/src/router.ts) i en rigtig browser. Enhedstests kan ikke vise, hvad browserens egen
// historik gør: et tilbage-tryk kan ikke afvises, kun gøres om (history.go), og det er asynkront. Her trykkes der rigtigt.
// Redaktionen: person -3 → -2 → -1 (tre indgange i historikken), og en ugemt tekst skrives på den person, der er åben.
// Læsersiden har ingen vagt: tilbage og frem skal være, som de altid har været.
// Alt er mocket og opdigtet (negative id'er, »Eksempel«-navne); mockRedaktion registrerer og afviser enhver skrivning.

const id = (page: Page, n: number) => page.getByText(`id ${n}`, { exact: true });
const spoergsmaal = (page: Page) => page.getByRole('dialog', { name: 'Du har ugemte ændringer' });
const bliv = (page: Page) => spoergsmaal(page).getByRole('button', { name: 'Bliv' });
const forlad = (page: Page) => spoergsmaal(page).getByRole('button', { name: 'Forlad uden at gemme' });
const ugemtFelt = (page: Page) => page.getByRole('group', { name: 'Ny oplysning' }).getByPlaceholder('Værdi');

// Ugemt tekst på den åbne person: »Tilnavn« findes for enhver person og åbner en tom formular.
async function skrivUgemt(page: Page, tekst: string): Promise<void> {
  await page.getByText('Tilnavn', { exact: true }).click();
  await ugemtFelt(page).fill(tekst);
}

// Historikken: -3 (indgang 0) → -2 (1) → -1 (2). Står på -1.
async function treIndgange(page: Page): Promise<RedMock> {
  const mock = await mockRedaktion(page);
  await logIndSomRedaktoer(page, '/redaktion/person/-3');
  await expect(id(page, -3)).toBeVisible();
  await page.getByText('Eksempel Jensen', { exact: true }).first().click();
  await expect(page).toHaveURL(/\/redaktion\/person\/-2$/);
  await expect(id(page, -2)).toBeVisible();
  await page.getByText('Eksempel Hansen', { exact: true }).first().click();
  await expect(page).toHaveURL(/\/redaktion\/person\/-1$/);
  await expect(id(page, -1)).toBeVisible();
  return mock;
}

// Adressen og den viste post skal altid passe sammen, og intet må være skrevet.
async function passer(page: Page, mock: RedMock, n: number): Promise<void> {
  await expect(page).toHaveURL(new RegExp(`/redaktion/person/${n}$`));
  await expect(id(page, n)).toBeVisible();
  expect(mock.skrivekald).toEqual([]);
  expect(mock.ukendte).toEqual([]);
}

test('tilbage → »Bliv«: adresse og post passer, teksten står, og næste tilbage spørger igen', async ({ page }) => {
  const mock = await treIndgange(page);
  await skrivUgemt(page, 'ugemt tilnavn');
  await page.goBack();
  await expect(spoergsmaal(page)).toContainText('Ny oplysning: Tilnavn');
  await expect(bliv(page)).toBeFocused();
  await bliv(page).click();
  await expect(spoergsmaal(page)).toHaveCount(0);
  await passer(page, mock, -1);
  await expect(ugemtFelt(page)).toHaveValue('ugemt tilnavn');
  // Næste tilbage: samme spørgsmål igen, og »Bliv« lader igen alt stå.
  await page.goBack();
  await expect(spoergsmaal(page)).toBeVisible();
  await bliv(page).click();
  await expect(spoergsmaal(page)).toHaveCount(0);
  await passer(page, mock, -1);
  await expect(ugemtFelt(page)).toHaveValue('ugemt tilnavn');
});

test('tilbage → »Forlad uden at gemme«: lander på den forrige post, uden nyt spørgsmål', async ({ page }) => {
  const mock = await treIndgange(page);
  await skrivUgemt(page, 'ugemt tilnavn');
  await page.goBack();
  await forlad(page).click();
  await expect(spoergsmaal(page)).toHaveCount(0);
  await passer(page, mock, -2);
  // Det ugemte er kasseret: videre tilbage og frem spørger ikke.
  await page.goBack();
  await passer(page, mock, -3);
  await page.goForward();
  await passer(page, mock, -2);
  await page.goForward();
  await passer(page, mock, -1);
  await expect(spoergsmaal(page)).toHaveCount(0);
});

test('frem efter »Bliv«: spørger også frem, og »Forlad« lander på næste post', async ({ page }) => {
  const mock = await treIndgange(page);
  await page.goBack(); // intet ugemt endnu: ingen spørgsmål
  await passer(page, mock, -2);
  await skrivUgemt(page, 'ugemt tilnavn');
  await page.goForward();
  await expect(spoergsmaal(page)).toBeVisible();
  await bliv(page).click();
  await passer(page, mock, -2);
  await expect(ugemtFelt(page)).toHaveValue('ugemt tilnavn');
  await page.goForward();
  await expect(spoergsmaal(page)).toBeVisible();
  await forlad(page).click();
  await passer(page, mock, -1);
  await expect(spoergsmaal(page)).toHaveCount(0);
});

test('tilbage → »Bliv« → frem fra samme midterpost: begge hop spørger, og intet flytter sig', async ({ page }) => {
  const mock = await treIndgange(page);
  await page.goBack(); // midterposten (-2), intet ugemt endnu: ingen spørgsmål
  await passer(page, mock, -2);
  await skrivUgemt(page, 'ugemt tilnavn');
  await page.goBack();
  await expect(spoergsmaal(page)).toBeVisible();
  await bliv(page).click();
  await passer(page, mock, -2);
  // Fra den samme midterpost frem: samme vagt, samme spørgsmål, og »Bliv« lader igen alt stå.
  await page.goForward();
  await expect(spoergsmaal(page)).toBeVisible();
  await bliv(page).click();
  await expect(spoergsmaal(page)).toHaveCount(0);
  await passer(page, mock, -2);
  await expect(ugemtFelt(page)).toHaveValue('ugemt tilnavn');
  // Og et nyt tilbage spørger endnu en gang: »Forlad« lander på første post.
  await page.goBack();
  await expect(spoergsmaal(page)).toBeVisible();
  await forlad(page).click();
  await passer(page, mock, -3);
});

test('hurtig dobbelt-tilbage → »Bliv«: ét spørgsmål, og adresse, post og tekst er uændrede', async ({ page }) => {
  const mock = await treIndgange(page);
  await skrivUgemt(page, 'ugemt tilnavn');
  await page.evaluate(() => { history.back(); history.back(); }); // to tryk i samme øjeblik
  await expect(spoergsmaal(page)).toHaveCount(1);
  await bliv(page).click();
  await expect(spoergsmaal(page)).toHaveCount(0);
  await passer(page, mock, -1);
  await expect(ugemtFelt(page)).toHaveValue('ugemt tilnavn');
  // Intet efterslæb: der kommer ikke et nyt spørgsmål, og historikken står, hvor den stod.
  await expect(spoergsmaal(page)).toHaveCount(0);
  await page.goBack();
  await expect(spoergsmaal(page)).toBeVisible();
  await bliv(page).click();
  await passer(page, mock, -1);
});

test('hurtig dobbelt-tilbage → »Forlad uden at gemme«: adresse og post passer sammen, uden nyt spørgsmål', async ({ page }) => {
  const mock = await treIndgange(page);
  await skrivUgemt(page, 'ugemt tilnavn');
  await page.evaluate(() => { history.back(); history.back(); });
  await expect(spoergsmaal(page)).toHaveCount(1);
  await forlad(page).click();
  await expect(spoergsmaal(page)).toHaveCount(0);
  // Landingen er den post, første tryk pegede på (-2); hvad der end sker, skal adresse og viste post være ens.
  await passer(page, mock, -2);
  await expect(spoergsmaal(page)).toHaveCount(0);
});

test('genindlæsning midt i historikken og derefter tilbage: vagten virker stadig', async ({ page }) => {
  const mock = await treIndgange(page);
  await page.goBack(); // -2, intet ugemt
  await passer(page, mock, -2);
  await page.reload();
  await expect(id(page, -2)).toBeVisible();
  await expect(page).toHaveURL(/\/redaktion\/person\/-2$/);
  await skrivUgemt(page, 'ugemt efter genindlæsning');
  await page.goBack();
  await expect(spoergsmaal(page)).toBeVisible();
  await bliv(page).click();
  await passer(page, mock, -2);
  await expect(ugemtFelt(page)).toHaveValue('ugemt efter genindlæsning');
  await page.goBack();
  await expect(spoergsmaal(page)).toBeVisible();
  await forlad(page).click();
  await passer(page, mock, -3);
  // Og frem igen, nu uden ugemt: ingen spørgsmål.
  await page.goForward();
  await passer(page, mock, -2);
  await expect(spoergsmaal(page)).toHaveCount(0);
});

test('lukning af fanen med ugemt tekst: browseren spørger selv, og »Bliv på siden« lader teksten stå', async ({ page }) => {
  const mock = await treIndgange(page);
  await skrivUgemt(page, 'ugemt tilnavn');
  // Playwrights måde at lukke fanen, som om brugeren gjorde det: beforeunload-spørgsmålet kommer som en dialog.
  const afvist = new Promise<string>((ok) => page.once('dialog', async (d) => { await d.dismiss(); ok(d.type()); }));
  await page.close({ runBeforeUnload: true });
  expect(await afvist).toBe('beforeunload');
  expect(page.isClosed()).toBe(false);
  await passer(page, mock, -1);
  await expect(ugemtFelt(page)).toHaveValue('ugemt tilnavn');
});

test('uden ugemt tekst spørger browseren ikke ved lukning af fanen', async ({ page }) => {
  await treIndgange(page);
  let spurgt = false;
  page.on('dialog', async (d) => { spurgt = true; await d.dismiss(); });
  await page.close({ runBeforeUnload: true });
  // Fanen lukkes uden spørgsmål (lukningen er asynkron, så vi afventer den).
  await expect.poll(() => page.isClosed()).toBe(true);
  expect(spurgt).toBe(false);
});

// Læsersiden: ingen vagt, så tilbage og frem mellem poster er uændret. Tolerant mock (som de øvrige læser-specs), men enhver
// skrivning registreres og afvises.
async function mockLaeser(page: Page): Promise<string[]> {
  const skrivekald: string[] = [];
  await page.route('**/rest/v1/**', async (route) => {
    const req = route.request();
    const sti = new URL(req.url()).pathname.split('/rest/v1/')[1] ?? '';
    const svar = (body: unknown, status = 200) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(body) });
    if (req.method() !== 'GET' && req.method() !== 'HEAD' && !(req.method() === 'POST' && sti.startsWith('rpc/') && !sti.startsWith('rpc/red_'))) {
      skrivekald.push(`${req.method()} ${sti}`);
      return svar({ message: 'e2e: skrivning i en læserprøve' }, 500);
    }
    if (sti === 'rpc/narrative_record_contract_version') return svar(2);
    if (sti === 'rpc/public_person_kreds') return svar(personKreds(route));
    if (sti.startsWith('rpc/red_')) { skrivekald.push(`rpc ${sti.slice(4)}`); return svar({ message: 'e2e' }, 500); }
    if (sti.startsWith('rpc/')) return svar(TABLE_FIXTURES[sti] ?? []);
    return svar(TABLE_FIXTURES[sti] ?? []);
  });
  return skrivekald;
}

test('læsersiden uden vagt: tilbage og frem mellem poster er uændret, også hurtig dobbelt-tilbage', async ({ page }) => {
  const skrivekald = await mockLaeser(page);
  const overskrift = (n: number) => page.getByRole('heading', { name: new RegExp(`^Person ${n}\\b`) }).first();
  await page.goto('/person/1');
  await expect(overskrift(1)).toBeVisible();
  await page.getByRole('link', { name: 'Person 2 af Testslægten' }).first().click();
  await expect(page).toHaveURL(/\/person\/2$/);
  await expect(overskrift(2)).toBeVisible();
  await page.getByRole('link', { name: 'Slægter', exact: true }).first().click();
  await expect(page).toHaveURL(/\/slaegter$/);
  // Én tilbage, én tilbage, én frem — hver gang straks, uden spørgsmål.
  await page.goBack();
  await expect(page).toHaveURL(/\/person\/2$/);
  await expect(overskrift(2)).toBeVisible();
  await page.goBack();
  await expect(page).toHaveURL(/\/person\/1$/);
  await expect(overskrift(1)).toBeVisible();
  await page.goForward();
  await expect(page).toHaveURL(/\/person\/2$/);
  await expect(overskrift(2)).toBeVisible();
  // Hurtig dobbelt-tilbage fra slægtsregistret lander på første post, og frem to gange tilbage til slægtsregistret.
  await page.goForward();
  await expect(page).toHaveURL(/\/slaegter$/);
  await page.evaluate(() => { history.back(); history.back(); });
  await expect(page).toHaveURL(/\/person\/1$/);
  await expect(overskrift(1)).toBeVisible();
  await page.evaluate(() => { history.forward(); history.forward(); });
  await expect(page).toHaveURL(/\/slaegter$/);
  await expect(page.getByRole('dialog')).toHaveCount(0);
  expect(skrivekald).toEqual([]);
});
