import { expect, test, type Page } from '@playwright/test';
import { personKreds, slaegtRpc, stedfakta, TABLE_FIXTURES } from './fixtures';

// #820: Tilbage lander dér, hvor læseren var (R38-16), rulning med tastatur, overskrifter (R38-29), Besiddelser på små skærme
// (R38-18) og stedlisten under kortet (R38-28). Opdigtede data; ingen kald når nettet.
const PERSONER = Array.from({ length: 80 }, (_, i) => ({
  id: i + 1, visning_navn: `Eksempel ${i + 1}`, visning_fuldt_navn: `Eksempel ${i + 1} Testsen`, visning_foedt: String(1700 + i),
  visning_doed: String(1760 + i), visning_titel: '', koen: 'mand', privat: false,
}));
const STEDER = [
  { id: 10, navn: 'Testrup Kirke', lat: 55.5, lon: 11.5, parent_id: null, type: 'bygning', koord_sikkerhed: null },
  { id: 11, navn: 'Prøvelev', lat: 56.5, lon: 9.5, parent_id: null, type: 'by', koord_sikkerhed: null },
];
const FAKTA = STEDER.map((s, i) => ({ id: 101 + i, subjekt_type: 'person', subjekt_id: i + 1, faktatype: 'fødsel', sted_id: s.id, place: { navn: s.navn, type: s.type } }));

test.beforeEach(async ({ page }) => {
  await page.route('**/rest/v1/**', (route) => {
    const url = new URL(route.request().url());
    const sti = url.pathname.split('/rest/v1/')[1] ?? '';
    const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route, { person: PERSONER }) : sti === 'person' ? PERSONER : sti === 'place' ? STEDER
      : sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null' ? stedfakta(url, FAKTA) : slaegtRpc(sti, { person: PERSONER }) ?? TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
});

const flade = (page: Page) => page.locator('main[data-scroll]');
const top = (page: Page) => flade(page).evaluate((el) => el.scrollTop);

test('Tilbage lander samme sted i en foldet ud søgeliste, og Frem og nye sider begynder rigtigt', async ({ page }) => {
  await page.goto('/soeg');
  await page.getByRole('button', { name: /Vis 25 mere/ }).click({ timeout: 15_000 });
  await expect(page.locator('main li')).toHaveCount(50);
  const maal = page.locator('main li').nth(45);
  await maal.scrollIntoViewIfNeeded();
  await page.waitForTimeout(100);
  const foer = await top(page);
  expect(foer).toBeGreaterThan(800);
  await maal.getByRole('link').click();
  await expect(page).toHaveURL(/\/person\/\d+$/);
  await expect.poll(() => top(page)).toBe(0);
  await expect(flade(page)).toBeFocused();

  await page.goBack();
  await expect(page.locator('main li')).toHaveCount(50);
  await expect.poll(async () => Math.abs(await top(page) - foer)).toBeLessThanOrEqual(2);
  await page.goForward();
  await expect(page).toHaveURL(/\/person\/\d+$/);
  await expect.poll(() => top(page)).toBe(0);
});

test('Page Down ruller uden et klik først, og første Tab-stop springer til indholdet', async ({ page }) => {
  await page.setViewportSize({ width: 1000, height: 300 });
  await page.goto('/slaegt/reventlow');
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible({ timeout: 15_000 });
  await expect.poll(() => flade(page).evaluate((el) => el.scrollHeight - el.clientHeight)).toBeGreaterThan(200);
  await page.keyboard.press('PageDown');
  await expect.poll(() => top(page)).toBeGreaterThan(50);

  await page.reload();
  await expect(page.getByRole('heading', { level: 1 })).toBeVisible({ timeout: 15_000 });
  await page.keyboard.press('Tab');
  await expect(page.getByRole('button', { name: 'Spring til indhold' })).toBeFocused();
  await page.keyboard.press('Enter');
  await expect(flade(page)).toBeFocused();
});

test('en ny søgning begynder øverst, og Tilbage viser den foldede ud liste igen', async ({ page }) => {
  await page.goto('/soeg?q=Eksempel');
  await page.getByRole('button', { name: /Vis 25 mere/ }).click({ timeout: 15_000 });
  await page.locator('main li').nth(45).scrollIntoViewIfNeeded();
  await page.waitForTimeout(100);
  const foer = await top(page);
  await page.evaluate(() => { window.history.pushState({ navIndeks: 1 }, '', '/soeg?q=Testsen'); window.dispatchEvent(new PopStateEvent('popstate')); });
  await expect.poll(() => top(page)).toBe(0);
  await expect(page.locator('main li')).toHaveCount(25);
  await page.goBack();
  await expect(page.locator('main li')).toHaveCount(50);
  await expect.poll(async () => Math.abs(await top(page) - foer)).toBeLessThanOrEqual(2);
});

test('stedlisten kan nås på en telefon: arket i bunden er på skærmen og kan åbnes', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 667 });
  await page.goto('/slaegt/reventlow/besiddelser?visning=kort');
  const kort = page.locator('.maplibregl-canvas').first();
  await expect(kort).toBeVisible({ timeout: 20_000 });
  expect((await kort.boundingBox())!.height).toBeGreaterThan(200);
  const ark = page.getByRole('button', { name: /steder?/ }).last();
  const a = (await ark.boundingBox())!;
  expect(a.y + a.height).toBeLessThanOrEqual(667);
  await ark.click();
  await expect(page.getByRole('region', { name: 'Steder i udsnittet' }).getByText('Prøvelev')).toBeInViewport();
});

for (const [sti, titel] of [
  ['/person/999', 'Personen kan ikke vises'], ['/besiddelse/999', 'Besiddelsen findes ikke her'], ['/findes-ikke', 'Siden findes ikke'],
  ['/slaegt/findes-ikke', 'Slægten findes ikke her'], ['/slaegt/reventlow/praesens', 'Præsenslisten er ikke offentlig'],
  ['/slaegt/reventlow/stamtrae', 'Stamtræ'], ['/slaegt/reventlow/besiddelser?visning=kort', 'Slægtens kort'],
  ['/slaegt/reventlow/besiddelser', 'Besiddelser'], ['/slaegt/reventlow/vaaben', 'Slægtens våben'],
  ['/person/1', 'Eksempel 1 Testsen'], ['/slaegtskab', 'Er vi i familie?'], ['/soeg', 'Søg i Aarbogen'],
] as const) {
  test(`${sti} har én hovedoverskrift og ét hovedområde`, async ({ page }) => {
    await page.goto(sti);
    await expect(page.getByRole('heading', { level: 1, name: titel })).toBeAttached({ timeout: 15_000 });
    await expect(page.getByRole('heading', { level: 1 })).toHaveCount(1);
    await expect(page.getByRole('main')).toHaveCount(1);
  });
}

test('Besiddelser på 320 px: titlen er samlet, og »Kort« er på skærmen', async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 640 });
  await page.goto('/slaegt/reventlow/besiddelser');
  const kort = page.getByRole('button', { name: 'Kort', exact: true });
  await expect(kort).toBeVisible({ timeout: 15_000 });
  const k = (await kort.boundingBox())!;
  expect(k.x + k.width).toBeLessThanOrEqual(320);
  const titel = (await page.getByRole('heading', { level: 1 }).boundingBox())!;
  const etiket = (await page.locator('main').getByText('Slægten Reventlow', { exact: true }).boundingBox())!;
  expect(Math.abs(titel.x - etiket.x)).toBeLessThanOrEqual(1); // under hinanden, ikke ved siden af
  expect(titel.y).toBeGreaterThanOrEqual(etiket.y + etiket.height);
});

test('stedlisten under slægtens kort åbnes med tastatur og fører til personen', async ({ page }) => {
  await page.goto('/slaegt/reventlow/besiddelser?visning=kort');
  const liste = page.getByRole('region', { name: 'Steder i udsnittet' });
  await expect(liste.getByText('Prøvelev')).toBeVisible({ timeout: 20_000 });
  await liste.locator('summary', { hasText: 'Testrup Kirke' }).focus();
  await page.keyboard.press('Enter');
  await liste.getByRole('link', { name: 'Eksempel 1 Testsen' }).press('Enter');
  await expect(page).toHaveURL(/\/person\/1$/);
});

test('en besiddelse, der ikke kan hentes, har stadig en hovedoverskrift', async ({ page }) => {
  await page.route('**/rest/v1/estate?**', (route) => route.fulfill({ status: 500, contentType: 'application/json', body: '{}' }));
  await page.goto('/besiddelse/1');
  await expect(page.getByRole('heading', { level: 1, name: 'Besiddelserne kunne ikke hentes' })).toBeVisible({ timeout: 25_000 });
});

test('telefon på tværs: kort, ark og zoomknapper er på skærmen uden at rulle', async ({ page }) => {
  await page.setViewportSize({ width: 667, height: 375 });
  await page.goto('/slaegt/reventlow/besiddelser?visning=kort');
  const kort = page.locator('.maplibregl-canvas').first();
  await expect(kort).toBeVisible({ timeout: 20_000 });
  expect((await kort.boundingBox())!.height).toBeGreaterThan(200);
  for (const navn of ['Zoom ind', 'Zoom ud', /steder?/]) { // kortet tager selv imod berøring, så siden kan ikke rulles
    const b = (await page.getByRole('button', { name: navn }).last().boundingBox())!;
    expect(b.y + b.height).toBeLessThanOrEqual(375);
  }
});
