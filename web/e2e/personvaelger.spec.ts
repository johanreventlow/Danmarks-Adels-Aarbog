import { expect, test, type Page } from '@playwright/test';
import { slaegtRpc } from './fixtures';

// »Er vi i familie?« (#820, PR A): alle med samme navn kan vælges med mus og tastatur, et tomt svar påstår ikke, at personen
// mangler i Aarbogen, og et »ca.« foran et dødsår skjuler ikke et slægtsbånd. Alle personer er opdigtede.
const person = (id: number, navn: string, foedt: string | null, doed: string | null, koen = 'mand') => ({
  id, visning_navn: navn.split(' ')[0], visning_fuldt_navn: navn, visning_foedt: foedt, visning_doed: doed, visning_floruit: null,
  visning_titel: '', koen, privat: false, levende: false,
});
const NAVNEBROEDRE = Array.from({ length: 22 }, (_, i) => person(i + 1, 'Detlef Prøvesen', i === 21 ? null : String(1600 + i), null));
const PERSONER = [...NAVNEBROEDRE, person(50, 'Karen Eksempel', null, '† ca. 1475', 'kvinde'), person(51, 'Hans Eksempel', '1481', null)];
const FAMILIE = [
  { family_id: 1, person_id: 50, rolle: 'partner', ordinal: 1, konfidens: 'sikker' },
  { family_id: 1, person_id: 51, rolle: 'barn', ordinal: 1, konfidens: 'sikker' },
];

async function aabn(page: Page, sti: string) {
  await page.route('**/rest/v1/**', (route) => {
    const tabel = new URL(route.request().url()).pathname.split('/rest/v1/')[1];
    const body = tabel === 'person' ? PERSONER : tabel === 'family_member' ? FAMILIE : tabel === 'rpc/narrative_record_contract_version' ? 2
      : slaegtRpc(tabel, { person: PERSONER, family_member: FAMILIE }) ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
  await page.goto(sti);
  await expect(page.getByRole('combobox', { name: 'Første person' })).toBeEnabled();
}

test('den sidste af 22 navnebrødre kan vælges med musen, også efter rul og tryk på beskeden', async ({ page }) => {
  await aabn(page, '/slaegtskab');
  await page.getByRole('combobox', { name: 'Første person' }).fill('Detlef Prøvesen');
  await expect(page.getByRole('option')).toHaveCount(22);
  await page.getByText('22 personer. Tilføj et årstal for at finde den rigtige.').click();
  const liste = page.getByRole('listbox', { name: 'Forslag til første person' });
  const kasse = (await liste.boundingBox())!;
  await page.mouse.move(kasse.x + kasse.width - 4, kasse.y + 40); // rullebjælkens plads
  await page.mouse.down();
  await page.mouse.up();
  await expect(liste).toBeVisible();
  await page.mouse.wheel(0, 5000);
  await page.getByRole('option').last().click();
  await expect(page).toHaveURL(/a=22/);
});

test('tastaturet når ud over de synlige, og den aktive række er rullet frem', async ({ page }) => {
  await aabn(page, '/slaegtskab');
  const felt = page.getByRole('combobox', { name: 'Første person' });
  await felt.fill('detlef');
  for (let i = 0; i < 12; i++) await felt.press('ArrowDown');
  const aktiv = page.getByRole('option', { selected: true });
  await expect(aktiv).toBeInViewport();
  await expect(aktiv).toContainText('1612');
  await felt.press('Enter');
  await expect(page).toHaveURL(/a=13/);
});

test('ændres søgeordet, ruller listen op til den række, Enter vælger', async ({ page }) => {
  await aabn(page, '/slaegtskab');
  const felt = page.getByRole('combobox', { name: 'Første person' });
  await felt.fill('detlef');
  await page.getByRole('option').last().scrollIntoViewIfNeeded();
  await felt.press('End');
  await felt.pressSequentially(' p');
  await expect(page.getByRole('option', { selected: true })).toBeInViewport();
});

test('et årstal skiller dem, og nul træf forklares', async ({ page }) => {
  await aabn(page, '/slaegtskab');
  const felt = page.getByRole('combobox', { name: 'Første person' });
  await felt.fill('grev Detlef f. 1610');
  await expect(page.getByRole('option')).toHaveCount(1);
  await felt.fill('xyz');
  await expect(page.getByText('Ingen hedder »xyz«. Nulevende personer vises ikke offentligt.')).toBeVisible();
});

test('mor »† ca. 1475« og søn født 1481 er forbundet', async ({ page }) => {
  await aabn(page, '/slaegtskab?a=51&b=50');
  await expect(page.getByRole('region', { name: 'Resultat' })).toBeVisible();
  await expect(page.getByText('Aarbogen viser ingen forbindelse')).toHaveCount(0);
});
