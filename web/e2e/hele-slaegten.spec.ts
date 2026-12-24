import { expect, test, type Page } from '@playwright/test';
import { slaegtRpc, TABLE_FIXTURES } from './fixtures';

// »Er vi i familie?« henter hele slægten i to kald (#622 trin 4). Opdigtede data; ingen kald når nettet.
const person = (id: number, navn: string, foedt: string, doed: string) => ({
  id, visning_navn: navn.split(' ')[0], visning_fuldt_navn: navn, visning_foedt: foedt, visning_doed: doed, visning_floruit: null, visning_titel: '',
  koen: 'mand', privat: false, levende: false,
});
const PERSONER = [person(1, 'Otto Eksempel', '1700', '1760'), person(2, 'Ida Eksempel', '1730', '1790')];
const FAMILIE = [{ family_id: 1, person_id: 1, rolle: 'partner', ordinal: 1, konfidens: 'sikker' }, { family_id: 1, person_id: 2, rolle: 'barn', ordinal: 1, konfidens: 'sikker' }];
const SLAEGTENS_TABELLER = ['person', 'family_member', 'relation', 'fact', 'conclusion', 'assertion', 'citation'];

/** Alle kald i rækkefølge. `fejl` afgør, om et kald til de to funktioner skal svare med en fejl i stedet. */
async function kald(page: Page, fejl: (sti: string) => { status: number; code: string } | null = () => null): Promise<string[]> {
  const set: string[] = [];
  await page.route('**/rest/v1/**', (route) => {
    const sti = new URL(route.request().url()).pathname.split('/rest/v1/')[1] ?? '';
    set.push(sti);
    const slaegt = slaegtRpc(sti, { person: PERSONER, family_member: FAMILIE });
    const f = slaegt ? fejl(sti) : null;
    const body = f ? { code: f.code, message: 'opdigtet' } : slaegt ?? (sti === 'rpc/narrative_record_contract_version' ? 2
      : sti === 'person' ? PERSONER : sti === 'family_member' ? FAMILIE : TABLE_FIXTURES[sti] ?? []);
    return route.fulfill({ status: f?.status ?? 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
  return set;
}
const faellesSvar = async (page: Page) => {
  await expect(page.getByRole('combobox', { name: 'Første person' })).toBeEnabled({ timeout: 15_000 });
  await expect(page.getByText('Otto Eksempel').first()).toBeVisible();
  await expect(page.getByText('Ida Eksempel').first()).toBeVisible();
};
const antal = (set: string[], sti: string) => set.filter((s) => s === sti).length;

test('to kald, og ingen af slægtens tabeller hentes', async ({ page }) => {
  const set = await kald(page);
  await page.goto('/slaegtskab?a=1&b=2');
  await faellesSvar(page);
  await page.waitForLoadState('networkidle');
  expect([antal(set, 'rpc/public_slaegt_personer'), antal(set, 'rpc/public_slaegt_familier')]).toEqual([1, 1]);
  expect(set.filter((s) => SLAEGTENS_TABELLER.includes(s))).toEqual([]);
});

test('databasen har ikke funktionerne: samme side fra tabellerne', async ({ page }) => {
  const set = await kald(page, () => ({ status: 404, code: 'PGRST202' }));
  await page.goto('/slaegtskab?a=1&b=2');
  await faellesSvar(page);
  expect(antal(set, 'rpc/public_slaegt_personer')).toBe(1);
  expect(set).toContain('person');
});

test('databasen er presset: ét genforsøg, så fejlskærmen; tabellerne spørges ikke, og »Prøv igen« virker', async ({ page }) => {
  let nede = true;
  const set = await kald(page, (sti) => (nede && sti.endsWith('familier') ? { status: 500, code: '57014' } : null));
  await page.goto('/slaegtskab?a=1&b=2');
  const igen = page.getByRole('button', { name: 'Prøv igen' });
  await expect(igen).toBeVisible({ timeout: 15_000 });
  expect(antal(set, 'rpc/public_slaegt_familier')).toBe(2);
  expect(set.filter((s) => SLAEGTENS_TABELLER.includes(s))).toEqual([]);
  nede = false;
  await igen.click();
  await faellesSvar(page);
});
