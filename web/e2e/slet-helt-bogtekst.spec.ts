import { expect, test } from '@playwright/test';
import { logIndSomRedaktoer, mockRedaktion } from './fixtures';

// #883: »Slet helt« med bogens tekst, hele vejen: kontrolliste, dækning med egen bekræftelse og sletning. Alle Supabase-kald
// er mocket (fixtures.ts); prøven kræver til sidst, at intet ukendt er læst, og at netop de ventede skrivekald er sendt.
// Alle navne og tekster er opdigtede.

const PERSON = 900001;
const FOER = 'a'.repeat(64);
const EFTER = 'b'.repeat(64);
const DAEKNING = 'd'.repeat(64);
const SVAR = 'f'.repeat(64);
const SUM = '5'.repeat(64);
const STED = { tabel: 'private.source_observation', pk: { id: 'obs-1' }, kolonne: 'verbatim_text', fra: 5, til: 12 };

test('slet helt: kontrollisten besvares, et sted dækkes, og profilen slettes', async ({ page }) => {
  const mock = await mockRedaktion(page);
  let daekket = false;
  const linjer = [
    { grund: 'navn_staar_stadig', source_id: 1, side: '12', source_record_id: 'post-1', tabel: STED.tabel, pk: STED.pk, kolonne: STED.kolonne, steder: [{ fra: STED.fra, til: STED.til }], kan_daekkes: true },
    // Uden kilde: kan ikke dækkes. Den ældre udgave skal krydses af som set; den nuværende biografi kræver intet.
    { grund: 'aeldre_udgave', tabel: 'public.change_event', pk: { tabel: 'narrative', id: 3 }, kolonne: 'tekst', antal: 2, kan_daekkes: false },
    { grund: 'biografi_uden_binding', tabel: 'public.narrative', pk: { id: 8 }, kolonne: 'tekst', steder: [{ fra: 0, til: 7 }], kan_daekkes: false },
  ];
  // Læsningerne ligger foran redaktionsmocken, som ellers ville tælle dem som skrivninger.
  const laes = (navn: string, svar: (body: Record<string, unknown>) => unknown) =>
    page.route(`**/rest/v1/rpc/${navn}`, (route) => route.fulfill({ status: 200, contentType: 'application/json',
      body: JSON.stringify(svar((route.request().postDataJSON() ?? {}) as Record<string, unknown>)) }));
  await laes('red_slet_person_preview', () => ({ kanFortrydes: false, aarsag: 'levende' }));
  await laes('red_slet_person_helt_preview', () => ({
    person_id: PERSON, navn: `Eksempel ${'Langtnavn'.repeat(15)}`, sha256: daekket ? EFTER : FOER, steder: {}, familier_slettes: [], familier_bevares: [],
    blokeringer: [], advarsler: [], til_kontrol: [], levende_bruger: false,
    bogtekst: { lister: [{ source_id: 1, egne_poster: 1, andres_poster: 2 }], kontrol: daekket ? linjer.slice(1) : linjer,
      bliver: [{ source_id: 9, poster: 1 }], aabne_importer: [], aabne_koersler: [], plan_sha256: 'c'.repeat(64) },
    poster_uden_profil: { antal: 1, lister: [{ source_id: 1, antal: 1 }], sum: SUM },
  }));
  await laes('red_slet_poster_uden_profil', (b) => (b.p_sum === SUM && b.p_fra === 0
    ? [{ source_id: 1, source_record_id: 'post-9', persona_id: 'pers-9', side: '14', tabel: STED.tabel, pk: { id: 'obs-9' } }] : []));
  await laes('red_person_navn_i_log', () => ({ soegt: true, navne: ['Eksempel Nielsen'], antal: 0, fund: [] }));
  await laes('red_slet_kildetekst_uddrag', (b) => (b.p_fund as object[]).map((f) => ({ ...f, foer: 'Søn: ', sted: 'Eksempel', efter: ', kusk.', afkortet: false })));
  await laes('red_slet_kildetekst_preview', () => ({ lister: [{ source_id: 1, egne_poster: 0, andres_poster: 1 }], kontrol: [], bliver: [],
    aabne_importer: [], aabne_koersler: [], plan_sha256: 'c'.repeat(64), sha256: DAEKNING,
    // Det, databasen kræver et svar på i selve dækningen: personens stykke hos en anden.
    skal_besvares: [{ grund: 'stykke_i_andens_post', source_id: 1, side: '13', source_record_id: 'post-2', tabel: STED.tabel, pk: { id: 'obs-2' }, kolonne: STED.kolonne,
      steder: [{ fra: 0, til: 4 }], kan_daekkes: true, noegle: SVAR }] }));
  mock.tillad.red_slet_kildetekst = () => { daekket = true; return { body: { raekker: 3, importer_lukket: 0 } }; };
  mock.tillad.red_slet_person_helt = () => ({ body: null });

  await logIndSomRedaktoer(page, `/redaktion/person/${PERSON}`);
  await page.getByText('Slet person…').click();
  const dialog = page.getByRole('dialog');
  const slet = dialog.getByRole('button', { name: 'Slet helt (kan ikke fortrydes)' });
  await expect(dialog.getByRole('heading', { name: 'Kontrolliste for bogens tekst (3)' })).toBeVisible();
  await expect(dialog.getByText('2 linjer på kontrollisten mangler et svar, før du kan slette.')).toBeVisible();
  await expect(dialog.getByText(/kan ikke dækkes her, heller ikke ved at rette biografien\. En fortrydelse kan bringe teksten tilbage\./)).toBeVisible();

  await page.setViewportSize({ width: 320, height: 800 });
  expect(await dialog.getByRole('heading', { level: 2 }).evaluate((e) => e.scrollWidth - e.clientWidth)).toBeLessThanOrEqual(0);
  await page.setViewportSize({ width: 1280, height: 720 });
  await dialog.getByRole('button', { name: /Vis teksten i de næste/ }).click();
  await expect(dialog.locator('mark').first()).toHaveText('Eksempel');
  await dialog.getByRole('checkbox', { name: 'Jeg har set, at teksten bliver stående i linje 2' }).check();
  await dialog.getByRole('radio', { name: 'Dæk stedet' }).check();
  await dialog.getByRole('button', { name: /Se hvad der dækkes i linje/ }).click();
  const bekraeft = dialog.getByRole('group', { name: 'Bekræft dækningen' });
  await expect(bekraeft.getByText('Det kan ikke fortrydes, heller ikke hvis profilen alligevel ikke slettes.')).toBeVisible();
  expect(mock.skrivninger).toEqual([]);
  // Det, der bliver stående, skal ses og besvares først.
  const ja = bekraeft.getByRole('button', { name: 'Ja, dæk teksten' });
  await expect(ja).toBeDisabled();
  await bekraeft.getByRole('button', { name: 'Vis teksten i dækningens linje 1' }).click();
  await expect(bekraeft.locator('mark')).toHaveText('Ekse');
  await bekraeft.getByRole('radio', { name: 'Dæk det stykke, jeg markerer' }).check();
  await bekraeft.getByRole('textbox').press('ControlOrMeta+a');
  await expect(bekraeft.getByText('Dette dækkes: »Eksempel«')).toBeVisible();
  await expect(ja).toBeDisabled();
  await page.setViewportSize({ width: 320, height: 800 });
  expect(await dialog.evaluate((e) => e.scrollWidth - e.clientWidth)).toBeLessThanOrEqual(0);
  await page.setViewportSize({ width: 1280, height: 720 });
  await bekraeft.getByRole('radio', { name: 'Lad den stå' }).check();
  await bekraeft.getByRole('button', { name: 'Ja, dæk teksten' }).click();

  await expect(dialog.getByText('Teksten er dækket. Profilen er ikke slettet endnu.')).toBeVisible();
  await expect(dialog.getByRole('heading', { name: 'Kontrolliste for bogens tekst (2)' })).toBeFocused();
  await expect(dialog.getByRole('radio')).toHaveCount(0);
  // Krydset huskes for den uændrede linje (nu nummer 1), så intet mangler efter dækningen.
  await expect(dialog.getByRole('checkbox', { name: 'Jeg har set, at teksten bliver stående i linje 1' })).toBeChecked();
  await expect(dialog.getByText(/mangler et svar/)).toHaveCount(0);
  const stilling = dialog.getByRole('checkbox', { name: 'Jeg har taget stilling til posterne uden profil' });
  await expect(stilling).toBeDisabled();
  await dialog.getByLabel('Personens id').fill(String(PERSON));
  await expect(slet).toBeDisabled();
  await dialog.getByRole('button', { name: 'Åbn posterne uden profil' }).click();
  await expect(dialog.getByRole('listitem', { name: 'Post 1 uden profil' })).toBeVisible();
  await stilling.check();
  await slet.click();
  await expect(dialog.getByText('Profilen er slettet.', { exact: true })).toBeVisible();

  expect(mock.skrivninger.map((s) => [s.navn, s.body])).toEqual([
    ['red_slet_kildetekst', { p_person_id: PERSON, p_personaer: [], p_hele_poster: [], p_fund: [STED, { staar: SVAR }], p_preview_sha256: DAEKNING }],
    ['red_slet_person_helt', { p_person_id: PERSON, p_preview_sha256: EFTER }],
  ]);
  expect(mock.ukendte).toEqual([]);
});
