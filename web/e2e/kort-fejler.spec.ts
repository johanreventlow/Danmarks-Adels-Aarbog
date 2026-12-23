import { expect, test, type Page } from '@playwright/test';
import { personKreds, stedfakta, TABLE_FIXTURES } from './fixtures';

// Et kort, der ikke kan starte eller hentes, må ikke fjerne siden omkring det (#820, R38-01). Opdigtede data; ingen kald når nettet.
const STED = { id: 10, navn: 'Testrup Kirke', lat: 55.5, lon: 11.5, parent_id: null, type: 'bygning', koord_sikkerhed: null };
const FAKTA = [{ id: 101, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødsel', sted_id: 10, place: { navn: STED.navn, type: 'bygning' } }];

async function mock(page: Page) {
  await page.route('**/rest/v1/**', (route) => {
    const url = new URL(route.request().url());
    const sti = url.pathname.split('/rest/v1/')[1] ?? '';
    const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route) : sti === 'place' ? [STED]
      : sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null' ? stedfakta(url, FAKTA) : TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
}
const besked = (page: Page) => page.getByText('Kortet kan ikke vises i denne browser.');

const SIDER = [
  { navn: 'personsiden', sti: '/person/1', overskrift: 'Person 1 af Testslægten', tekst: null },
  { navn: 'kortsiden', sti: '/slaegt/reventlow/besiddelser?visning=kort', overskrift: null, tekst: /1 sted kortlagt/ },
];
for (const side of SIDER) {
  test(`${side.navn}: uden WebGL står siden, og kortets plads siger det`, async ({ page }) => {
    await mock(page);
    await page.addInitScript(() => {
      const oprindelig = HTMLCanvasElement.prototype.getContext;
      HTMLCanvasElement.prototype.getContext = function (this: HTMLCanvasElement, type: string, ...rest: unknown[]) {
        return type.startsWith('webgl') ? null : (oprindelig as (...a: unknown[]) => unknown).call(this, type, ...rest);
      } as typeof oprindelig;
    });
    await page.goto(side.sti);
    await expect(besked(page)).toBeVisible({ timeout: 20_000 });
    await expect(page.getByText('Noget gik galt.')).toHaveCount(0);
    if (side.tekst) await expect(page.getByText(side.tekst)).toBeVisible();
    if (side.overskrift) await expect(page.getByRole('heading', { name: side.overskrift })).toBeVisible();
  });
}

test('personsiden: kan kortfilen ikke hentes, står siden, og genindlæsning henter kortet', async ({ page }) => {
  await mock(page);
  let spaerret = true;
  await page.route('**/src/components/MapLightbox.tsx*', (route) => (spaerret ? route.abort() : route.continue()));
  await page.goto('/person/1');
  await expect(page.getByText('Kortet kunne ikke hentes.')).toBeVisible({ timeout: 20_000 });
  await expect(page.getByRole('heading', { name: 'Person 1 af Testslægten' })).toBeVisible();
  spaerret = false;
  await page.getByRole('button', { name: 'Genindlæs siden' }).click();
  await expect(page.getByRole('button', { name: 'Forstør kortet' })).toBeVisible({ timeout: 15_000 });
});
