// @vitest-environment jsdom
import { linje, saet } from '../../../test/historikFixtur';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { ComponentProps } from 'react';
import { hentKortredaktoerListe, hentNavneformer, hentStedBrug, hentStedRegister, type KortSted, type Navneform } from '../../../data/kortredaktoer';
import { mapHistRow } from '../../../data/historik';
import { strukturFejl, submitChange } from '../../../data/redaktionWrite';
import type { FortrydUdfald } from '../../useFortryd';
import { Kvittering } from '../Kvittering';
import { SammenlaegDialog } from '../SammenlaegDialog';
import { StedPlacering } from '../StedPlacering';

const rpc = vi.hoisted(() => vi.fn());
vi.mock('../../../supabase', () => ({ supabase: { rpc, auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../../../data/redaktionWrite', async (orig) => ({
  ...(await orig<typeof import('../../../data/redaktionWrite')>()),
  submitChange: vi.fn(),
}));
vi.mock('../../../data/kortredaktoer', async (orig) => ({
  ...(await orig<typeof import('../../../data/kortredaktoer')>()),
  hentKortredaktoerListe: vi.fn(),
  hentStedRegister: vi.fn(),
  hentStedTyper: vi.fn().mockResolvedValue([{ code: 'kirke', label: 'Kirke' }]),
  hentNavneformer: vi.fn(),
  hentStedBrug: vi.fn(async (id: string) => ({
    sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
    fakta: [{
      fact_id: '11', faktatype: id === '3' ? 'Testdåb' : 'Testvielse', subjekt_type: 'family', subjekt_id: '21',
      navn: null, levende: null, partnere: [], konklusion_status: null,
      dato_raw: null, date_min: null, date_max: null, kilder: [], narrativ: null,
    }],
    godser: [], boern: [], antal: { fakta: 1, godser: 0, boern: 0 }, afkortet: false,
  })),
}));

const sted = (id: string, navn: string | null, over: Partial<KortSted> = {}): KortSted => ({
  id, navn, type: 'kirke', parent_id: null, lat: null, lon: null, wikidata_qid: null,
  koord_kilde: null, koord_sikkerhed: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false, ...over,
});
const STEDER = [
  sted('1', 'Testby', { type: 'by' }),
  sted('3', 'koret i Testrup Kirke', { parent_id: '1' }),
  sted('4', 'Testrup Kirke', { parent_id: '1' }),
  sted('5', 'Kapellet ved Testrup Kirke'),
  sted('6', 'Testland', { type: 'land' }),
  sted('7', 'Testregion', { type: 'region' }),
  sted('8', 'Testhenvisning', { type: 'relativ_henvisning' }),
];
const register = (...over: KortSted[]) => new Map([...STEDER, ...over].map((s) => [s.id, s]));
const form = (detalje: string | null, over: Partial<Navneform> = {}): Navneform => ({
  id: '12', navneform: 'Koret  i Testrup Kirke', detalje, oprindelse: 'sammenlaegning',
  opslag: false, antal_fakta: 3, detalje_redaktion: false, ...over,
});
const SVAR = { flyttet_fakta: 3, flyttet_godser: 1, flyttet_boern: 0, koordinat: null, opslag_aendret: true };
const POST = { id: 9, actor_navn: 'Testredaktør', created_at: '2026-01-02T09:00:00Z', operation: 'steder', summary: 'Sammenlagde teststeder', reverterer_id: null };
// Samme sæt som POST, i panelets form (`red_historik`). Posterne nævner det sted, panelet står på, så intet spørges.
const SAET = saet({ id: 9, handling: 'sted_sammenlaeg', poster: [{ type: 'place', id: 4, navn: 'Testrup Kirke' }],
  linjer: [linje({ slags: 'sted', felt: 'navn', foer: 'koret', efter: 'Testrup Kirke' })] });
const SAET_TEKST = 'Rettede sted, navn: koret → Testrup Kirke';
const TIDLIGERE = { ...POST, id: 8, operation: 'kortredaktoer', summary: 'Placerede teststed', created_at: '2026-01-01T09:00:00Z' };
const DETALJE = 'Detalje (vises ved begivenheden i Livsrejse og på kortet)';
const dialog = () => within(screen.getByRole('dialog'));
const detaljeFelt = () => dialog().getByLabelText<HTMLInputElement>(DETALJE);
const sammenlaeg = () => dialog().getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' });
const kvittering = () => within(screen.getByText('Flyttet: 3 fakta, 1 godser, 0 underordnede steder')
  .closest('[role="status"]')!.parentElement!);

function monterDialog(over: Partial<ComponentProps<typeof SammenlaegDialog>> = {}) {
  const korMedKvittering = vi.fn<ComponentProps<typeof SammenlaegDialog>['korMedKvittering']>()
    .mockResolvedValue({ ok: 'dryRun' });
  const vaelgSted = vi.fn();
  const onLuk = vi.fn();
  render(<SammenlaegDialog fraId="3" startMaalId="4" register={register()} laastIds={new Set()}
    korMedKvittering={korMedKvittering} vaelgSted={vaelgSted} onLuk={onLuk} {...over} />);
  return { korMedKvittering, vaelgSted, onLuk };
}

function monterSide() {
  const fortryd = vi.fn<() => Promise<FortrydUdfald>>().mockResolvedValue('ok');
  const side = (dryRun: boolean) => <StedPlacering role="redaktion" dryRun={dryRun} fortryd={fortryd} />;
  const { rerender } = render(side(false));
  return { fortryd, dryRun: () => rerender(side(true)) };
}

async function vaelgMaal(navn = 'Testrup Kirke', id = '4') {
  await userEvent.type(dialog().getByLabelText('Mål'), navn);
  await userEvent.click(dialog().getByRole('option', {
    name: (etiket) => etiket.startsWith(`${navn} · `) && etiket.endsWith(`#${id}`),
  }));
}

async function aabnFraListe() {
  await userEvent.click(await screen.findByText('koret i Testrup Kirke'));
  await userEvent.click(screen.getByRole('button', { name: 'Læg sammen…' }));
  await vaelgMaal();
}

const standardBrug = vi.mocked(hentStedBrug).getMockImplementation()!;

beforeEach(() => {
  vi.mocked(hentStedBrug).mockReset().mockImplementation(standardBrug);
  vi.mocked(hentNavneformer).mockReset().mockResolvedValue([]);
  vi.mocked(hentKortredaktoerListe).mockReset().mockResolvedValue({ steder: STEDER, godser: [] });
  vi.mocked(hentStedRegister).mockReset().mockResolvedValue(STEDER);
  vi.mocked(submitChange).mockReset().mockResolvedValue({
    noegle: 'n', dryRun: false, direkte: true, call: { fn: 'red_sammenlaeg_sted', args: {} }, result: SVAR,
  });
  let opslag = 0;
  rpc.mockReset().mockImplementation(async (fn: string, args: { p_id: number }) => ({
    data: fn === 'red_historik' ? { saet: args.p_id === 4 ? [SAET] : [], naeste_foer_id: null }
      : fn === 'hist_for_subjekt' && args.p_id === 4 ? (++opslag === 1 ? [TIDLIGERE] : [POST, TIDLIGERE]) : [],
    error: null,
  }));
});
afterEach(() => cleanup());

describe('Læg sammen-dialogen', () => {
  it('foreslår koret for det forvalgte mål og sender retning, detalje og importgenkendelse', async () => {
    const { korMedKvittering } = monterDialog();
    expect(screen.getByRole('dialog', { name: 'Læg ›koret i Testrup Kirke‹ sammen med …' })).toBeTruthy();
    expect(dialog().getByText('›koret i Testrup Kirke‹ (#3) forsvinder. Dets fakta, godser, underordnede steder og navneformer flyttes til ›Testrup Kirke‹ (#4).')).toBeTruthy();
    expect(detaljeFelt().value).toBe('koret');
    const opslag = dialog().getByRole<HTMLInputElement>('checkbox', { name: 'Importen må genkende det gamle navn som dette sted' });
    expect(opslag.checked).toBe(true);
    expect(dialog().getByText('Har redaktionen tidligere slået det fra, slås det ikke til igen her.')).toBeTruthy();
    await userEvent.click(sammenlaeg());
    expect(korMedKvittering).toHaveBeenLastCalledWith({
      art: 'sammenlaegSted', subjektType: 'place', subjektId: '3',
      payload: { fraId: '3', tilId: '4', detalje: 'koret', opslag: true },
    }, expect.objectContaining({ maalId: '4', maalNavn: 'Testrup Kirke', visMaal: false }));
    await userEvent.click(opslag);
    await userEvent.click(sammenlaeg());
    expect(korMedKvittering.mock.lastCall?.[0]).toMatchObject({ payload: { opslag: false } });
  });

  it('bytter både forhåndsvisning og det afsendte par og nulstiller detaljefeltet', async () => {
    const { korMedKvittering } = monterDialog();
    await userEvent.click(dialog().getByRole('button', { name: 'Byt om' }));
    expect(dialog().getByText(/›Testrup Kirke‹ \(#4\) forsvinder.*›koret i Testrup Kirke‹ \(#3\)/)).toBeTruthy();
    expect(detaljeFelt().value).toBe('');
    await userEvent.click(sammenlaeg());
    expect(korMedKvittering.mock.lastCall?.[0]).toEqual({
      art: 'sammenlaegSted', subjektType: 'place', subjektId: '4',
      payload: { fraId: '4', tilId: '3', detalje: null, opslag: true },
    });
  });

  it('venter med at sende til navneformerne for det ombyttede par er læst', async () => {
    const { korMedKvittering } = monterDialog({ startMaalId: null });
    await vaelgMaal();
    await dialog().findByText('Detalje efter sammenlægning (forventet): ›koret‹');
    let frigiv!: (former: Navneform[]) => void;
    vi.mocked(hentNavneformer).mockImplementationOnce(() => new Promise((resolve) => { frigiv = resolve; }));
    await userEvent.click(dialog().getByRole('button', { name: 'Byt om' }));

    expect(sammenlaeg().disabled).toBe(true);
    expect(dialog().getByRole('status').textContent).toBe('Henter navneformer…');
    await userEvent.click(sammenlaeg());
    expect(korMedKvittering).not.toHaveBeenCalled();

    await act(async () => { frigiv([]); });
    expect(sammenlaeg().disabled).toBe(false);
    expect(dialog().getByText('Detalje efter sammenlægning (forventet): ingen')).toBeTruthy();
  });

  it('spærrer sammenlægning ved læsefejl og åbner igen efter Prøv igen', async () => {
    vi.mocked(hentNavneformer).mockRejectedValueOnce(new Error('Testlæsning fejlede'));
    monterDialog();
    await dialog().findByText('Navneformerne kunne ikke læses til forhåndsvisningen.');
    expect(sammenlaeg().disabled).toBe(true);
    await userEvent.click(dialog().getByRole('button', { name: 'Prøv igen' }));
    await dialog().findByText('Detalje efter sammenlægning (forventet): ›koret‹');
    expect(sammenlaeg().disabled).toBe(false);
  });

  it('genberegner forslaget til Kapellet efter Byt om', async () => {
    monterDialog({ fraId: '4', startMaalId: '5' });
    // #4 har en forælder og #5 har ingen: dialogen vender selv, så #4 bliver mål.
    expect(dialog().getByText(/›Kapellet ved Testrup Kirke‹ \(#5\) forsvinder/)).toBeTruthy();
    expect(detaljeFelt().value).toBe('Kapellet');
    await userEvent.click(dialog().getByRole('button', { name: 'Byt om' }));
    expect(dialog().getByText(/›Testrup Kirke‹ \(#4\) forsvinder/)).toBeTruthy();
    expect(detaljeFelt().value).toBe('');
  });

  it.each([
    [{ lat: 55, lon: 10 }, {}, 'Placér ›Testrup Kirke‹ først; ellers går punktet tabt.'],
    [{ wikidata_qid: 'Q123' }, {}, '›koret i Testrup Kirke‹ har Wikidata-ID Q123, som ›Testrup Kirke‹ mangler. Byt om, hvis ›koret i Testrup Kirke‹ er det rigtige sted, eller fjern dets ID, hvis det er forkert.'],
    [{ wikidata_qid: 'Q123' }, { wikidata_qid: 'Q456' }, "De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt."],
  ] satisfies [Partial<KortSted>, Partial<KortSted>, string][])('spærrer ved beskyttet punkt eller Wikidata-ID (%#)', async (fra, til, tekst) => {
    const { korMedKvittering } = monterDialog({ register: register({ ...STEDER[1], ...fra }, { ...STEDER[2], ...til }) });
    // Dialogen vender selv det bedst udfyldte sted til mål; Byt om giver den afviste retning tilbage.
    await userEvent.click(dialog().getByRole('button', { name: 'Byt om' }));
    expect(dialog().getByText(tekst)).toBeTruthy();
    expect(sammenlaeg().disabled).toBe(true);
    await userEvent.click(sammenlaeg());
    expect(korMedKvittering).not.toHaveBeenCalled();
  });

  it('viser begge steders identitet, punkt og Brugt af i samme grid uden afkrydsning', async () => {
    monterDialog({
      register: register(
        { ...STEDER[1], lat: 55, lon: 10, wikidata_qid: 'Q123' },
        { ...STEDER[2], lat: 55.1, lon: 10, wikidata_qid: 'Q123' },
      ),
    });
    const fra = dialog().getByText('koret i Testrup Kirke · kirke · Testby · #3 · punkt ja · Q123');
    const til = dialog().getByText('Testrup Kirke · kirke · Testby · #4 · punkt ja · Q123');
    expect(fra.parentElement?.parentElement).toBe(til.parentElement?.parentElement);
    expect(fra.parentElement?.parentElement?.style.display).toBe('grid');
    for (const etiket of [fra, til]) {
      const kolonne = within(etiket.parentElement!);
      expect(kolonne.getByText('Brugt af')).toBeTruthy();
      expect(kolonne.queryByRole('checkbox')).toBeNull();
    }
    expect(await dialog().findByText('Testdåb')).toBeTruthy();
    expect(dialog().getByText('Testvielse')).toBeTruthy();
    expect(dialog().getByText(/11[,.]1 km.*Målets punkt beholdes/)).toBeTruthy();
  });

  it.each([
    ['fact {"id": 11}', true], ['fact_stedform 11', true], ['fact_stedform {"fact_id": 11}', true],
    ['place {"id": 11}', false],
  ] as const)('markerer kun kildens låste faktum ved %s', async (noegle, markeret) => {
    monterDialog({
      korMedKvittering: vi.fn().mockResolvedValue({
        ok: false, fejl: strukturFejl({ message: `PLACE_7B_LAAST: ${noegle} er skrevet af en import` }),
      }),
    });
    await userEvent.click(sammenlaeg());
    await dialog().findByRole('alert');
    expect(dialog().getByText('Testdåb').closest('li')?.querySelector('mark') != null).toBe(markeret);
    expect(dialog().getByText('Testvielse').closest('li')?.querySelector('mark')).toBeNull();
  });

  it('bevarer markeringen af det låste faktum, når detaljefeltet ændres', async () => {
    monterDialog({
      korMedKvittering: vi.fn().mockResolvedValue({
        ok: false, fejl: strukturFejl({ message: 'PLACE_7B_LAAST: fact {"id": 11} er skrevet af en import' }),
      }),
    });
    await userEvent.click(sammenlaeg());
    await dialog().findByRole('alert');
    await userEvent.type(detaljeFelt(), 'x');
    expect(dialog().queryByRole('alert')).toBeNull();
    expect(dialog().getByText('Testdåb').closest('li')?.querySelector('mark')).not.toBeNull();
  });

  it('viser en neutral titel i stedet for »Uden navn«, når registret mangler', () => {
    monterDialog({ register: new Map() });
    expect(screen.getByRole('dialog', { name: 'Læg sammen' })).toBeTruthy();
  });

  describe('foreslået retning', () => {
    it('vender selv parret, så stedet med punkt bliver mål, og forklarer det med én linje', async () => {
      const { korMedKvittering } = monterDialog({
        register: register({ ...STEDER[1], lat: 55, lon: 10 }), // #3 har punkt, #4 har ikke
      });
      expect(dialog().getByText('#3 er valgt som mål: har punkt')).toBeTruthy();
      expect(dialog().getByText(/›Testrup Kirke‹ \(#4\) forsvinder.*›koret i Testrup Kirke‹ \(#3\)/)).toBeTruthy();
      await dialog().findByText(/Detalje efter sammenlægning/);
      await userEvent.click(sammenlaeg());
      expect(korMedKvittering.mock.lastCall?.[0]).toMatchObject({ subjektId: '4', payload: { fraId: '4', tilId: '3' } });
    });

    it('lader Byt om vende tilbage uden at foreslå igen', async () => {
      monterDialog({ register: register({ ...STEDER[1], lat: 55, lon: 10 }) });
      await userEvent.click(dialog().getByRole('button', { name: 'Byt om' }));
      expect(dialog().queryByText(/er valgt som mål/)).toBeNull();
      expect(dialog().getByText(/›koret i Testrup Kirke‹ \(#3\) forsvinder/)).toBeTruthy();
    });

    it('vender efter forælder, når punkt og Wikidata-ID ikke adskiller, og navnet afgør aldrig', async () => {
      monterDialog({
        register: register({ ...STEDER[2], parent_id: null }), // #4 har ingen forælder, #3 har
      });
      expect(dialog().getByText('#3 er valgt som mål: har forælder')).toBeTruthy();
      expect(dialog().getByText(/›Testrup Kirke‹ \(#4\) forsvinder/)).toBeTruthy();
    });

    it('beholder redaktørens valg ved uafgjort, også når antallene er ens', async () => {
      monterDialog();
      await dialog().findByText(/Detalje efter sammenlægning/);
      expect(dialog().queryByText(/er valgt som mål/)).toBeNull();
      expect(dialog().getByText(/›koret i Testrup Kirke‹ \(#3\) forsvinder/)).toBeTruthy();
    });

    it('vender efter flest henvisninger i »Brugt af«, når resten er uafgjort', async () => {
      vi.mocked(hentStedBrug).mockImplementation(async (id: string) => ({
        sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
        fakta: [], godser: [], boern: [],
        antal: { fakta: id === '3' ? 5 : 1, godser: 0, boern: 0 }, afkortet: false,
      }));
      monterDialog();
      expect(await dialog().findByText('#3 er valgt som mål: har flest henvisninger i ›Brugt af‹')).toBeTruthy();
      expect(dialog().getByText(/›Testrup Kirke‹ \(#4\) forsvinder/)).toBeTruthy();
    });

    it('vender ikke efter henvisninger, når redaktøren er begyndt at skrive i detaljefeltet', async () => {
      let frigiv!: () => void;
      const port = new Promise<void>((resolve) => { frigiv = resolve; });
      vi.mocked(hentStedBrug).mockImplementation(async (id: string) => {
        await port;
        return {
          sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
          fakta: [], godser: [], boern: [],
          antal: { fakta: id === '3' ? 9 : 1, godser: 0, boern: 0 }, afkortet: false,
        };
      });
      monterDialog();
      await userEvent.type(detaljeFelt(), 'x');
      await act(async () => { frigiv(); });
      expect(dialog().queryByText(/er valgt som mål/)).toBeNull();
      expect(detaljeFelt().value).toBe('koretx');
      expect(dialog().getByText(/›koret i Testrup Kirke‹ \(#3\) forsvinder/)).toBeTruthy();
    });

    function gaatAntal() {
      let frigiv!: () => void;
      const port = new Promise<void>((resolve) => { frigiv = resolve; });
      vi.mocked(hentStedBrug).mockImplementation(async (id: string) => {
        await port;
        return {
          sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
          fakta: [], godser: [], boern: [],
          antal: { fakta: id === '3' ? 9 : 1, godser: 0, boern: 0 }, afkortet: false,
        };
      });
      return frigiv;
    }

    it('spærrer Læg sammen, mens antallene til retningsforslaget læses, og vender bagefter', async () => {
      const frigiv = gaatAntal();
      const { korMedKvittering } = monterDialog();
      expect(sammenlaeg().disabled).toBe(true);
      await userEvent.click(sammenlaeg());
      expect(korMedKvittering).not.toHaveBeenCalled();
      await act(async () => { frigiv(); });
      expect(await dialog().findByText('#3 er valgt som mål: har flest henvisninger i ›Brugt af‹')).toBeTruthy();
      await waitFor(() => expect(sammenlaeg().disabled).toBe(false));
    });

    it('vender ikke efter henvisninger, når redaktøren har rørt importgenkendelsen', async () => {
      const frigiv = gaatAntal();
      monterDialog();
      await userEvent.click(dialog().getByRole('checkbox', { name: /Importen må genkende/ }));
      await act(async () => { frigiv(); });
      expect(dialog().queryByText(/er valgt som mål/)).toBeNull();
      expect(dialog().getByText(/›koret i Testrup Kirke‹ \(#3\) forsvinder/)).toBeTruthy();
      await waitFor(() => expect(sammenlaeg().disabled).toBe(false));
    });

    it('ignorerer et sent antal, når målet er ryddet i mellemtiden', async () => {
      const frigiv = gaatAntal();
      monterDialog();
      await userEvent.click(dialog().getByRole('button', { name: 'Ryd valg' }));
      await act(async () => { frigiv(); });
      expect(dialog().queryByText(/forsvinder/)).toBeNull();
      expect(dialog().queryByText(/er valgt som mål/)).toBeNull();
    });

    it('foreslår også ved valg af mål i dialogen, og kilden bliver det åbnede sted ved nyt valg', async () => {
      monterDialog({
        startMaalId: null, register: register({ ...STEDER[1], lat: 55, lon: 10 }),
      });
      await vaelgMaal('Testrup Kirke', '4');
      expect(dialog().getByText('#3 er valgt som mål: har punkt')).toBeTruthy();
      // Kilden er stadig det sted, dialogen blev åbnet fra (#3), også efter den automatiske vending.
      await vaelgMaal('Kapellet ved Testrup Kirke', '5');
      expect(dialog().getByText(/›Kapellet ved Testrup Kirke‹ \(#5\) forsvinder.*›koret i Testrup Kirke‹ \(#3\)/)).toBeTruthy();
      expect(dialog().queryByText(/#4/)).toBeNull();
      await userEvent.click(dialog().getByRole('button', { name: 'Ryd valg' }));
      expect(dialog().queryByText(/er valgt som mål/)).toBeNull();
    });
  });

  it('udelukker kilden, land, region og relative typer fra målvalg', async () => {
    monterDialog({ startMaalId: null });
    await userEvent.type(dialog().getByLabelText('Mål'), 'Test');
    expect(dialog().getByRole('option', { name: /Testrup Kirke · kirke · Testby · #4/ })).toBeTruthy();
    expect(dialog().queryByRole('option', { name: /#(3|6|7|8)$/ })).toBeNull();
  });

  it.each(['6', '7', '8', '3'])('afviser det udelukkede forvalgte mål #%s', async (startMaalId) => {
    monterDialog({ startMaalId });
    expect(dialog().queryByRole('button', { name: 'Ryd valg' })).toBeNull();
    expect(sammenlaeg().disabled).toBe(true);
  });

  it.each(['3', '4'])('spærrer ved et låst sted #%s også efter Byt om', async (id) => {
    monterDialog({ laastIds: new Set([id]) });
    expect(dialog().getByText('Låst: ny import kan stadig fortrydes')).toBeTruthy();
    expect(sammenlaeg().disabled).toBe(true);
    await userEvent.click(dialog().getByRole('button', { name: 'Byt om' }));
    expect(sammenlaeg().disabled).toBe(true);
  });

  it('henviser relativ ordlyd til Flyt valgte til', async () => {
    monterDialog({ register: register({ ...STEDER[1], navn: 'Testrup Kirke s.st.' }) });
    expect(await dialog().findByText('Afklares med ›Flyt valgte til…‹')).toBeTruthy();
    expect(dialog().queryByRole('button', { name: 'Læg sammen' })).toBeNull();
  });

  it('spærrer Byt om ved relativ ordlyd på målet, men tillader oprindelig retning', async () => {
    monterDialog({ register: register({ ...STEDER[2], navn: 'Testby s.st.' }) });
    await dialog().findByText('Detalje efter sammenlægning (forventet): ingen');
    const byt = dialog().getByRole<HTMLButtonElement>('button', { name: 'Byt om' });
    expect(byt.disabled).toBe(true);
    expect(byt.title).toBe('Afklares med ›Flyt valgte til…‹');
    expect(sammenlaeg().disabled).toBe(false);
  });

  it('sender null som detalje for en navnløs kilde', async () => {
    const { korMedKvittering } = monterDialog({ register: register({ ...STEDER[1], navn: null }) });
    expect(detaljeFelt().disabled).toBe(true);
    await userEvent.click(sammenlaeg());
    expect(korMedKvittering.mock.lastCall?.[0]).toMatchObject({ payload: { detalje: null } });
  });

  it.each(['3', '4'])('forventer detaljen fra læst navneform på #%s og tilskriver den kun målet ved match dér', async (id) => {
    vi.mocked(hentNavneformer).mockImplementation(async (stedId) => stedId === id ? [form('kor')] : []);
    monterDialog();
    expect(await dialog().findByText(/\(forventet\): ›kor‹/)).toBeTruthy();
    expect(dialog().queryByText('Målet har allerede navneformen med detaljen ›kor‹ (forventet)') != null).toBe(id === '4');
  });

  it('viser også en matchende målform uden detalje som forventet', async () => {
    vi.mocked(hentNavneformer).mockImplementation(async (id) => id === '4' ? [form(null)] : []);
    monterDialog();
    expect(await dialog().findByText('Målet har allerede navneformen med detaljen ingen (forventet)')).toBeTruthy();
  });

  it('sender intet ved Enter i detaljefeltet', async () => {
    const { korMedKvittering } = monterDialog();
    await userEvent.click(detaljeFelt());
    await userEvent.keyboard('{Enter}');
    expect(korMedKvittering).not.toHaveBeenCalled();
  });

  it('læser det afsendte mål og sammenligner med forventningen fra klikket', async () => {
    vi.mocked(hentNavneformer).mockResolvedValue([form('Kor')]);
    const { korMedKvittering } = monterDialog();
    await dialog().findByText(/\(forventet\): ›Kor‹/);
    await userEvent.click(sammenlaeg());
    const [, afsendt] = korMedKvittering.mock.lastCall!;
    await userEvent.click(dialog().getByRole('button', { name: 'Byt om' }));
    vi.mocked(hentNavneformer).mockClear().mockResolvedValueOnce([form('kor')]);
    const linjer = await afsendt.efterLaes(SVAR);
    expect(afsendt.maalId).toBe('4');
    expect(hentNavneformer).toHaveBeenCalledExactlyOnceWith('4');
    expect(linjer).toContain('Resultatet afviger fra det forventede.');
  });
});

describe('Læg sammen gennem StedPlacering', () => {
  it('åbner med målet fra Ret navns dubletfejl', async () => {
    vi.mocked(submitChange).mockRejectedValueOnce({ message: 'PLACE_DUBLET: Dublet.', details: 'place_id=4' });
    monterSide();
    await userEvent.click(await screen.findByText('koret i Testrup Kirke'));
    await userEvent.click(screen.getByRole('button', { name: 'Ret navn…' }));
    await userEvent.type(dialog().getByLabelText('Navn'), ' Nord');
    await userEvent.click(dialog().getByRole('button', { name: 'Gem' }));
    await userEvent.click(await dialog().findByRole('button', { name: 'Læg sammen med det i stedet' }));
    expect(dialog().getByText(/›koret i Testrup Kirke‹ \(#3\) forsvinder.*›Testrup Kirke‹ \(#4\)/)).toBeTruthy();
    await dialog().findByText(/\(forventet\): ›koret‹/);
  });

  it('viser faktisk detalje og afvigelse, nulstiller filtrene og vælger målet', async () => {
    vi.mocked(hentNavneformer).mockImplementation(async (id) => id === '3' ? [form('kor')] : []);
    vi.mocked(hentKortredaktoerListe).mockResolvedValueOnce({ steder: STEDER, godser: [] })
      .mockResolvedValue({ steder: STEDER.filter(({ id }) => id !== '3'), godser: [] });
    vi.mocked(hentStedRegister).mockResolvedValueOnce(STEDER).mockResolvedValue(STEDER.filter(({ id }) => id !== '3'));
    monterSide();
    await userEvent.type(screen.getByLabelText('Søg på navn'), 'koret');
    await aabnFraListe();
    await dialog().findByText(/\(forventet\): ›kor‹/);
    vi.mocked(hentNavneformer).mockResolvedValue([form('Kor'), form(null, { id: '13', navneform: 'Testkapel', antal_fakta: 7 })]);
    await userEvent.click(sammenlaeg());
    expect(await screen.findByText('Flyttet: 3 fakta, 1 godser, 0 underordnede steder')).toBeTruthy();
    expect(kvittering().getByText('Koret i Testrup Kirke · ›Kor‹ · gælder 3 begivenheder', { normalizer: (s) => s.replace(/\s+/g, ' ') })).toBeTruthy();
    expect(kvittering().getByText('Testkapel · ingen · gælder 7 begivenheder')).toBeTruthy();
    expect(kvittering().getByText('Resultatet afviger fra det forventede.')).toBeTruthy();
    expect(kvittering().getByText('Importgenkendelse slået fra på eksisterende navneform')).toBeTruthy();
    expect(kvittering().queryByRole('button', { name: /Vis ›/ })).toBeNull();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByLabelText<HTMLInputElement>('Søg på navn').value).toBe('');
    expect(screen.getByRole('button', { name: 'Alle' }).getAttribute('aria-pressed')).toBe('true');
    const historik = screen.getByText('Historik', { selector: 'summary' }).parentElement!;
    expect(await within(historik).findByText(SAET_TEKST)).toBeTruthy();
  });

  it.each(['klik', 'Enter'])('bevarer kvitteringen ved automatisk målskift og rydder den ved %s på en række', async (handling) => {
    monterSide();
    await aabnFraListe();
    await userEvent.click(sammenlaeg());
    await screen.findByText('Flyttet: 3 fakta, 1 godser, 0 underordnede steder');
    expect(screen.getByRole('button', { name: 'Alle' }).getAttribute('aria-pressed')).toBe('true');
    expect(kvittering().getByText('Ændring i ›Testrup Kirke‹')).toBeTruthy();
    const raekke = screen.getByRole('button', { name: /^Testby sted/ });
    if (handling === 'klik') await userEvent.click(raekke);
    else {
      raekke.focus();
      await userEvent.keyboard('{Enter}');
    }
    expect(screen.queryByText('Ændring i ›Testrup Kirke‹')).toBeNull();
    expect(screen.queryByText('Flyttet: 3 fakta, 1 godser, 0 underordnede steder')).toBeNull();
  });

  it('oplyser om gennemført skrivning, når resultatlæsningen fejler', async () => {
    monterSide();
    await aabnFraListe();
    await dialog().findByText(/\(forventet\): ›koret‹/);
    vi.mocked(hentNavneformer).mockRejectedValue(new Error('Testlæsning fejlede'));
    await userEvent.click(sammenlaeg());
    expect(await screen.findByText('Skrivningen er gennemført, men resultatet kunne ikke vises.')).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('viser dry-run uden at læse resultatet eller lukke dialogen', async () => {
    const side = monterSide();
    side.dryRun();
    vi.mocked(submitChange).mockResolvedValueOnce({
      noegle: 'n', dryRun: true, direkte: true, call: { fn: 'red_sammenlaeg_sted', args: { p_fra: 3, p_til: 4, p_detalje: 'koret', p_opslag: true } },
    });
    await aabnFraListe();
    await dialog().findByText(/\(forventet\): ›koret‹/);
    vi.mocked(hentNavneformer).mockClear();
    await userEvent.click(sammenlaeg());
    expect(await dialog().findByText('Øvetilstand · dette ville blive sendt')).toBeTruthy();
    expect(dialog().getByText(/^Øvetilstand: ville .*Intet er gemt\.$/)).toBeTruthy();
    expect((dialog().getByText(/red_sammenlaeg_sted/).closest('details') as HTMLDetailsElement).open).toBe(false);
    expect(hentNavneformer).not.toHaveBeenCalled();
    await userEvent.click(dialog().getByRole('button', { name: 'Byt om' }));
    expect(dialog().queryByText(/red_sammenlaeg_sted/)).toBeNull();
  });

  it('binder Fortryd til post 9 og kræver et eksplicit force-klik efter konflikt', async () => {
    const { fortryd } = monterSide();
    fortryd.mockResolvedValueOnce('konflikt');
    await aabnFraListe();
    await userEvent.click(sammenlaeg());
    await screen.findByText('Flyttet: 3 fakta, 1 godser, 0 underordnede steder');
    await userEvent.click(kvittering().getByRole('button', { name: 'Fortryd' }));
    expect(fortryd).toHaveBeenNthCalledWith(1, expect.objectContaining({ id: 9 }), null, false);
    expect(kvittering().getByRole('button', { name: 'Annullér' })).toBeTruthy();
    await userEvent.click(kvittering().getByRole('button', { name: 'Fortryd alligevel' }));
    expect(fortryd).toHaveBeenNthCalledWith(2, expect.objectContaining({ id: 9 }), null, true);
    expect(await kvittering().findByText('Fortrudt.')).toBeTruthy();
    expect(kvittering().getByText('Ændring i ›Testrup Kirke‹')).toBeTruthy();
    expect(kvittering().getByText('Før fortrydelsen:')).toBeTruthy();
    expect(kvittering().queryByRole('button', { name: /Fortryd/ })).toBeNull();
  });

  it.each([false, true])('opdaterer kvitteringens Fortryd efter samme post fra Historik (dry-run: %s)', async (dryRun) => {
    const side = monterSide();
    await aabnFraListe();
    await userEvent.click(sammenlaeg());
    await screen.findByText('Flyttet: 3 fakta, 1 godser, 0 underordnede steder');
    if (dryRun) side.dryRun();
    const overskrift = screen.getByText('Historik', { selector: 'summary' });
    await userEvent.click(overskrift);
    const post = await within(overskrift.parentElement!).findByText(SAET_TEKST);
    await userEvent.click(within(post.parentElement!).getByRole('button', { name: 'Fortryd' }));
    expect(side.fortryd).toHaveBeenCalledWith(expect.objectContaining({ id: 9 }), { type: 'place', id: 4 }, false);
    if (dryRun) {
      expect(kvittering().getByRole('button', { name: 'Fortryd' })).toBeTruthy();
    } else {
      expect(await kvittering().findByText('Fortrudt.')).toBeTruthy();
      expect(kvittering().queryByText('Fortryd i ›Testrup Kirke‹s Historik')).toBeNull();
    }
  });

  it('bevarer Fortryd efter dry-run fra kvitteringen', async () => {
    const side = monterSide();
    await aabnFraListe();
    await userEvent.click(sammenlaeg());
    await screen.findByText('Flyttet: 3 fakta, 1 godser, 0 underordnede steder');
    side.dryRun();
    await userEvent.click(kvittering().getByRole('button', { name: 'Fortryd' }));
    expect(side.fortryd).toHaveBeenCalledWith(expect.objectContaining({ id: 9 }), null, false);
    expect(kvittering().getByRole('button', { name: 'Fortryd' })).toBeTruthy();
    expect(kvittering().queryByText('Fortrudt.')).toBeNull();
  });

  it('rydder den gamle knap ved en ny skrivning og spærrer Historik gennem efterlæsningen', async () => {
    const { fortryd } = monterSide();
    await aabnFraListe();
    await userEvent.click(sammenlaeg());
    await screen.findByText('Flyttet: 3 fakta, 1 godser, 0 underordnede steder');
    const gammelFortryd = kvittering().getByRole('button', { name: 'Fortryd' });
    const overskrift = screen.getByText('Historik', { selector: 'summary' });
    await userEvent.click(overskrift);
    const historikPost = await within(overskrift.parentElement!).findByText(SAET_TEKST);
    const historikFortryd = within(historikPost.parentElement!).getByRole('button', { name: 'Fortryd' });

    await userEvent.click(screen.getByRole('button', { name: 'Læg sammen…' }));
    await vaelgMaal('koret i Testrup Kirke', '3');
    await dialog().findByText(/\(forventet\): ingen/);
    let frigiv!: (former: Navneform[]) => void;
    vi.mocked(hentNavneformer).mockImplementationOnce(() => new Promise((resolve) => { frigiv = resolve; }));
    await userEvent.click(sammenlaeg());
    await waitFor(() => expect(frigiv).toBeTypeOf('function'));
    expect(gammelFortryd.isConnected).toBe(false);
    expect(historikFortryd.hasAttribute('disabled')).toBe(true);
    fireEvent.click(gammelFortryd);
    fireEvent.click(historikFortryd);
    expect(fortryd).not.toHaveBeenCalled();
    await act(async () => { frigiv([]); });
  });

  it('lader ikke kvitteringens knap starte Fortryd under en igangværende handling', async () => {
    const onFortryd = vi.fn();
    render(<Kvittering maalId="4" maalNavn="Testrup Kirke" visMaal={false} linjer={[]} travl
      fortrydPost={mapHistRow(POST)} onFortryd={onFortryd} onVisMaal={vi.fn()} />);
    const knap = screen.getByRole<HTMLButtonElement>('button', { name: 'Fortryd' });
    expect(knap.disabled).toBe(true);
    await userEvent.click(knap);
    expect(onFortryd).not.toHaveBeenCalled();
  });
});
