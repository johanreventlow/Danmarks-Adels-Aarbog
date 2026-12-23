import { expect, test, type Page } from '@playwright/test';
import { personKreds, stedfakta, TABLE_FIXTURES } from './fixtures';

// Personsiden henter personens kreds, ikke hele slægten (#622 trin 4). Opdigtede data; ingen kald når nettet.
const STED = { id: 10, navn: 'Testrup Kirke', lat: 55.5, lon: 11.5, parent_id: null, type: 'bygning', koord_sikkerhed: null };
const FAKTA = [{ id: 101, subjekt_type: 'person', subjekt_id: 1, faktatype: 'fødsel', sted_id: 10, place: { navn: STED.navn, type: 'bygning' } }];

/** Alle kald fra databasen, i rækkefølge. `udenKreds`: funktionen er der ikke endnu, så siden bruger hele slægtens model. */
async function kald(page: Page, udenKreds = false): Promise<string[]> {
  const set: string[] = [];
  await page.route('**/rest/v1/**', (route) => {
    const url = new URL(route.request().url());
    const sti = url.pathname.split('/rest/v1/')[1] ?? '';
    set.push(sti);
    if (sti === 'rpc/public_person_kreds' && udenKreds) {
      return route.fulfill({ status: 404, contentType: 'application/json', body: JSON.stringify({ code: 'PGRST202', message: 'opdigtet' }) });
    }
    const body = sti === 'rpc/narrative_record_contract_version' ? 2 : sti === 'rpc/public_person_kreds' ? personKreds(route)
      : sti === 'place' ? [STED] : sti === 'fact' && url.searchParams.get('sted_id') === 'not.is.null' ? stedfakta(url, FAKTA) : TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
  return set;
}
const vist = async (page: Page) => {
  await page.goto('/person/1');
  await expect(page.getByRole('heading', { level: 1, name: 'Person 1 af Testslægten' })).toBeVisible({ timeout: 15_000 });
  await expect(page.getByRole('button', { name: 'Forstør kortet' })).toBeVisible({ timeout: 20_000 });
  await page.waitForLoadState('networkidle');
};

test('en gæst på en personside: ét kald til kredsen og intet til hele slægtens tabeller, heller ikke til kortet', async ({ page }) => {
  const nu = await kald(page);
  await vist(page);
  expect(nu.filter((s) => s === 'rpc/public_person_kreds')).toHaveLength(1);
  expect(nu.filter((s) => ['person', 'family_member', 'source', 'lineage', 'estate', 'rpc/public_person_source_coordinates_samlet'].includes(s))).toEqual([]);

  const anden = await page.context().newPage();
  const foer = await kald(anden, true);
  await vist(anden);
  expect(foer).toContain('person');
  console.log(`[622] kald på en personside: ${foer.length - 1} før, ${nu.length} nu`);
  expect(nu.length).toBeLessThan(foer.length - 1);
});
