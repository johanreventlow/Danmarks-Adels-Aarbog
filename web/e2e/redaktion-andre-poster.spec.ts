import { expect, test } from '@playwright/test';
import { logIndSomRedaktoer, mockRedaktion, SAMLET, tilfoejSamletPerson } from './fixtures';

test('personens side siger, hvilken årbog den er fra, og viser familien fra den anden post', async ({ page }) => {
  const mock = await mockRedaktion(page);
  tilfoejSamletPerson(mock);
  const medlem = (family_id: number, person_id: number, rolle: string) => ({ family_id, person_id, rolle, ordinal: 1, konfidens: 'sikker' });
  mock.tabeller.family = [{ id: 900071, type: 'ugift union' }, { id: 900072, type: 'vielse' }];
  mock.tabeller.family_member = [medlem(900071, SAMLET.ny, 'partner'), medlem(900071, -2, 'partner'), medlem(900071, -3, 'barn'), medlem(900072, SAMLET.gammel, 'partner')];
  await logIndSomRedaktoer(page, `/redaktion/person/${SAMLET.gammel}`);

  const felt = page.getByRole('note', { name: 'Personens andre poster' });
  await expect(felt).toContainText('Du ser posten fra DAA Eksempel 1920 (linje I, nr. 7)');
  await expect(felt).toContainText('en post i DAA Eksempel 1950');
  await expect(felt).toContainText('Dér står 1 forhold og 1 barn.');
  const familie = page.getByRole('group', { name: 'Familie i DAA Eksempel 1950' });
  await expect(familie).toContainText(/uden for ægteskab med .+ · børn: /);

  await familie.getByRole('link', { name: 'Ret familien på den post →' }).click();
  await expect(page).toHaveURL(new RegExp(`/redaktion/person/${SAMLET.ny}$`));
  await expect(felt).toContainText('Du ser posten fra DAA Eksempel 1950');
  await expect(page.getByRole('group', { name: 'Familie i DAA Eksempel 1920' })).toHaveCount(0);
  expect(mock.ukendte).toEqual([]);
});
