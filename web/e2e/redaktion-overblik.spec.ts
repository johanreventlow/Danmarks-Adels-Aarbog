import { expect, test, type Page } from '@playwright/test';
import { logIndSomRedaktoer, mockRedaktion, SAMLET, tilfoejSamletPerson, tilladRetOgFortryd } from './fixtures';

// #552 etape 3: Overblik, søgning og menu på computer og telefon. Data er opdigtede (fixtures.ts).
const linje = (page: Page, navn: string) => page.getByRole('region', { name: 'Kræver din stilling' }).getByRole('listitem').filter({ hasText: navn });

for (const viewport of [{ width: 1280, height: 800 }, { width: 390, height: 844 }]) {
  const telefon = viewport.width < 720;
  test.describe(`${viewport.width} px`, () => {
    test.use({ viewport });

    test('Overblik → link → listen har samme antal', async ({ page }) => {
      const mock = await mockRedaktion(page);
      await logIndSomRedaktoer(page, '/redaktion');
      await expect(page.getByRole('heading', { name: 'Overblik' })).toBeVisible();
      const uden = linje(page, 'Godser uden sted');
      await expect(uden).not.toContainText('Henter');
      const tekst = (await uden.textContent())!.replace('Godser uden sted', '');
      const antal = tekst === 'Ingen lige nu' ? 0 : Number(tekst);
      await uden.getByRole('link').click();
      await expect(page).toHaveURL(/\/redaktion\/estate\?filter=uden-sted$/);
      await expect(page.getByRole('heading', { name: new RegExp(`^Godser · ${antal} af \\d+$`) })).toBeVisible();
      await page.goBack();
      await expect(page.getByRole('heading', { name: 'Overblik' })).toBeVisible();
      expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
      expect(mock.skrivekald).toEqual([]);
      expect(mock.ukendte).toEqual([]);
    });

    test('fortryd den seneste ændring', async ({ page }) => {
      const mock = await mockRedaktion(page);
      tilfoejSamletPerson(mock);
      tilladRetOgFortryd(mock);
      await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
      await page.getByRole('button', { name: 'Ret Død', exact: true }).click();
      const panel = page.getByRole('dialog', { name: 'Ret: Død' });
      await panel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
      await panel.getByLabel('Oplysning', { exact: true }).fill('1782');
      await panel.getByLabel(/^Note/).fill('Eksempelnote');
      await panel.getByRole('button', { name: 'Gem', exact: true }).click();
      await expect(panel).toHaveCount(0);
      await page.getByRole('navigation', { name: 'Redaktionen' }).getByRole('link', { name: 'Overblik' }).click();
      const raekker = page.getByTestId('seneste-raekke');
      await expect(raekker).toHaveCount(1);
      await raekker.getByRole('button', { name: 'Fortryd', exact: true }).click();
      await expect(raekker).toHaveCount(2);
      await expect(raekker.nth(1)).toContainText('Fortrudt');
      expect(mock.skrivninger.map((s) => s.navn)).toEqual(['red_edit_oplysning', 'red_fortryd_change_set']);
      expect(mock.ukendte).toEqual([]);
    });

    test('søg → post → tilbage', async ({ page }) => {
      const mock = await mockRedaktion(page);
      mock.navneformer = { [mock.steder[0].id]: ['Gammelprøve'] };
      await logIndSomRedaktoer(page, '/redaktion');
      if (telefon) await page.getByRole('link', { name: 'Søg', exact: true }).click();
      else { await page.getByLabel('Søg på tværs').fill('eksempel'); await page.getByLabel('Søg på tværs').press('Enter'); }
      const felt = page.getByLabel('Søg i redaktionen');
      if (telefon) await felt.fill('eksempel');
      await expect(page).toHaveURL(/\/redaktion\/soeg\?q=eksempel$/);
      await page.getByRole('region', { name: 'Personer' }).getByRole('link', { name: /Eksempel Jensen/ }).click();
      if (telefon) { // den samlede side, og derfra den gamle (R40-11)
        await expect(page).toHaveURL(/\/redaktion\/person\/-2\/samlet$/);
        await page.getByRole('link', { name: 'Åbn den gamle visning', exact: true }).first().click();
      }
      await expect(page).toHaveURL(/\/redaktion\/person\/-2$/);
      if (telefon) await page.goBack();
      await page.goBack();
      await expect(felt).toHaveValue('eksempel');
      await felt.fill('gammelprøve');
      await expect(page.getByRole('region', { name: 'Steder' }).getByRole('listitem')).toHaveCount(1);
      expect(mock.ukendte).toEqual([]);
    });

    test('ét opslag fejler, resten vises', async ({ page }) => {
      await mockRedaktion(page);
      await page.route('**/rest/v1/rpc/red_source_persona_queue', (r) => r.fulfill({ status: 500, contentType: 'application/json', body: '{"message":"opdigtet fejl"}' }));
      await logIndSomRedaktoer(page, '/redaktion');
      await expect(linje(page, 'Uafklarede kildepersonaer')).toContainText('Kunne ikke hentes');
      await expect(linje(page, 'Godser uden sted')).not.toContainText(/Kunne ikke|Henter/);
      await expect(page.getByText('Ingen ændringer endnu.')).toBeVisible();
    });
  });
}

test('en gæst får ingen redaktionskode', async ({ page }) => {
  await mockRedaktion(page);
  const hentet: string[] = [];
  page.on('request', (r) => hentet.push(new URL(r.url()).pathname));
  await page.goto('/');
  await page.waitForLoadState('load');
  expect(hentet.some((s) => s.startsWith('/src/'))).toBe(true);
  expect(hentet.filter((s) => /^\/src\/(redaktion\/|Redaktion\.tsx)/.test(s))).toEqual([]);
});

test('ugemt tekst spørger ved menuen', async ({ page }) => {
  const mock = await mockRedaktion(page);
  tilfoejSamletPerson(mock);
  await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.ny}/samlet`);
  await page.getByRole('button', { name: 'Ret Død', exact: true }).click();
  const panel = page.getByRole('dialog', { name: 'Ret: Død' });
  await panel.getByRole('radio', { name: 'Jeg har en bedre oplysning' }).check();
  await panel.getByLabel('Oplysning', { exact: true }).fill('1782');
  await page.getByRole('navigation', { name: 'Redaktionen' }).getByRole('link', { name: 'Godser' }).click();
  await page.getByRole('button', { name: 'Bliv' }).click();
  await expect(panel.getByLabel('Oplysning', { exact: true })).toHaveValue('1782');
});
