import { expect, test, type Page } from '@playwright/test';
import { personKreds, stedfakta, TABLE_FIXTURES } from './fixtures';

// #820: kortets åbningsudsnit og danske knapper, besiddelser i orden, og en slægtsbjælke på to linjer. Opdigtede data.
const STEDER = [
  { id: 10, navn: 'Testrup', lat: 55.5, lon: 11.5, parent_id: null, type: 'by', koord_sikkerhed: null },
  { id: 11, navn: 'Prøvelev', lat: 56.5, lon: 9.5, parent_id: null, type: 'by', koord_sikkerhed: null },
  { id: 12, navn: 'Fjernby', lat: 38.7, lon: -9.1, parent_id: null, type: 'by', koord_sikkerhed: null },
];
const FAKTA = STEDER.map((s, i) => ({ id: 101 + i, subjekt_type: 'person', subjekt_id: i + 1, faktatype: 'fødsel', sted_id: s.id, place: { navn: s.navn, type: s.type } }));
const GODSER = ['Ørnegård', 'Bukkehave', 'Aagård', 'Christiansdal'].map((navn, i) => ({ id: i + 1, navn, slags: 'gods', sted_id: null }));

test.beforeEach(async ({ page }) => {
  await page.route('**/rest/v1/**', (route) => {
    const url = new URL(route.request().url());
    const sti = url.pathname.split('/rest/v1/')[1] ?? '';
    const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route) : sti === 'place' ? STEDER : sti === 'estate' ? GODSER
      : sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null' ? stedfakta(url, FAKTA) : TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
});
const KORT = '/slaegt/reventlow/besiddelser?visning=kort';
const liste = (page: Page) => page.getByRole('region', { name: 'Steder i udsnittet' });

test('slægtens kort åbner på hjemområdet; »Vis alle steder« tager det fjerne med', async ({ page }) => {
  await page.goto(KORT);
  await expect(page.getByRole('button', { name: 'Zoom ind' })).toBeVisible({ timeout: 20_000 });
  await expect(liste(page).getByText('Testrup')).toBeVisible();
  await expect(liste(page).getByText('Fjernby')).toHaveCount(0);
  await page.getByRole('button', { name: 'Vis alle steder' }).click();
  await expect(liste(page).getByText('Fjernby')).toBeVisible();
  await page.getByRole('button', { name: 'Tilbage til hjemområdet' }).click();
  await expect(liste(page).getByText('Fjernby')).toHaveCount(0);
});

// Aa sorteres under A i hele Aarbogen (packages/core/src/collation.ts).
test('besiddelserne står i alfabetisk orden', async ({ page }) => {
  await page.goto('/slaegt/reventlow/besiddelser');
  const navne = page.locator('main a[href^="/besiddelse/"]');
  await expect(navne).toHaveCount(4, { timeout: 15_000 });
  const tekst = await navne.allTextContents();
  expect(['Aagård', 'Bukkehave', 'Christiansdal', 'Ørnegård'].map((n) => tekst.findIndex((t) => t.includes(n)))).toEqual([0, 1, 2, 3]);
});

test('slægtsbjælken fylder højst to linjer på en telefon', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 667 });
  await page.goto('/slaegt/reventlow/vaaben');
  const bjaelke = page.getByRole('navigation', { name: 'Slægten Reventlow' });
  await expect(bjaelke).toBeVisible({ timeout: 15_000 });
  expect((await bjaelke.boundingBox())!.height).toBeLessThan(100);
  await expect(bjaelke.getByRole('button', { name: 'Skift slægt' })).toBeVisible();
});

test('hele kortet er på skærmen på en almindelig computer', async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto(KORT);
  const kort = page.locator('.kort-ramme').first();
  await expect(kort).toBeVisible({ timeout: 20_000 });
  const k = (await kort.boundingBox())!;
  expect(k.y + k.height).toBeLessThanOrEqual(800);
});

for (const [width, height, mindst] of [[320, 568, 255], [667, 375, 205], [844, 390, 205]] as const) {
  test(`${width} × ${height}: kortet er stort nok til hjemområdet og åbner ikke på hele Europa`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    await page.goto(KORT);
    await expect(page.getByRole('button', { name: 'Zoom ind' })).toBeVisible({ timeout: 20_000 });
    expect((await page.locator('.kort-ramme').first().boundingBox())!.height).toBeGreaterThanOrEqual(mindst);
    await expect(liste(page).getByText('Testrup')).toBeVisible();
    await expect(liste(page).getByText('Fjernby')).toHaveCount(0);
    // Filterknapperne på én række; ellers dækker den anden række det nordligste segl.
    const y = async (navn: string) => (await page.getByRole('button', { name: navn }).first().boundingBox())!.y;
    expect(await y('Lag')).toBe(await y('Hele slægten'));
  });
}

test('felternes kant og brødkrummens links kan ses, og siden har luft til telefonen', async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 667 });
  await page.goto('/slaegtskab');
  const felt = page.getByRole('combobox').first();
  await expect(felt).toBeVisible({ timeout: 15_000 });
  await expect(felt).toHaveCSS('border-top-color', 'rgb(131, 122, 105)'); // #837a69: 3,7:1 mod papiret
  await page.goto('/person/1');
  await expect(page.getByRole('navigation', { name: 'Brødkrumme' }).getByRole('link').first()).toHaveCSS('text-decoration-line', 'underline', { timeout: 15_000 });
  await page.goto('/slaegt/reventlow/besiddelser?visning=kort');
  const kort = page.locator('.kort-ramme').first();
  await expect(kort).toBeVisible({ timeout: 20_000 });
  expect((await kort.boundingBox())!.width).toBeGreaterThan(335);
});
