import { expect, test } from '@playwright/test';
import { logIndSomRedaktoer, mockRedaktion } from './fixtures';

// #552 etape 3: liste → filter → post → Næste → tilbage, på computer og telefon. Data er opdigtede (fixtures.ts).
for (const viewport of [{ width: 1280, height: 800 }, { width: 390, height: 844 }]) {
  const samlet = viewport.width < 720 ? '/samlet' : ''; // på telefon åbner listen den samlede side (R40-11)
  test.describe(`${viewport.width} px`, () => {
    test.use({ viewport });

    test('filter, post, næste og tilbage giver samme liste', async ({ page }) => {
      const mock = await mockRedaktion(page);
      mock.tabeller.person = mock.tabeller.person.map((p) => (Number(p.id) === -1 ? p : { ...p, privat: true }));
      await logIndSomRedaktoer(page, '/redaktion/person');
      await expect(page.getByRole('heading', { name: 'Personer · 4' })).toBeVisible();
      // Uden en åben post ved siden af bruger listen hele skærmens bredde, også på telefon (R40-12).
      expect((await page.getByRole('link', { name: /Eksempel Jensen/ }).boundingBox())!.width).toBeGreaterThan(viewport.width - 60);
      if (viewport.width > 720) await page.getByRole('group', { name: 'Filter' }).getByRole('button', { name: 'Privat' }).click();
      else await page.getByLabel('Filter').selectOption('privat');
      await expect(page).toHaveURL(/\/redaktion\/person\?filter=privat$/);
      const liste = page.getByRole('heading', { name: 'Personer · 3 af 4' });
      await expect(liste).toBeVisible();

      await page.getByRole('link', { name: /Eksempel Jensen/ }).click();
      await expect(page).toHaveURL(new RegExp(`/person/-2${samlet}\\?filter=privat$`));
      const linje = page.getByRole('navigation', { name: 'Listen' });
      await expect(linje).toContainText('1 af 3');
      await linje.getByRole('button', { name: 'Næste' }).click();
      await expect(page).toHaveURL(new RegExp(`/person/-3${samlet}\\?filter=privat$`));
      await expect(linje).toContainText('2 af 3');

      await page.goBack();
      await expect(page).toHaveURL(/\/redaktion\/person\?filter=privat$/);
      await expect(liste).toBeVisible();
      await expect(linje).toHaveCount(0);
      expect(mock.skrivekald).toEqual([]);
      expect(mock.ukendte).toEqual([]);
    });

    test('en gammel adresse med id åbner posten', async ({ page }) => {
      const mock = await mockRedaktion(page);
      await logIndSomRedaktoer(page, '/redaktion/person/-2');
      await expect(page.getByText('id -2')).toBeVisible();
      expect(mock.ukendte).toEqual([]);
    });
  });
}
