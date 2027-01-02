import { expect, test, type Page } from '@playwright/test';

// Går siderne igennem på stor skærm og telefon med lige så mange og lige så rodede data som i virkeligheden. Billederne skal ses:
// testene fanger fejl og vandret rulning, ikke om siden ligner den godkendte prøve.
const UD = process.env.PROEV_UD ?? '/tmp/daa-proevebase/billeder';
const API = 'http://localhost:54321/rest/v1';
const SKAERME = [['stor', 1360, 850], ['telefon', 390, 844]] as const;
const SIDER: [string, string][] = [
  ['forside', '/'], ['slaegter', '/slaegter'], ['slaegt', '/slaegt/reventlow'], ['slaegt-mange-linjer', '/slaegt/havmark'], ['slaegt-stamtrae', '/slaegt/havmark/stamtrae'],
  ['stamtrae', '/stamtrae'], ['besiddelser', '/slaegt/reventlow/besiddelser'], ['vaaben', '/slaegt/havmark/vaaben'], ['kort', '/kort'], ['soeg', '/soeg?q=Claus'],
];
// Personer fundet i data, så listen holder, når data ændres.
const PERSONER: [string, string][] = [
  ['person-billede', 'relation?select=id:subjekt_id&subjekt_type=eq.person&objekt_type=eq.media&limit=1'],
  ['person-to-udgaver', 'relation?select=id:objekt_id&rolle=eq.samme_som&order=id.desc&limit=1'],
  ['person-fire-aegteskaber', 'family_member?select=id:person_id&rolle=eq.partner&order=ordinal.desc&limit=1'],
];

function lyt(page: Page): string[] {
  const fejl: string[] = [];
  page.on('pageerror', (e) => fejl.push(e.message));
  // Filerne »mangler-…« findes med vilje ikke.
  page.on('response', (r) => { if (r.status() >= 400 && r.url().startsWith(API)) fejl.push(`${r.status()} ${r.url()}`); });
  page.on('requestfailed', (r) => { if (r.url().startsWith(API) && r.failure()?.errorText !== 'net::ERR_ABORTED') fejl.push(`${r.failure()?.errorText} ${r.url()}`); });
  return fejl;
}

async function se(page: Page, navn: string) {
  await page.waitForLoadState('networkidle');
  // Kun det, der er på skærmen: personsidens kort hentes først, når man ruller ned til det.
  await expect.poll(() => page.getByText(/^(Indlæser|Henter)/).evaluateAll((l) => l.filter((e) => e.getBoundingClientRect().top < window.innerHeight).length), { timeout: 30_000 }).toBe(0);
  await page.waitForTimeout(700); // kortets og træets bevægelse
  await expect(page.getByText('Noget gik galt')).toHaveCount(0);
  await page.screenshot({ path: `${UD}/${navn}.png` });
  expect.soft(await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth), 'vandret rulning').toBeLessThanOrEqual(0);
}

/** Andelen af skærmen, der er mættet rød: kortets skygger, når de lægger sig oven på hinanden. */
async function roedAndel(page: Page): Promise<number> {
  const png = (await page.screenshot()).toString('base64');
  return page.evaluate(async (data) => {
    const b = await createImageBitmap(await (await fetch(`data:image/png;base64,${data}`)).blob());
    const c = new OffscreenCanvas(b.width, b.height).getContext('2d')!;
    c.drawImage(b, 0, 0);
    const p = c.getImageData(0, 0, b.width, b.height).data;
    let n = 0;
    for (let i = 0; i < p.length; i += 4) if (p[i] - p[i + 1] > 70 && p[i + 1] < 110) n++;
    return n / (p.length / 4);
  }, png);
}

for (const [skaerm, width, height] of SKAERME) {
  test.describe(skaerm, () => {
    test.use({ viewport: { width, height } });

    for (const [navn, sti] of SIDER) {
      test(navn, async ({ page }) => {
        const fejl = lyt(page);
        await page.goto(sti);
        await se(page, `${navn}-${skaerm}`);
        expect(fejl).toEqual([]);
      });
    }

    for (const [navn, opslag] of PERSONER) {
      test(navn, async ({ page, request }) => {
        const fejl = lyt(page);
        const [{ id }] = await (await request.get(`${API}/${opslag}`)).json() as { id: number }[];
        await page.goto(`/person/${id}`);
        await expect(page.getByRole('heading', { level: 1 })).toBeVisible();
        await se(page, `${navn}-${skaerm}`);
        expect(fejl).toEqual([]);
      });
    }

    // Skyggerne om de usikre steder må ikke flyde sammen til én stor plet (fundet 2027-01-02, da to slægter blev valgt).
    test('kort-to-slaegter', async ({ page }) => {
      const fejl = lyt(page);
      await page.goto('/kort');
      await page.getByRole('button', { name: /^Viser/ }).click();
      const viser = page.getByRole('dialog', { name: 'Viser' });
      await viser.getByText('Ulvedal').first().click();
      await viser.getByText('Havmark').first().click();
      await page.keyboard.press('Escape');
      await se(page, `kort-to-slaegter-${skaerm}`);
      expect(await roedAndel(page)).toBeLessThan(0.08);
      expect(fejl).toEqual([]);
    });
  });
}

test('redaktøren kan logge ind og åbne en person', async ({ page }) => {
  const fejl = lyt(page);
  await page.goto('/redaktion/person/1');
  await page.getByLabel('E-mail').fill('redaktoer@proeve.invalid');
  await page.getByLabel('Adgangskode').fill('proeve');
  await page.getByRole('button', { name: 'Log ind' }).click();
  await expect(page.getByText(/Ulvedal/).first()).toBeVisible({ timeout: 30_000 });
  await se(page, 'redaktion-person');
  expect(fejl).toEqual([]);
});
