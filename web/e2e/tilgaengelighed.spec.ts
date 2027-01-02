import { expect, test, type Page } from '@playwright/test';
import { TABLE_FIXTURES } from './fixtures';

// #820 PR E: tastatur og synlig fokusring i en rigtig browser. Opdigtede data; ingen kald når nettet.
async function mock(page: Page) {
  await page.route('**/rest/v1/**', (route) => {
    const sti = new URL(route.request().url()).pathname.split('/rest/v1/')[1] ?? '';
    const body = sti === 'rpc/narrative_record_contract_version' ? 2 : TABLE_FIXTURES[sti] ?? [];
    return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(body) });
  });
}
const ring = (page: Page) => page.evaluate(() => {
  const s = getComputedStyle(document.activeElement!);
  return { farve: s.outlineColor, stil: s.outlineStyle, tekst: document.activeElement!.textContent };
});
const BORDEAUX = 'rgb(136, 26, 51)'; const GULD = 'rgb(231, 201, 143)';

test('svarkortet: fokusringen er gylden på mørk bund og bordeaux på lys, og svaret står i statusfeltet', async ({ page }) => {
  await mock(page);
  await page.goto('/slaegtskab?a=1&b=1');
  const kopier = page.getByRole('button', { name: 'Kopiér link til resultatet' });
  await expect(kopier).toBeVisible();
  await expect(page.getByTestId('slaegtskab-svar')).toContainText('Person 1 af Testslægten');
  await page.getByRole('button', { name: 'Byt om på de to personer' }).focus();
  await page.keyboard.press('Shift+Tab'); await page.keyboard.press('Tab');
  expect(await ring(page)).toMatchObject({ farve: BORDEAUX, stil: 'solid' });
  await kopier.focus();
  await page.keyboard.press('Shift+Tab'); await page.keyboard.press('Tab');
  expect(await ring(page)).toMatchObject({ farve: GULD, stil: 'solid', tekst: 'Kopiér link til resultatet' });
});

test('»Gennemse hele slægten«: sorteringen kan vælges med tastatur', async ({ page }) => {
  await mock(page);
  await page.goto('/slaegt/reventlow/stamtrae');
  await page.getByRole('button', { name: /^Viser/ }).click();
  await page.getByRole('button', { name: /Gennemse hele slægten/ }).click();
  const foedt = page.getByRole('button', { name: 'Født', exact: true });
  await expect(foedt).toHaveAttribute('aria-pressed', 'false');
  await foedt.focus();
  await page.keyboard.press('Enter');
  await expect(foedt).toHaveAttribute('aria-pressed', 'true');
});
