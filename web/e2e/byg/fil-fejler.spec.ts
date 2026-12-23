// En fil, der ikke kan hentes (nettet, eller en ny udgave har fjernet den), giver besked i stedet for en hvid side (#622).
// Opdigtede data; ingen kald når nettet.
import { expect, test, type Page } from '@playwright/test';
import { personKreds, TABLE_FIXTURES } from '../fixtures';

const OVERSKRIFT = 'Person 1 af Testslægten';

async function mock(page: Page) {
  await page.route('**/rest/v1/**', (route) => {
    const sti = new URL(route.request().url()).pathname.split('/rest/v1/')[1] ?? '';
    const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route) : TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
}

// Svarer 404 på filen, indtil testen giver den fri.
async function spaer(page: Page, moenster: string) {
  const fil = { spaerret: true };
  await page.route(moenster, (route) => (fil.spaerret ? route.fulfill({ status: 404, body: 'findes ikke' }) : route.continue()));
  return fil;
}

test('den byggede personside henter sin egen fil, før appen er landet', async ({ page }) => {
  await mock(page);
  // Appens fil holdes tilbage: kun startfilen kan da bede om personsidens.
  let slip!: () => void;
  const fri = new Promise<void>((r) => { slip = r; });
  await page.route('**/assets/app-*.js', async (route) => { await fri; await route.continue(); });
  const personfil = page.waitForRequest('**/assets/PersonSide-*.js');
  await page.goto('/person/1', { waitUntil: 'commit' });
  await personfil;
  slip();
  await expect(page.getByRole('heading', { name: OVERSKRIFT })).toBeVisible();
});

test('appens fil svarer 404: beskeden vises, og genindlæsning henter siden', async ({ page }) => {
  await mock(page);
  const fil = await spaer(page, '**/assets/app-*.js');
  await page.goto('/person/1');
  await expect(page.getByRole('alert')).toContainText('Aarbogen kunne ikke hentes.');
  fil.spaerret = false;
  await page.getByRole('button', { name: 'Genindlæs siden' }).click();
  await expect(page.getByRole('heading', { name: OVERSKRIFT })).toBeVisible();
});

test('en sides fil svarer 404: resten står, andre sider virker, og genindlæsning henter siden', async ({ page }) => {
  await mock(page);
  const fil = await spaer(page, '**/assets/PersonSide-*.js');
  await page.goto('/person/1');
  await expect(page.getByRole('heading', { name: 'Siden kunne ikke hentes' })).toBeVisible();
  const menu = page.getByRole('navigation', { name: 'Hovedmenu' });
  await expect(menu).toBeVisible();
  await menu.getByRole('link', { name: 'Personer' }).click();
  await expect(page.getByLabel('Søgeord')).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Siden kunne ikke hentes' })).toHaveCount(0);
  await page.goBack();
  fil.spaerret = false;
  await page.getByRole('button', { name: 'Genindlæs siden' }).click();
  await expect(page.getByRole('heading', { name: OVERSKRIFT })).toBeVisible();
});

test('den byggede personside: kredsen hentes én gang, af startfilen, før appen er landet, og et gemt login springer den over', async ({ page }) => {
  await mock(page);
  const kald: { klient: string | undefined; foerApp: boolean }[] = [];
  let appLandet = false;
  page.on('request', (r) => {
    if (r.url().endsWith('/rpc/public_person_kreds')) kald.push({ klient: r.headers()['x-client-info'], foerApp: !appLandet });
  });
  let slip!: () => void;
  const fri = new Promise<void>((r) => { slip = r; });
  await page.route('**/assets/app-*.js', async (route) => { await fri; appLandet = true; await route.continue(); });
  const tidligt = page.waitForRequest('**/rpc/public_person_kreds');
  await page.goto('/person/1', { waitUntil: 'commit' });
  await tidligt;
  slip();
  await expect(page.getByRole('heading', { name: OVERSKRIFT })).toBeVisible();
  await page.waitForLoadState('networkidle');
  expect(kald).toEqual([{ klient: undefined, foerApp: true }]); // ét eksemplar af modulet: appen fik startfilens svar

  // Et tegn på et login (her et ufærdigt, så siden stadig er gæstens): kun appen spørger.
  await page.evaluate(() => localStorage.setItem('sb-e2e-auth-token-code-verifier', 'opdigtet'));
  kald.length = 0;
  appLandet = false;
  await page.reload();
  await expect(page.getByRole('heading', { name: OVERSKRIFT })).toBeVisible();
  await page.waitForLoadState('networkidle');
  expect(kald.map((k) => [typeof k.klient, k.foerApp])).toEqual([['string', false]]);
});
