import { expect, test, type Page } from '@playwright/test';
import { slaegtRpc } from './fixtures';

// Læserens fire hovedveje gennem siden (#820, lav 19): »Er vi i familie?«, stamtræet, søgningen og login med bogmærker.
// Alt er opdigtet. Karen og Otto er bedsteforældre til Ida og Jens (fætter og kusine). Mads er formodet barn af Grete.
// Vera hører ikke til nogen familie.
const person = (id: number, navn: string, foedt: string, doed: string, koen: 'mand' | 'kvinde') => ({
  id, visning_navn: navn.split(' ')[0], visning_fuldt_navn: navn, visning_foedt: foedt, visning_doed: doed, visning_floruit: null,
  visning_titel: '', koen, privat: false, levende: false,
});
const PERSONER = [
  person(1, 'Otto Eksempel', '1700', '1760', 'mand'), person(2, 'Karen Eksempel', '1705', '1770', 'kvinde'),
  person(3, 'Henrik Eksempel', '1730', '1790', 'mand'), person(4, 'Grete Eksempel', '1735', '1800', 'kvinde'),
  person(5, 'Ida Eksempel', '1760', '1820', 'kvinde'), person(6, 'Jens Prøvesen', '1762', '1830', 'mand'),
  person(7, 'Mads Prøvesen', '1764', '1835', 'mand'), person(8, 'Vera Alene', '1740', '1801', 'kvinde'),
];
const led = (family_id: number, person_id: number, rolle: 'partner' | 'barn', konfidens = 'sikker') => ({ family_id, person_id, rolle, ordinal: 1, konfidens });
const FAMILIE = [
  led(1, 1, 'partner'), led(1, 2, 'partner'), led(1, 3, 'barn'), led(1, 4, 'barn'),
  led(2, 3, 'partner'), led(2, 5, 'barn'),
  led(3, 4, 'partner'), led(3, 6, 'barn'), led(3, 7, 'barn', 'formodet'),
];
const GODSER = [{ id: 1, navn: 'Eksempelgård', slags: 'Gods', sted_id: null }];
const LAESER = { epost: 'laeser@e2e.invalid', adgangskode: 'opdigtet-kode', uid: 'e2e-laeser-uid' };

/** Alle kald mockes. `bogmaerker` er databasens tabel; `skrivninger` er alle andre tabelskrivninger og redaktionens kald. */
async function mock(page: Page) {
  const tilstand = { bogmaerker: [] as string[], skrivninger: [] as string[], logout: 0 };
  await page.route('**/auth/v1/**', (route) => {
    const sti = new URL(route.request().url()).pathname.split('/auth/v1/')[1];
    const json = (status: number, body: unknown) => route.fulfill({ status, contentType: 'application/json', body: JSON.stringify(body) });
    if (sti === 'logout') { tilstand.logout += 1; return route.fulfill({ status: 204 }); }
    const { email, password } = (route.request().postDataJSON() ?? {}) as { email?: string; password?: string };
    if (sti !== 'token' || email !== LAESER.epost || password !== LAESER.adgangskode) {
      return json(400, { code: 400, error_code: 'invalid_credentials', msg: 'Invalid login credentials' });
    }
    return json(200, {
      access_token: 'e2e-opdigtet-adgang', token_type: 'bearer', expires_in: 3600, expires_at: Math.floor(Date.now() / 1000) + 3600,
      refresh_token: 'e2e-opdigtet-fornyelse',
      user: { id: LAESER.uid, email: LAESER.epost, aud: 'authenticated', role: 'authenticated', app_metadata: {}, user_metadata: {}, created_at: '2020-01-01T00:00:00Z' },
    });
  });
  await page.route('**/rest/v1/**', (route) => {
    const req = route.request();
    const url = new URL(req.url());
    const tabel = url.pathname.split('/rest/v1/')[1];
    const json = (body: unknown) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
    if (tabel === 'bookmark') {
      // Som databasens adgangsregler: uden læserens egen adgangsnøgle er der ingen bogmærker.
      if (req.headers().authorization !== 'Bearer e2e-opdigtet-adgang') return route.fulfill({ status: 401, contentType: 'application/json', body: '{"message":"ingen adgang"}' });
      if (req.method() === 'POST') {
        const krop = req.postDataJSON() as { person_id: number | string } | { person_id: number | string }[];
        tilstand.bogmaerker.push(...[krop].flat().map((r) => String(r.person_id)));
        return route.fulfill({ status: 201 });
      }
      if (req.method() === 'DELETE') {
        const id = url.searchParams.get('person_id')?.replace('eq.', '');
        tilstand.bogmaerker = tilstand.bogmaerker.filter((b) => b !== id);
        return route.fulfill({ status: 204 });
      }
      return json(tilstand.bogmaerker.map((b) => ({ person_id: Number(b) })));
    }
    if (tabel.startsWith('rpc/red_') || (req.method() !== 'GET' && !tabel.startsWith('rpc/'))) tilstand.skrivninger.push(`${req.method()} ${tabel}`);
    return json(tabel === 'person' ? PERSONER : tabel === 'family_member' ? FAMILIE : tabel === 'estate' ? GODSER
      : tabel === 'profiles' ? [{ rolle: 'medlem' }] : tabel === 'rpc/narrative_record_contract_version' ? 2
        : slaegtRpc(tabel, { person: PERSONER, family_member: FAMILIE }) ?? []);
  });
  return tilstand;
}

const resultat = (page: Page) => page.getByRole('region', { name: 'Resultat' });

test.describe('»Er vi i familie?«', () => {
  const vaelg = async (page: Page, felt: string, navn: string) => {
    await page.getByRole('combobox', { name: felt }).fill(navn);
    await page.getByRole('option', { name: new RegExp(navn) }).click();
  };

  test('to valgte personer giver slægtskab, vejen trin for trin og et link, der kan åbnes igen', async ({ page }) => {
    await mock(page);
    await page.goto('/slaegtskab');
    await vaelg(page, 'Første person', 'Ida Eksempel');
    await vaelg(page, 'Anden person', 'Jens Prøvesen');
    await expect(resultat(page).getByRole('heading', { level: 2 })).toHaveText('Fætter & kusine');
    const trin = page.getByRole('list', { name: 'Vejen, trin for trin' }).getByRole('link');
    await expect(trin).toHaveCount(5);
    await expect(trin.first()).toContainText('Ida Eksempel');
    await expect(trin.nth(2)).toContainText('Fælles ane');
    await expect(trin.last()).toContainText('Jens Prøvesen');
    await expect(page).toHaveURL(/a=5&b=6/);
    await page.reload();
    await expect(trin).toHaveCount(5);
  });

  test('et formodet led vises som usikkert', async ({ page }) => {
    await mock(page);
    await page.goto('/slaegtskab?a=5&b=7');
    await expect(resultat(page).getByRole('heading', { level: 2 })).toContainText('Sandsynligvis');
    await expect(resultat(page).getByText('Vejen går gennem et formodet led')).toBeVisible();
  });

  test('uden forbindelse siges det, og der vises ingen vej', async ({ page }) => {
    await mock(page);
    await page.goto('/slaegtskab?a=5&b=8');
    await expect(resultat(page).getByRole('heading', { level: 2 })).toHaveText(/ingen forbindelse/i);
    await expect(page.getByRole('list', { name: 'Vejen, trin for trin' })).toHaveCount(0);
  });

  test('et trin fører til personen, og Tilbage fører til resultatet', async ({ page }) => {
    await mock(page);
    await page.goto('/slaegtskab?a=5&b=6');
    await page.getByRole('list', { name: 'Vejen, trin for trin' }).getByRole('link', { name: /Henrik Eksempel/ }).click();
    await expect(page).toHaveURL(/\/person\/3$/);
    await expect(page.getByRole('heading', { level: 1 })).toContainText('Henrik Eksempel');
    await page.goBack();
    await expect(resultat(page)).toBeVisible();
  });
});

test.describe('stamtræet', () => {
  // Panelet handler om den valgte; den valgte og midten er den samme, til man trykker på et andet kort.
  const valgt = (page: Page, navn: string) => page.getByRole('complementary', { name: `Kort om ${navn}` });
  const traeet = (page: Page) => page.getByRole('group', { name: /^Stamtræet/ });

  test('forældre og børn står om personen; et klik vælger, og »Sæt i midten« bygger træet om', async ({ page }) => {
    await mock(page);
    await page.goto('/slaegt/reventlow/stamtrae?fokus=3');
    const kort = (navn: string) => traeet(page).getByRole('link', { name: new RegExp(`^${navn}`) });
    await expect(valgt(page, 'Henrik Eksempel')).toBeVisible();
    await expect(kort('Otto Eksempel')).toBeVisible();
    await expect(kort('Ida Eksempel').first()).toBeVisible();
    await expect(kort('Jens Prøvesen')).toHaveCount(0);
    await kort('Karen Eksempel').first().click();
    await expect(page).toHaveURL(/fokus=2/);
    await expect(valgt(page, 'Karen Eksempel')).toBeVisible();
    await page.getByRole('button', { name: 'Sæt i midten' }).click();
    await expect(page.locator('.st-k.midte')).toContainText('Karen Eksempel');
    await page.getByRole('button', { name: '‹ Tilbage', exact: true }).click();
    await expect(page.locator('.st-k.midte')).toContainText('Henrik Eksempel');
  });

  test('søgning i slægten finder en person og sætter den i midten', async ({ page }) => {
    await mock(page);
    await page.goto('/slaegt/reventlow/stamtrae?fokus=3');
    await page.getByRole('searchbox', { name: 'Søg person' }).fill('Jens');
    await page.getByRole('main').getByRole('link', { name: /Jens Prøvesen/ }).click();
    await expect(page).toHaveURL(/fokus=6/);
    await expect(valgt(page, 'Jens Prøvesen')).toBeVisible();
    await expect(page.locator('.st-k.midte')).toContainText('Jens Prøvesen');
  });
});

test.describe('søgningen', () => {
  const traef = (page: Page) => page.getByRole('region', { name: 'Resultater' }).getByRole('link');

  test('fra sidehovedet til en person og tilbage til de samme træffere', async ({ page }) => {
    await mock(page);
    await page.goto('/slaegtskab');
    await page.getByRole('searchbox', { name: 'Søg i Aarbogen' }).fill('Prøvesen');
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(/\/soeg\?q=/);
    await expect(traef(page)).toHaveCount(2);
    await traef(page).filter({ hasText: 'Jens' }).click();
    await expect(page).toHaveURL(/\/person\/6$/);
    await page.goBack();
    await expect(page.getByRole('searchbox', { name: 'Søgeord' })).toHaveValue('Prøvesen');
    await expect(traef(page)).toHaveCount(2);
  });

  test('et årstal skiller to med samme efternavn, og en besiddelse findes på navnet', async ({ page }) => {
    await mock(page);
    await page.goto('/soeg?q=Pr%C3%B8vesen%201762');
    await expect(traef(page)).toHaveCount(1);
    await expect(traef(page)).toContainText('Jens Prøvesen');
    await page.getByRole('searchbox', { name: 'Søgeord' }).fill('Eksempelgård');
    await expect(page.getByRole('status').filter({ hasText: '1 besiddelse' })).toBeVisible();
    await expect(traef(page)).toContainText('Eksempelgård');
  });

  test('nul træffere forklares', async ({ page }) => {
    await mock(page);
    await page.goto('/soeg?q=xyzxyz');
    await expect(page.getByRole('status').filter({ hasText: 'Ingen resultater' })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Resultater' }).getByRole('heading', { level: 2 })).toBeVisible();
    await expect(traef(page)).toHaveCount(0);
  });
});

test.describe('login', () => {
  const dialog = (page: Page) => page.getByRole('dialog', { name: 'Log ind' });
  const logInd = async (page: Page, kode: string) => {
    await dialog(page).getByLabel('E-mail').fill(LAESER.epost);
    await dialog(page).getByLabel('Adgangskode').fill(kode);
    await page.keyboard.press('Enter');
  };

  test('forkert adgangskode forklares på dansk, og Escape lukker uden login', async ({ page }) => {
    await mock(page);
    await page.goto('/min-side');
    await page.getByRole('button', { name: 'Log ind' }).click();
    await logInd(page, 'forkert');
    await expect(dialog(page).getByRole('alert')).toHaveText('E-mail eller adgangskode er forkert.');
    await page.keyboard.press('Escape');
    await expect(dialog(page)).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Log ind' })).toBeVisible();
  });

  test('et bogmærke gemmes, overlever en genindlæsning og er væk efter logout', async ({ page }) => {
    const db = await mock(page);
    await page.goto('/slaegt/reventlow/stamtrae?fokus=5');
    await page.getByRole('button', { name: 'Log ind' }).click();
    await logInd(page, LAESER.adgangskode);
    await expect(page.getByRole('button', { name: 'Log ud' })).toBeVisible();
    await page.getByRole('complementary').getByRole('button', { name: 'Bogmærk denne person' }).click();
    await expect.poll(() => db.bogmaerker).toEqual(['5']);
    const ida = page.getByRole('main').getByRole('link', { name: /Ida Eksempel/ });
    await page.goto('/min-side/bogmaerker');
    await expect(ida).toBeVisible();
    await page.getByRole('button', { name: 'Log ud' }).click();
    await expect(page.getByRole('button', { name: 'Log ind' }).first()).toBeVisible();
    await expect(ida).toHaveCount(0);
    expect(db.logout).toBe(1);
    expect(db.skrivninger).toEqual([]);
  });
});

// Den, der ikke selv står i Aarbogen, vælger en forfar på Min side; valget huskes og styrer ordene på personsiden og i stamtræet.
test('»Det er min forfar« huskes og bruges på personsiden og i stamtræet', async ({ page }) => {
  await mock(page);
  await page.goto('/min-side');
  await page.getByRole('radio', { name: 'Det er min forfar' }).check();
  await page.getByRole('combobox').fill('Ida');
  await page.getByRole('option', { name: /Ida Eksempel/ }).click();
  await expect(page.getByTestId('min-side-valgt')).toHaveText(/^Din forfar i Aarbogen: Ida Eksempel/);
  await page.reload();
  await expect(page.getByRole('radio', { name: 'Det er min forfar' })).toBeChecked();
  await page.getByRole('link', { name: /^Ida Eksempel/ }).click();
  await expect(page.getByTestId('slaegtskab-kontekst')).toHaveText('Det er din forfar');
  await page.getByRole('navigation').getByRole('link', { name: 'Stamtræ' }).first().click();
  await expect(page.getByRole('group', { name: /^Stamtræet/ }).getByText('Din forfar')).toBeVisible();
});
