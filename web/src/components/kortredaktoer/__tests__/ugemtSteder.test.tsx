// @vitest-environment jsdom
// Opgave 7B (#552): kortredaktørens formularer melder ugemte ændringer, og skift mellem steder spørger. Opdigtede data med negative
// id'er; kun id'er, som skrivesvar og fejldetaljer kræver positive, er positive.
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { KortGods, KortSted, Navneform } from '../../../data/kortredaktoer';
import { UafklaretFejl } from '../../../data/handling';
import { ugemteFormularer } from '../../../data/ugemt';
import { UgemtDialog } from '../../UgemtDialog';
import { StedSide } from '../../../test/stedHarness';
import type { StedPlacering } from '../StedPlacering';

const mocks = vi.hoisted(() => ({ liste: vi.fn(), submit: vi.fn(), brug: vi.fn(), register: vi.fn(), former: vi.fn(), kort: vi.fn() }));
vi.mock('../../../data/kortredaktoer', async (orig) => ({
  ...(await orig<typeof import('../../../data/kortredaktoer')>()),
  hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: mocks.liste, hentStedBrug: mocks.brug, hentStedRegister: mocks.register, hentNavneformer: mocks.former,
  hentStedTyper: vi.fn(async () => [{ code: 'by', label: 'By' }, { code: 'kirke', label: 'Kirke' }]),
  hentFaktaDetaljer: vi.fn(async () => new Map()),
}));
vi.mock('../../../data/redaktionWrite', async (orig) => ({
  ...(await orig<typeof import('../../../data/redaktionWrite')>()), submitChange: mocks.submit,
}));
vi.mock('../../HistorikPanel', () => ({
  HistorikPanel: (p: { fortryd?: (s: unknown, valgt: unknown, force: boolean) => unknown }) => <button type="button" onClick={() => void p.fortryd?.({ id: -99 }, null, false)}>Fortryd i historik</button>,
}));
vi.mock('../PlaceringsKort', () => ({ PlaceringsKort: (p: unknown) => { mocks.kort(p); return null; } }));
vi.mock('../../../supabase', () => ({ supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

const sted = (id: string, navn: string, over: Partial<KortSted> = {}): KortSted => ({
  id, navn, type: 'by', parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null,
  wikidata_qid: null, fakta: 1, godser: 0, godssted_for: [], laast_7b: false, ...over,
});
const GODS: KortGods = { id: '-9', navn: 'Eksempelgård', slags: 'gård', sted_id: null, ejerforhold: 1, laast_7b: false };
const A = sted('-1', 'Eksempelby');
const B = sted('-2', 'Andet Eksempel');
const C = sted('-3', 'Eksempelrup', { lat: 55.12345678, lon: 10.87654321, koord_sikkerhed: 'omtrentlig' });
const form: Navneform = { id: '-19', navneform: 'Eksempelkirkens kor', detalje: 'kor', antal_fakta: 2, detalje_redaktion: false, opslag: true, oprindelse: 'import' };
const gemt = (result: unknown = null) => ({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true, result });
const oevelse = { dryRun: true, call: { fn: 'x', args: {} }, direkte: true };
const saetSteder = (steder: KortSted[], godser = [GODS]) => { mocks.liste.mockResolvedValue({ steder, godser }); mocks.register.mockResolvedValue(steder); };

const noegler = () => ugemteFormularer().map((f) => f.noegle);
const klik = (navn: string | RegExp) => fireEvent.click(screen.getByRole('button', { name: navn }));
const raekke = async (navn: string) => fireEvent.click(await screen.findByRole('button', { name: (n) => n.startsWith(navn) }));
const gemKnap = () => screen.getAllByRole<HTMLButtonElement>('button', { name: 'Gem' }).find((k) => !k.closest('li'))!;
const koord = () => screen.getByLabelText<HTMLInputElement>(/^Koordinat/);
const skriv = (el: HTMLElement, v: string) => fireEvent.change(el, { target: { value: v } });
const ugemt = () => screen.queryByRole('dialog', { name: 'Du har ugemte ændringer' });
const findUgemt = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
const iRo = () => act(async () => { await new Promise((r) => setTimeout(r, 30)); });
const vis = (over: Partial<Parameters<typeof StedPlacering>[0]> = {}) => {
  const el = (o: Partial<Parameters<typeof StedPlacering>[0]>) => <><StedSide role="redaktion" dryRun={false} fortryd={vi.fn(async () => 'ok' as const)} {...over} {...o} /><UgemtDialog /></>;
  const r = render(el({}));
  return { ...r, igen: (o: Partial<Parameters<typeof StedPlacering>[0]>) => r.rerender(el(o)) };
};
function udsat<T>() {
  let loes!: (v: T) => void; let afvis!: (e: Error) => void;
  const loefte = new Promise<T>((a, b) => { loes = a; afvis = b; });
  return { loefte, loes, afvis };
}

beforeEach(() => {
  vi.clearAllMocks();
  saetSteder([A, B, C]);
  mocks.former.mockReset().mockResolvedValue([form]);
  mocks.submit.mockReset().mockResolvedValue(gemt());
  mocks.brug.mockReset().mockImplementation(async (id: string) => ({
    sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
    fakta: [{ fact_id: `${id}1`, faktatype: 'Eksempeldåb', subjekt_type: 'family', subjekt_id: '-21', navn: null, levende: null, partnere: [], konklusion_status: null,
      dato_raw: null, date_min: null, date_max: null, kilder: [], narrativ: null }],
    godser: [], boern: [], antal: { fakta: 1, godser: 0, boern: 0 }, afkortet: false,
  }));
});
afterEach(async () => { await iRo(); cleanup(); expect(ugemteFormularer()).toEqual([]); });

const dialog = (navn: string | RegExp) => within(screen.getByRole('dialog', { name: navn }));
const vaelgI = (d: ReturnType<typeof dialog>, felt: string, navn: string) => {
  skriv(d.getByLabelText(felt), navn);
  fireEvent.click(d.getByRole('option', { name: (n) => n.startsWith(navn) }));
};

describe('punktet på kortet', () => {
  test('åbn → ingen; skriv → navnet; tilbage → ingen; øvelse og fejl → stadig; låst under gem; gemt → ingen', async () => {
    const { igen } = vis({ dryRun: true });
    await raekke('Eksempelby');
    expect(noegler()).toEqual([]);
    skriv(koord(), '55.1, 10.2');
    expect(ugemteFormularer()).toEqual([{ noegle: 'kort:placering:sted:-1', navn: 'Punkt: Eksempelby' }]);
    skriv(koord(), ' ');
    expect(noegler()).toEqual([]);
    fireEvent.click(screen.getByLabelText('omtrentlig')); // uden et punkt er der intet, sikkerheden kan gælde (M4)
    expect(noegler()).toEqual([]);
    fireEvent.click(screen.getByLabelText('præcis'));
    skriv(koord(), '55.1, 10.2');
    mocks.submit.mockResolvedValueOnce(oevelse);
    klik('Gem');
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    await iRo();
    expect(noegler()).toHaveLength(1);
    igen({ dryRun: false });
    mocks.submit.mockRejectedValueOnce(new Error('opdigtet fejl'));
    klik('Gem');
    await screen.findByText(/opdigtet fejl/i);
    expect(koord().value).toBe('55.1, 10.2');
    expect(noegler()).toHaveLength(1);
    const svar = udsat<unknown>();
    mocks.submit.mockReturnValueOnce(svar.loefte);
    klik('Gem');
    expect(koord().disabled).toBe(true);
    expect(screen.getByLabelText<HTMLInputElement>('omtrentlig').disabled).toBe(true);
    const hentning = udsat<unknown>();
    mocks.liste.mockReturnValueOnce(hentning.loefte);
    await act(async () => { svar.loes(gemt()); });
    expect(noegler()).toEqual([]); // straks efter det bekræftede gem, før listen er hentet igen
    await act(async () => { hentning.loes({ steder: [{ ...A, lat: 55.1, lon: 10.2, koord_sikkerhed: 'sikker' }, B, C], godser: [GODS] }); });
    await screen.findByTestId('kvittering-tekst');
    expect(noegler()).toEqual([]);
    expect(koord().value).toBe('55.100000, 10.200000');
  });

  test('skift til et andet sted eller gods spørger; filtre og søgning gør ikke og bevarer teksten', async () => {
    vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    klik('Alle');
    skriv(screen.getByLabelText('Søg på navn'), 'Andet');
    fireEvent.click(screen.getByLabelText(/Kun mistænkelige/));
    fireEvent.click(screen.getByLabelText(/Kun mistænkelige/));
    expect(ugemt()).toBeNull();
    expect(koord().value).toBe('55.1, 10.2');
    await raekke('Andet Eksempel');
    await findUgemt();
    klik('Bliv');
    expect(koord().value).toBe('55.1, 10.2');
    skriv(screen.getByLabelText('Søg på navn'), '');
    await raekke('Eksempelby'); // den valgte række selv: intet at forlade
    expect(ugemt()).toBeNull();
    expect(koord().value).toBe('55.1, 10.2');
    await raekke('Eksempelgård');
    await findUgemt();
    klik('Forlad uden at gemme');
    expect(koord().value).toBe('');
    expect(noegler()).toEqual([]);
  });

  test('en anden skrivning på stedet sletter ikke et ugemt punkt', async () => {
    vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    fireEvent.click(await screen.findByRole('button', { name: 'Ret' }));
    skriv(screen.getByLabelText(/^Detalje/), 'koret');
    expect(noegler()).toEqual(['kort:placering:sted:-1', 'kort:navneform:-1:-19']);
    saetSteder([{ ...A, lat: 54, lon: 9, koord_sikkerhed: 'sikker' }, B, C]); // punktet er ændret andetsteds
    fireEvent.click(within(screen.getByLabelText(/^Detalje/).closest('li')!).getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(noegler()).toEqual(['kort:placering:sted:-1']));
    expect(koord().value).toBe('55.1, 10.2');
    expect((await screen.findByText(/Ændret imens/)).textContent).toContain('54.000000, 9.000000');
    expect(gemKnap().disabled).toBe(true);
  });

  describe('punktet ændres imens', () => {
    const P = { ...C, koord_sikkerhed: 'sikker' as const };
    const aabn = async () => { saetSteder([A, B, P]); vis(); klik('Alle'); await raekke('Eksempelrup'); };
    const fortryd = async (til: Partial<KortSted>) => {
      saetSteder([A, B, { ...P, ...til }]);
      klik('Fortryd i historik');
      await iRo();
    };
    const omtrentlig = () => screen.getByLabelText<HTMLInputElement>('omtrentlig');

    test('»Fjern punkt« spørger altid først og siger, hvad der sker på kortet', async () => {
      await aabn();
      screen.getByRole('button', { name: 'Fjern punkt' }).focus(); // som et rigtigt klik; fireEvent flytter ikke fokus
      klik('Fjern punkt');
      const d = () => dialog('Fjern punktet fra Eksempelrup?');
      expect(d().getByText(/Stedet vises ikke længere på kortet for læserne/)).toBeTruthy();
      expect(d().getByText('Kan fortrydes under Historik.')).toBeTruthy();
      expect(d().queryByText(/ikke gemt/)).toBeNull();
      const annuller = d().getByRole('button', { name: 'Annullér' });
      expect(document.activeElement).toBe(annuller);
      fireEvent.click(annuller);
      expect(screen.queryByRole('dialog')).toBeNull();
      expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Fjern punkt' }));
      expect(mocks.submit).not.toHaveBeenCalled();
    });

    test('har det overordnede sted et punkt, siger »Fjern punkt«, at stedet vises dér', async () => {
      saetSteder([{ ...A, type: 'sogn', lat: 55, lon: 10, koord_sikkerhed: 'sikker' }, B, { ...P, parent_id: A.id }]);
      vis();
      klik('Alle');
      await raekke('Eksempelrup');
      klik('Fjern punkt');
      const d = dialog('Fjern punktet fra Eksempelrup?');
      expect(d.getByText(/Stedet vises derefter ved Eksempelby på kortet for læserne/)).toBeTruthy();
      expect(d.queryByText(/ikke længere på kortet/)).toBeNull();
      fireEvent.click(d.getByRole('button', { name: 'Annullér' }));
    });

    test('er stedet godssted for et gods, påstår »Fjern punkt« ikke, at stedet forsvinder fra kortet', async () => {
      saetSteder([A, B, { ...P, godssted_for: ['-50'] }]);
      vis();
      klik('Alle');
      await raekke('Eksempelrup');
      klik('Fjern punkt');
      const d = dialog('Fjern punktet fra Eksempelrup?');
      expect(d.getByText(/Stedet får ikke længere et eget punkt på kortet for læserne/)).toBeTruthy();
      expect(d.getByText(/Godser, der har stedet som godssted, kan stadig blive vist ved sognets eller herredets punkt, hvis et af dem har et/)).toBeTruthy();
      expect(d.queryByText(/Stedet vises ikke længere/)).toBeNull();
      fireEvent.click(d.getByRole('button', { name: 'Annullér' }));
    });

    test('er stedet godssted, men har et overordnet sted et punkt, nævnes forbeholdet ikke', async () => {
      saetSteder([{ ...A, type: 'sogn', lat: 55, lon: 10, koord_sikkerhed: 'sikker' }, B, { ...P, parent_id: A.id, godssted_for: ['-50'] }]);
      vis();
      klik('Alle');
      await raekke('Eksempelrup');
      klik('Fjern punkt');
      const d = dialog('Fjern punktet fra Eksempelrup?');
      expect(d.getByText(/Stedet vises derefter ved Eksempelby på kortet for læserne/)).toBeTruthy();
      expect(d.queryByText(/Godser, der har stedet som godssted/)).toBeNull();
      fireEvent.click(d.getByRole('button', { name: 'Annullér' }));
    });

    test('et medlem får ingen dialog ved »Fjern punkt«', async () => {
      saetSteder([A, B, P]);
      vis({ role: 'medlem' });
      klik('Alle');
      await raekke('Eksempelrup');
      klik('Fjern punkt');
      expect(screen.queryByRole('dialog')).toBeNull();
      await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
      await iRo();
    });

    test('»Fjern punkt« nævner den ugemte ændring i ét spørgsmål og rydder punkt og sikkerhed', async () => {
      await aabn();
      fireEvent.click(omtrentlig());
      klik('Fjern punkt');
      const d = () => dialog('Fjern punktet fra Eksempelrup?');
      expect(d().getByText(/Punkt: Eksempelrup: omtrentlig/)).toBeTruthy();
      fireEvent.click(d().getByRole('button', { name: 'Annullér' }));
      expect(mocks.submit).not.toHaveBeenCalled();
      for (const svar of [oevelse, null]) {
        if (svar) mocks.submit.mockResolvedValueOnce(svar); else mocks.submit.mockRejectedValueOnce(new Error('opdigtet fejl'));
        screen.getByRole('button', { name: 'Fjern punkt' }).focus();
        klik('Fjern punkt');
        await act(async () => { fireEvent.click(d().getByRole('button', { name: 'Fjern punktet' })); });
        await iRo();
        expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Fjern punkt' }));
        expect(noegler()).toEqual(['kort:placering:sted:-3']);
        expect(omtrentlig().checked).toBe(true);
      }
      klik('Fjern punkt');
      saetSteder([A, B, { ...P, lat: null, lon: null, koord_sikkerhed: null }]);
      fireEvent.click(d().getByRole('button', { name: 'Fjern punktet' }));
      await screen.findByTestId('kvittering-tekst');
      expect(screen.queryByRole('dialog')).toBeNull();
      expect(koord().value).toBe('');
      expect(omtrentlig().checked).toBe(false);
      expect(gemKnap().disabled).toBe(true);
      expect(noegler()).toEqual([]);
    });

    test('kun sikkerheden ændret og ny koordinat fra databasen: begge beholdes, og Gem er spærret til valget', async () => {
      await aabn();
      fireEvent.click(omtrentlig());
      await fortryd({ lat: 54.5, lon: 9.5 });
      expect(koord().value).toBe('55.123457, 10.876543');
      expect(omtrentlig().checked).toBe(true);
      expect(screen.getByText(/Ændret imens/).textContent).toContain('54.500000, 9.500000 (præcis)');
      expect(gemKnap().disabled).toBe(true);
      klik('Brug den nye');
      expect(koord().value).toBe('54.500000, 9.500000');
      expect(omtrentlig().checked).toBe(false);
      expect(noegler()).toEqual([]);
      fireEvent.click(omtrentlig());
      await fortryd({});
      klik('Behold min');
      klik('Gem');
      await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
      expect(mocks.submit.mock.calls[0][0]).toMatchObject({ lat: 54.5, lon: 9.5, sikkerhed: 'omtrentlig' });
      await iRo();
    });

    test('et nyt punkt bliver ikke tavst præcist, når det gemte omtrentlige punkt fortrydes', async () => {
      await aabn();
      await fortryd({ koord_sikkerhed: 'omtrentlig' });
      skriv(koord(), '55.1, 10.2');
      await fortryd({ lat: null, lon: null, koord_sikkerhed: null });
      expect(omtrentlig().checked).toBe(true);
      expect(screen.getByText(/Ændret imens/).textContent).toContain('intet punkt');
      expect(gemKnap().disabled).toBe(true);
      klik('Behold min');
      klik('Gem');
      await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
      expect(mocks.submit.mock.calls[0][0]).toMatchObject({ lat: 55.1, lon: 10.2, sikkerhed: 'omtrentlig' });
      await iRo();
    });

    test('»omtrentlig« valgt før punktet overlever en hentning uden ændring af stedet', async () => {
      saetSteder([A, B, { ...P, lat: null, lon: null, koord_sikkerhed: null }]);
      vis();
      await raekke('Eksempelrup');
      fireEvent.click(omtrentlig());
      await fortryd({ lat: null, lon: null, koord_sikkerhed: null });
      expect(omtrentlig().checked).toBe(true);
      expect(screen.queryByText(/Ændret imens/)).toBeNull();
    });

    test('kun sikkerheden ændret, og punktet fortrudt: det gamle punkt genskabes ikke uden et valg', async () => {
      await aabn();
      fireEvent.click(omtrentlig());
      await fortryd({ lat: null, lon: null, koord_sikkerhed: null });
      expect(gemKnap().disabled).toBe(true);
      klik('Brug den nye');
      expect(koord().value).toBe('');
      expect(gemKnap().disabled).toBe(true);
      expect(noegler()).toEqual([]);
    });

    test('et gemt punkt, der fortrydes andetsteds, før listen er hentet igen, bliver ikke stående (M1)', async () => {
      await aabn();
      skriv(koord(), '55.1, 10.2');
      mocks.liste.mockRejectedValueOnce(new Error('opdigtet hentefejl'));
      klik('Gem');
      await screen.findByText(/Listen kunne ikke hentes igen/);
      expect(koord().value).toBe('55.1, 10.2');
      saetSteder([A, B, P]); // databasen har igen det gamle punkt
      klik('Hent igen');
      await waitFor(() => expect(screen.queryByText(/Listen kunne ikke hentes igen/)).toBeNull());
      expect(koord().value).toBe('55.123457, 10.876543');
      expect(noegler()).toEqual([]);
    });

    test('samme koordinat skrevet anderledes er ikke en ændring og ikke en konflikt (M2)', async () => {
      await aabn();
      skriv(koord(), '55.1, 10.2');
      await fortryd({ lat: 55.1, lon: 10.2 });
      expect(screen.queryByText(/Ændret imens/)).toBeNull();
      expect(koord().value).toBe('55.100000, 10.200000');
      skriv(koord(), '55,1; 10,2');
      expect(noegler()).toEqual([]);
    });

    test('et tømt felt kan ikke genskabe det gamle punkt', async () => {
      await aabn();
      skriv(koord(), '');
      expect(gemKnap().disabled).toBe(true);
      await fortryd({ lat: 54.5, lon: 9.5 });
      klik('Behold min');
      expect(gemKnap().disabled).toBe(true);
      await fortryd({ lat: null, lon: null, koord_sikkerhed: null });
      expect(screen.queryByText(/Ændret imens/)).toBeNull();
      expect(gemKnap().disabled).toBe(true);
      expect(noegler()).toEqual([]);
    });

    test('samme felt ændret begge steder: Gem er spærret, til der er valgt, og en ny ændring kræver et nyt valg', async () => {
      await aabn();
      skriv(koord(), '55.1, 10.2');
      await fortryd({ lat: 54.5, lon: 9.5 });
      expect(koord().value).toBe('55.1, 10.2');
      expect(screen.getByText(/Ændret imens/).textContent).toContain('54.500000, 9.500000');
      expect(gemKnap().disabled).toBe(true);
      klik('Behold min');
      expect(screen.queryByText(/Ændret imens/)).toBeNull();
      expect(gemKnap().disabled).toBe(false);
      await fortryd({ lat: null, lon: null, koord_sikkerhed: null });
      expect(screen.getByText(/Ændret imens/).textContent).toContain('intet punkt');
      expect(gemKnap().disabled).toBe(true);
      klik('Brug den nye');
      expect(koord().value).toBe('');
      expect(gemKnap().disabled).toBe(true);
      expect(noegler()).toEqual([]);
      expect(screen.queryByText(/Ændret imens/)).toBeNull();
      expect(mocks.submit).not.toHaveBeenCalled();
    });
  });

  test('sættes teksten tilbage, sendes det gemte punkt uden afrunding', async () => {
    vis();
    klik('Alle');
    await raekke('Eksempelrup');
    const foer = koord().value;
    skriv(koord(), '55.1, 10.2');
    skriv(koord(), foer);
    expect(noegler()).toEqual([]);
    klik('Gem');
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    expect(mocks.submit.mock.calls[0][0]).toMatchObject({ lat: 55.12345678, lon: 10.87654321, sikkerhed: 'omtrentlig' });
    await iRo();
  });

  test('fejler genhentningen, kan intet skrives på de gamle data, før »Hent igen«', async () => {
    vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    mocks.liste.mockRejectedValueOnce(new Error('opdigtet hentefejl'));
    klik('Gem');
    await screen.findByText(/Listen kunne ikke hentes igen/);
    expect(noegler()).toEqual([]);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: '+ Nyt sted' }).disabled).toBe(true);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Gem' }).disabled).toBe(true);
    expect(koord().value).toBe('55.1, 10.2');
    // Fejler »Hent igen« også, er alt stadig låst, og der kan prøves igen (M6).
    mocks.liste.mockRejectedValueOnce(new Error('opdigtet hentefejl igen'));
    klik('Hent igen');
    await screen.findByText(/opdigtet hentefejl igen/);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Gem' }).disabled).toBe(true);
    saetSteder([{ ...A, lat: 55.1, lon: 10.2, koord_sikkerhed: 'sikker' }, B, C]);
    const hentninger = mocks.former.mock.calls.length;
    klik('Hent igen');
    await waitFor(() => expect(mocks.former.mock.calls.length).toBeGreaterThan(hentninger)); // M3: også navneformerne
    await waitFor(() => expect(screen.queryByText(/Listen kunne ikke hentes igen/)).toBeNull());
    expect(koord().value).toBe('55.100000, 10.200000');
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Gem' }).disabled).toBe(false);
  });

  test('et sent svar for ét sted rører ikke et andet', async () => {
    vis();
    await raekke('Eksempelgård');
    skriv(koord(), '55.1, 10.2');
    const svar = udsat<unknown>();
    mocks.submit.mockReturnValueOnce(svar.loefte);
    klik('Gem');
    await raekke('Andet Eksempel');
    await findUgemt();
    klik('Forlad uden at gemme');
    await act(async () => { svar.loes(gemt(77)); });
    await iRo();
    expect(screen.getAllByText('Andet Eksempel')).toHaveLength(2); // rækken og ruden
    expect(screen.getByText('Ændring i ›Eksempelgård‹')).toBeTruthy(); // kvitteringen siger, hvilken post den gælder
    skriv(koord(), '56.1, 11.2');
    expect(noegler()).toEqual(['kort:placering:sted:-2']);
  });

  test('»ændret af en anden« efter et stedskift nævner det sted, svaret gælder, og rører ikke det viste', async () => {
    vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    const svar = udsat<unknown>();
    mocks.submit.mockReturnValueOnce(svar.loefte);
    klik('Gem');
    await raekke('Andet Eksempel');
    await findUgemt();
    klik('Forlad uden at gemme');
    // En anden har flyttet det sted, der blev gemt på.
    saetSteder([{ ...A, lat: 54.5, lon: 9.5, koord_sikkerhed: 'sikker' }, B, C]);
    await act(async () => {
      svar.afvis(Object.assign(new Error('STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det'), { code: 'PT409' }));
    });
    expect(await screen.findByText('Eksempelby: Stedet er ændret af en anden, siden du åbnede det.')).toBeTruthy();
    expect(screen.getAllByText('Andet Eksempel')).toHaveLength(2); // rækken og ruden
    expect(screen.queryByText(/Ændret imens/)).toBeNull();
    expect(koord().value).toBe('');
  });

  test('gemmes der, mens der spørges om at skifte sted, skiftes der uden svar', async () => {
    vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    const svar = udsat<unknown>();
    mocks.submit.mockReturnValueOnce(svar.loefte);
    klik('Gem');
    await raekke('Andet Eksempel');
    await findUgemt();
    await act(async () => { svar.loes(gemt()); });
    await waitFor(() => expect(ugemt()).toBeNull());
    expect(screen.getAllByText('Andet Eksempel')).toHaveLength(2);
  });

  test('forsvinder stedet ved en genhentning, vises den ugemte tekst', async () => {
    vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    mocks.submit.mockRejectedValueOnce(new Error('opdigtet fejl'));
    saetSteder([B, C]);
    klik('Gem');
    expect(await screen.findByText(/55\.1, 10\.2/)).toBeTruthy();
    expect(screen.getByText(/ikke gemt/)).toBeTruthy();
    expect(noegler()).toEqual([]);
  });

  test('en anden rolle får ingen spørgsmål', async () => {
    vis({ role: 'medlem' });
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    expect(noegler()).toEqual([]);
    await raekke('Andet Eksempel');
    expect(ugemt()).toBeNull();
    expect(koord().value).toBe('');
  });
});

describe('navneform', () => {
  const felt = () => screen.queryByLabelText<HTMLInputElement>(/^Detalje/);
  const iForm = () => within(felt()!.closest('li')!);
  const aabn = async () => { vis(); await raekke('Eksempelby'); fireEvent.click(await screen.findByRole('button', { name: 'Ret' })); };

  test('skriv → ugemt; tilbage → ingen; Annullér kasserer; fejl → stadig; gemt → ingen, og »Ret« åbner med det gemte, selv om listen ikke hentes', async () => {
    await aabn();
    expect(noegler()).toEqual([]);
    skriv(felt()!, 'koret');
    expect(ugemteFormularer()).toEqual([{ noegle: 'kort:navneform:-1:-19', navn: 'Navneform: Eksempelkirkens kor' }]);
    skriv(felt()!, 'kor ');
    expect(noegler()).toEqual([]);
    skriv(felt()!, 'koret');
    fireEvent.click(iForm().getByRole('button', { name: 'Annullér' }));
    expect(ugemt()).toBeNull();
    expect(noegler()).toEqual([]);
    klik('Ret');
    skriv(felt()!, 'koret');
    mocks.submit.mockRejectedValueOnce(new Error('opdigtet fejl'));
    fireEvent.click(iForm().getByRole('button', { name: 'Gem' }));
    await screen.findByText(/opdigtet fejl/i);
    expect(noegler()).toHaveLength(1);
    mocks.former.mockRejectedValue(new Error('opdigtet hentefejl'));
    fireEvent.click(iForm().getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(felt()).toBeNull());
    await iRo();
    expect(noegler()).toEqual([]);
    klik('Ret');
    expect(felt()!.value).toBe('koret');
  });

  test('»Ret« åbner ikke med en gammel detalje, når navneformerne ikke er hentet igen efter en fortrydelse (M3)', async () => {
    vis();
    await raekke('Eksempelby');
    await screen.findByRole('button', { name: 'Ret' });
    mocks.former.mockRejectedValueOnce(new Error('opdigtet hentefejl')).mockResolvedValue([{ ...form, detalje: 'sidekor' }]);
    klik('Fortryd i historik');
    const hent = await screen.findByRole('button', { name: 'Hent navneformerne igen' });
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Ret' }).disabled).toBe(true);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Fjern' }).disabled).toBe(true);
    fireEvent.click(hent);
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Ret' }).disabled).toBe(false));
    klik('Ret');
    expect(felt()!.value).toBe('sidekor');
  });

  test('ændres navneformen imens, vises den tabte tekst', async () => {
    await aabn();
    skriv(felt()!, 'min tekst');
    mocks.former.mockResolvedValue([{ ...form, detalje: 'sidekor' }]);
    skriv(koord(), '55.1, 10.2');
    fireEvent.click(screen.getAllByRole('button', { name: 'Gem' }).find((k) => !k.closest('li'))!);
    expect(await screen.findByText(/min tekst/)).toBeTruthy();
    expect(felt()).toBeNull();
    expect(noegler()).toEqual([]);
  });

  test('skift af sted spørger', async () => {
    await aabn();
    skriv(felt()!, 'koret');
    await raekke('Andet Eksempel');
    await findUgemt();
    klik('Bliv');
    expect(felt()!.value).toBe('koret');
  });
});

describe('dialogerne', () => {
  type Sag = { form: string; titel: string | RegExp; noegle: string; navn: string; aabn: () => Promise<void>; aendr: () => void; gem: string; svar: unknown; laast: string | RegExp };
  const aabnHandling = async (navn: string) => { await raekke('Eksempelby'); await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: navn }).disabled).toBe(false)); klik(navn); };
  const SAGER: Sag[] = [
    { form: 'Nyt sted', titel: 'Nyt sted', noegle: 'kort:nyt-sted', navn: 'Nyt sted', gem: 'Gem', svar: { id: 42, ny: true }, laast: 'Navn',
      aabn: async () => { await screen.findByText('Eksempelby'); klik('+ Nyt sted'); }, aendr: () => skriv(dialog('Nyt sted').getByLabelText('Navn'), 'Nyt eksempel') },
    { form: 'Ret navn', titel: 'Ret navn', noegle: 'kort:ret-navn:-1', navn: 'Ret navn: Eksempelby', gem: 'Gem', svar: { id: -1 }, laast: 'Navn',
      aabn: () => aabnHandling('Ret navn…'), aendr: () => skriv(dialog('Ret navn').getByLabelText('Navn'), 'Eksempelby Nord') },
    { form: 'Flyt', titel: /^Flyt valgte/, noegle: 'kort:flyt:-1', navn: 'Flyt fra Eksempelby', gem: 'Flyt', svar: { flyttet: 1, navneform_id: null, slettet_relativt: [] }, laast: /^Navneform/,
      aabn: async () => { await raekke('Eksempelby'); fireEvent.click(await screen.findByRole('button', { name: /^Vælg alle viste/ })); klik('Flyt valgte til…'); },
      aendr: () => vaelgI(dialog(/^Flyt valgte/), 'Mål', 'Eksempelrup') },
    { form: 'Læg sammen', titel: /^Læg ›/, noegle: 'kort:sammenlaeg:-1', navn: 'Læg Eksempelby sammen', gem: 'Læg sammen', laast: /^Detalje/,
      svar: { flyttet_fakta: 1, flyttet_godser: 0, flyttet_boern: 0, koordinat: null, opslag_aendret: false },
      aabn: () => aabnHandling('Læg sammen…'), aendr: () => vaelgI(dialog(/^Læg ›/), 'Mål', 'Eksempelrup') },
  ];

  describe.each(SAGER)('$form', ({ titel, noegle, navn, aabn, aendr, gem, svar, laast }) => {
    test('åbn → ingen; ændr → ugemt; Escape og klik udenfor spørger; Annullér kasserer', async () => {
      vis();
      await aabn();
      expect(noegler()).toEqual([]);
      aendr();
      expect(ugemteFormularer()).toEqual([{ noegle, navn }]);
      for (const luk of [() => fireEvent.keyDown(document, { key: 'Escape' }), () => fireEvent.click(screen.getByRole('dialog', { name: titel }).parentElement!)]) {
        luk();
        await findUgemt();
        fireEvent.keyDown(document, { key: 'Escape' }); // kun spørgsmålet: »Bliv«
        expect(ugemt()).toBeNull();
        expect(screen.getByRole('dialog', { name: titel })).toBeTruthy();
        expect(noegler()).toEqual([noegle]);
      }
      fireEvent.keyDown(document, { key: 'Escape' });
      await findUgemt();
      klik('Forlad uden at gemme');
      expect(screen.queryByRole('dialog')).toBeNull();
      await aabn();
      expect(noegler()).toEqual([]);
      aendr();
      fireEvent.click(dialog(titel).getByRole('button', { name: 'Annullér' }));
      expect(screen.queryByRole('dialog')).toBeNull();
      expect(noegler()).toEqual([]);
    });

    test('en urørt dialog lukker med Escape uden spørgsmål', async () => {
      vis();
      await aabn();
      fireEvent.keyDown(document, { key: 'Escape' });
      expect(screen.queryByRole('dialog')).toBeNull();
    });

    test('øvelse og fejl → stadig ugemt; låst under gem; gemt → lukket og intet ugemt', async () => {
      const { igen } = vis({ dryRun: true });
      await aabn();
      aendr();
      const knap = () => dialog(titel).getByRole<HTMLButtonElement>('button', { name: gem });
      await waitFor(() => expect(knap().disabled).toBe(false));
      mocks.submit.mockResolvedValueOnce(oevelse);
      fireEvent.click(knap());
      await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
      await waitFor(() => expect(knap().disabled).toBe(false));
      expect(noegler()).toEqual([noegle]);
      igen({ dryRun: false });
      mocks.submit.mockRejectedValueOnce(new Error('opdigtet fejl'));
      fireEvent.click(knap());
      await dialog(titel).findByText(/opdigtet fejl/i);
      expect(noegler()).toEqual([noegle]);
      const venter = udsat<unknown>();
      mocks.submit.mockReturnValueOnce(venter.loefte);
      fireEvent.click(knap());
      await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(3));
      expect(dialog(titel).getByLabelText(laast).matches(':disabled')).toBe(true);
      fireEvent.keyDown(document, { key: 'Escape' });
      expect(ugemt()).toBeNull();
      expect(noegler()).toEqual([noegle]);
      await act(async () => { venter.loes(gemt(svar)); });
      await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
      await iRo();
      expect(noegler()).toEqual([]);
    });
  });

  test('et nyt sted spørger, før et ugemt punkt på det viste sted kasseres; »Bliv« siger stadig, at stedet er oprettet', async () => {
    vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    klik('+ Nyt sted');
    skriv(dialog('Nyt sted').getByLabelText('Navn'), 'Nyt eksempel');
    mocks.submit.mockResolvedValueOnce(gemt({ id: 42, ny: true }));
    fireEvent.click(dialog('Nyt sted').getByRole('button', { name: 'Gem' }));
    const d = await findUgemt();
    expect(d.textContent).toContain('Punkt: Eksempelby');
    expect(d.textContent).not.toContain('Nyt sted');
    expect(screen.queryByRole('dialog', { name: 'Nyt sted' })).toBeNull();
    klik('Bliv');
    expect(koord().value).toBe('55.1, 10.2');
    expect(screen.getByText('Nyt sted: Gemt.')).toBeTruthy();
  });

  test('»Vis målet« i kvitteringen spørger, når der er ugemt tekst', async () => {
    vis();
    await SAGER[2].aabn();
    SAGER[2].aendr();
    mocks.submit.mockResolvedValueOnce(gemt(SAGER[2].svar));
    const knap = () => dialog(/^Flyt valgte/).getByRole<HTMLButtonElement>('button', { name: 'Flyt' });
    await waitFor(() => expect(knap().disabled).toBe(false));
    fireEvent.click(knap());
    const visMaal = await screen.findByRole('button', { name: 'Vis ›Eksempelrup‹' });
    skriv(koord(), '55.1, 10.2');
    fireEvent.click(visMaal);
    await findUgemt();
    klik('Bliv');
    expect(koord().value).toBe('55.1, 10.2');
  });

  test('»Læg sammen med det i stedet« spørger kun én gang, før det rettede navn kasseres', async () => {
    saetSteder([A, { ...B, id: '4' }, C]);
    vis();
    await SAGER[1].aabn();
    SAGER[1].aendr();
    mocks.submit.mockRejectedValueOnce({ message: 'PLACE_DUBLET: Dublet.', details: 'place_id=4' });
    fireEvent.click(dialog('Ret navn').getByRole('button', { name: 'Gem' }));
    const i = await screen.findByRole('button', { name: 'Læg sammen med det i stedet' });
    fireEvent.click(i);
    await findUgemt();
    klik('Bliv');
    expect(dialog('Ret navn').getByLabelText<HTMLInputElement>('Navn').value).toBe('Eksempelby Nord');
    fireEvent.click(screen.getByRole('button', { name: 'Læg sammen med det i stedet' }));
    await findUgemt();
    klik('Forlad uden at gemme');
    expect(ugemt()).toBeNull();
    expect(screen.queryByRole('dialog', { name: 'Ret navn' })).toBeNull();
    expect(screen.getByRole('dialog', { name: /^Læg ›/ })).toBeTruthy();
    expect(noegler()).toEqual([]); // det forvalgte mål er startværdien
  });

  test('en sammenlægning nævner den tekst, der forsvinder med stedet, og spørger ikke igen', async () => {
    vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    await SAGER[3].aabn();
    SAGER[3].aendr();
    const d = dialog(/^Læg ›/);
    expect(d.getByText(/55\.1, 10\.2/)).toBeTruthy();
    const knap = d.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' });
    await waitFor(() => expect(knap.disabled).toBe(false));
    mocks.submit.mockResolvedValueOnce(gemt(SAGER[3].svar));
    saetSteder([B, C]);
    fireEvent.click(knap);
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    await iRo();
    expect(ugemt()).toBeNull();
    expect(screen.queryByText(/ikke gemt/)).toBeNull();
    expect(koord().value).toBe('55.123457, 10.876543');
  });

  test('en rettet detalje kasseres ikke uden spørgsmål, når parret skiftes', async () => {
    vis();
    await SAGER[3].aabn();
    SAGER[3].aendr();
    const detalje = () => dialog(/^Læg ›/).getByLabelText<HTMLInputElement>(/^Detalje/);
    skriv(detalje(), 'min detalje');
    fireEvent.click(dialog(/^Læg ›/).getByRole('button', { name: 'Byt om' }));
    await findUgemt();
    klik('Bliv');
    expect(detalje().value).toBe('min detalje');
    fireEvent.click(dialog(/^Læg ›/).getByRole('button', { name: 'Byt om' }));
    await findUgemt();
    klik('Forlad uden at gemme');
    expect(dialog(/^Læg ›/).getByText(/›Eksempelrup‹ \(#-3\) forsvinder/)).toBeTruthy();
    expect(noegler()).toEqual(['kort:sammenlaeg:-1']); // målet er stadig valgt
  });

  test('Flyt: tømmes navneformen midlertidigt, kommer detaljen igen', async () => {
    vis();
    await SAGER[2].aabn();
    const d = dialog(/^Flyt valgte/);
    skriv(d.getByLabelText(/^Detalje/), 'min detalje');
    skriv(d.getByLabelText(/^Navneform/), '');
    expect(d.getByLabelText<HTMLInputElement>(/^Detalje/).value).toBe('');
    skriv(d.getByLabelText(/^Navneform/), 'Eksempelby');
    expect(d.getByLabelText<HTMLInputElement>(/^Detalje/).value).toBe('min detalje');
  });

  test('Flyt fra en relativ henvisning nævner den tekst, der kan forsvinde med stedet, og kasserer den kun, hvis stedet slettes', async () => {
    const R = sted('-5', 'Eksempelby s.st.', { type: 'relativ_henvisning' });
    saetSteder([R, B, C]);
    vis();
    await raekke('Eksempelby s.st.');
    skriv(koord(), '55.1, 10.2');
    fireEvent.click(await screen.findByRole('button', { name: /^Vælg alle viste/ }));
    klik('Flyt valgte til…');
    const d = dialog(/^Flyt valgte/);
    expect(d.getByText(/55\.1, 10\.2/)).toBeTruthy();
    vaelgI(d, 'Mål', 'Eksempelrup');
    await waitFor(() => expect(d.getByRole<HTMLButtonElement>('button', { name: 'Flyt' }).disabled).toBe(false));
    mocks.submit.mockResolvedValueOnce(gemt({ flyttet: 1, navneform_id: null, slettet_relativt: [5] }));
    saetSteder([B, C]);
    fireEvent.click(d.getByRole('button', { name: 'Flyt' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    await iRo();
    expect(ugemt()).toBeNull();
    expect(noegler()).toEqual([]);
    expect(koord().value).toBe('55.123457, 10.876543');
  });
});

const ingenBrug = async (id: string) => ({
  sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
  fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false,
});

// #843: et uvist udfald (svaret gik tabt) og en liste, der ikke kan hentes igen, må hverken låse en dialog eller gemme den til senere.
describe('dialoger efter et uvist udfald', () => {
  const vaelgIDialog = async (titel: RegExp, soeg: string) => {
    skriv(dialog(titel).getByLabelText('Mål'), soeg);
    fireEvent.click(dialog(titel).getByRole('option', { name: new RegExp(`^${soeg}`) }));
  };
  const klarKnap = async (titel: RegExp, navn: string) => {
    await waitFor(() => expect(dialog(titel).getByRole<HTMLButtonElement>('button', { name: navn }).disabled).toBe(false));
    return dialog(titel).getByRole<HTMLButtonElement>('button', { name: navn });
  };
  const aabnFlyt = async () => {
    await raekke('Eksempelby');
    fireEvent.click(await screen.findByRole('checkbox', { name: /^Vælg Eksempeldåb/ }));
    klik('Flyt valgte til…');
    await vaelgIDialog(FLYT, 'Andet Eksempel');
  };
  const aabnSammen = async () => {
    await raekke('Eksempelby');
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
    klik('Læg sammen…');
    await vaelgIDialog(SAMMEN, 'Andet Eksempel');
  };
  const FLYT = /^Flyt valgte til/;
  const SAMMEN = /^Læg ›/;
  const uvist = () => mocks.submit.mockRejectedValue(new UafklaretFejl('Vi ved ikke, om det er gemt.'));

  describe.each([
    ['»Flyt«', aabnFlyt, FLYT, 'Flyt'],
    ['»Læg sammen«', aabnSammen, SAMMEN, 'Læg sammen'],
  ])('%s, når stedlisten ikke kan hentes igen', (_navn, aabn, titel, knap) => {
    const strandet = async () => {
      vis();
      await aabn();
      uvist();
      const send = await klarKnap(titel, knap);
      mocks.liste.mockRejectedValue(new Error('Eksempelfejl'));
      fireEvent.click(send);
      await dialog(titel).findByText(/Listen over steder kunne ikke hentes igen/);
      expect(dialog(titel).getByRole<HTMLButtonElement>('button', { name: knap }).disabled).toBe(true);
    };

    test('»Annullér« lukker', async () => {
      await strandet();
      const annuller = dialog(titel).getByRole<HTMLButtonElement>('button', { name: 'Annullér' });
      expect(annuller.matches(':disabled')).toBe(false);
      fireEvent.click(annuller);
      expect(screen.queryByRole('dialog', { name: titel })).toBeNull();
    });

    test('Escape spørger som ellers og lukker', async () => {
      await strandet();
      fireEvent.keyDown(document.activeElement ?? document.body, { key: 'Escape' });
      fireEvent.click(within(await findUgemt()).getByRole('button', { name: /^Forlad/ }));
      await waitFor(() => expect(screen.queryByRole('dialog', { name: titel })).toBeNull());
    });

    test('»Hent igen« i dialogen låser op og bevarer det valgte mål', async () => {
      await strandet();
      saetSteder([A, B, C]);
      const hentIgen = dialog(titel).getByRole('button', { name: 'Hent igen' });
      hentIgen.focus(); // fireEvent.click flytter ikke selv fokus
      fireEvent.click(hentIgen);
      await klarKnap(titel, knap);
      expect(dialog(titel).queryByText(/Listen over steder kunne ikke hentes igen/)).toBeNull();
      expect(screen.getByRole('dialog', { name: titel }).contains(document.activeElement)).toBe(true); // fokus bliver i dialogen
      fireEvent.click(dialog(titel).getByRole('button', { name: 'Annullér' }));
    });

    test('mens der skrives, kan dialogen stadig ikke lukkes', async () => {
      vis();
      await aabn();
      const svar = udsat<unknown>();
      mocks.submit.mockReturnValue(svar.loefte);
      fireEvent.click(await klarKnap(titel, knap));
      await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
      expect(dialog(titel).getByRole('button', { name: 'Annullér' }).matches(':disabled')).toBe(true);
      fireEvent.keyDown(document.activeElement ?? document.body, { key: 'Escape' });
      expect(ugemt()).toBeNull();
      expect(screen.getByRole('dialog', { name: titel })).toBeTruthy();
      await act(async () => { svar.afvis(new Error('Eksempelfejl')); });
      fireEvent.click(await klarKnap(titel, 'Annullér'));
    });
  });

  test.each([
    ['med det samme', false],
    ['først ved »Hent igen«', true],
  ])('forsvandt stedet ved sammenlægningen, og ses det %s, åbner »Læg sammen« ikke på det næste sted', async (_navn, senere) => {
    vis();
    await aabnSammen();
    uvist();
    const send = await klarKnap(SAMMEN, 'Læg sammen');
    if (senere) mocks.liste.mockRejectedValue(new Error('Eksempelfejl')); else saetSteder([B, C]);
    fireEvent.click(send);
    if (senere) {
      await dialog(SAMMEN).findByText(/Listen over steder kunne ikke hentes igen/);
      saetSteder([B, C]);
      fireEvent.click(dialog(SAMMEN).getByRole('button', { name: 'Hent igen' }));
    }
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(screen.getByText(/Vi ved ikke, om dette er gemt/)).toBeTruthy();
    expect(screen.queryByText(/så dette er ikke gemt/)).toBeNull();
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: '+ Nyt sted' }).disabled).toBe(false));
    await raekke('Andet Eksempel');
    await iRo();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('slår flytningen først igennem før »Hent igen«, kaldes den ikke »ikke gemt«', async () => {
    vis();
    await aabnFlyt();
    uvist();
    const send = await klarKnap(FLYT, 'Flyt');
    mocks.liste.mockRejectedValue(new Error('Eksempelfejl'));
    fireEvent.click(send);
    await dialog(FLYT).findByText(/Listen over steder kunne ikke hentes igen/);
    await waitFor(() => expect(dialog(FLYT).getByRole('button', { name: 'Annullér' }).matches(':disabled')).toBe(false));
    mocks.brug.mockImplementation(ingenBrug);
    saetSteder([A, B, C]);
    fireEvent.click(dialog(FLYT).getByRole('button', { name: 'Hent igen' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(await screen.findByText(/Vi ved ikke, om dette er gemt/)).toBeTruthy();
    expect(screen.queryByText(/så dette er ikke gemt/)).toBeNull();
  });

  test('når listen er hentet, kaldes en senere, afvist ændring igen »ikke gemt«', async () => {
    vis();
    await aabnSammen();
    uvist();
    const send = await klarKnap(SAMMEN, 'Læg sammen');
    mocks.liste.mockRejectedValue(new Error('Eksempelfejl'));
    fireEvent.click(send);
    await dialog(SAMMEN).findByText(/Listen over steder kunne ikke hentes igen/);
    saetSteder([A, B, C]);
    fireEvent.click(dialog(SAMMEN).getByRole('button', { name: 'Hent igen' }));
    await klarKnap(SAMMEN, 'Læg sammen');
    fireEvent.click(dialog(SAMMEN).getByRole('button', { name: 'Annullér' }));
    mocks.submit.mockRejectedValue(new Error('Eksempelfejl'));
    saetSteder([B, C]);
    skriv(koord(), '55.1, 10.2');
    fireEvent.click(gemKnap());
    expect(await screen.findByText(/så dette er ikke gemt/)).toBeTruthy();
    expect(screen.queryByText(/Vi ved ikke, om dette er gemt/)).toBeNull();
  });

  // Listen og registret hentes hver for sig, så begge kan svare først.
  describe.each([['listen', 'register'], ['registret', 'liste']] as const)('%s svarer først', (_foerst, sidst) => {
    const KAPEL = sted('-4', 'Eksempelkapellet i Andet Eksempel');
    const hentSenere = (steder: KortSted[]) => {
      saetSteder(steder);
      const sen = udsat<unknown>();
      mocks[sidst].mockReturnValueOnce(sen.loefte);
      return () => act(async () => { sen.loes(sidst === 'liste' ? { steder, godser: [GODS] } : steder); });
    };
    const aabnKapel = async () => {
      saetSteder([A, B, C, KAPEL]);
      vis();
      await raekke('Eksempelkapellet');
      await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
      klik('Læg sammen…');
      await vaelgIDialog(SAMMEN, 'Andet Eksempel');
      return klarKnap(SAMMEN, 'Læg sammen');
    };

    test('en gemt sammenlægning kaldes ikke »ikke gemt«', async () => {
      const send = await aabnKapel();
      mocks.submit.mockResolvedValueOnce(gemt({ flyttet_fakta: 1, flyttet_godser: 0, flyttet_boern: 0, koordinat: null, opslag_aendret: false }));
      const slip = hentSenere([A, B, C]);
      fireEvent.click(send);
      await iRo();
      expect(noegler()).toEqual([]); // et klik på et andet sted imens må ikke spørge til det, der er gemt
      await slip();
      await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
      expect(screen.queryByText(/ikke gemt|Vi ved ikke/)).toBeNull();
    });

    test('forsvinder stedet ved en uvis sammenlægning, nævner beskeden dets navn', async () => {
      const send = await aabnKapel();
      uvist();
      const slip = hentSenere([A, B, C]);
      fireEvent.click(send);
      await iRo();
      await slip();
      expect(await screen.findByText(/^Læg Eksempelkapellet i Andet Eksempel sammen: /)).toBeTruthy();
      expect(screen.queryByText(/Uden navn/)).toBeNull();
    });

    test('forsvinder stedet ved en uvis navnerettelse, vises det skrevne navn', async () => {
      vis();
      await raekke('Eksempelby');
      await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Ret navn…' }).disabled).toBe(false));
      klik('Ret navn…');
      skriv(dialog('Ret navn').getByLabelText('Navn'), 'Eksempelby Nord');
      uvist();
      const slip = hentSenere([B, C]);
      fireEvent.click(dialog('Ret navn').getByRole('button', { name: 'Gem' }));
      await iRo();
      await slip();
      expect(await screen.findByText(/Ret navn: Eksempelby: Eksempelby Nord/)).toBeTruthy();
      expect(screen.getByText(/Vi ved ikke, om dette er gemt/)).toBeTruthy();
      await raekke('Andet Eksempel');
      await iRo();
      expect(screen.queryByRole('dialog')).toBeNull();
    });
  });
});

describe('afkrydsede begivenheder', () => {
  const kryds = () => screen.findByRole<HTMLInputElement>('checkbox', { name: /^Vælg Eksempeldåb/ });
  const vaelg = async () => { await raekke('Eksempelby'); fireEvent.click(await kryds()); };
  const begge: [string, () => Promise<void> | void][] = [
    ['»Fortryd« i stedets historik', () => klik('Fortryd i historik')],
    ['et gemt punkt', () => { skriv(koord(), '55.1, 10.2'); fireEvent.click(gemKnap()); }],
  ];

  test.each(begge)('%s lader dem stå, når de stadig hører til stedet', async (_navn, handling) => {
    vis();
    await vaelg();
    const foer = mocks.liste.mock.calls.length;
    await handling();
    await waitFor(() => expect(mocks.liste.mock.calls.length).toBe(foer + 1));
    await iRo();
    expect((await kryds()).checked).toBe(true);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Flyt valgte til…' }).disabled).toBe(false);
    expect(screen.queryByText(/begivenhed.*taget ud af valget/)).toBeNull();
  });

  test.each(begge)('%s siger til, når en af dem ikke længere hører til stedet', async (_navn, handling) => {
    vis();
    await vaelg();
    mocks.brug.mockImplementation(ingenBrug);
    await handling();
    expect(await screen.findByText('1 valgt begivenhed står ikke længere på stedet og er taget ud af valget.')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Flyt valgte til…' })).toBeNull();
  });

  test('de bliver stående, når et andet sted lægges ind i det viste', async () => {
    vis();
    await vaelg();
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
    klik('Læg sammen…');
    const d = dialog(/^Læg ›/);
    skriv(d.getByLabelText('Mål'), 'Andet Eksempel');
    fireEvent.click(d.getByRole('option', { name: /^Andet Eksempel/ }));
    fireEvent.click(d.getByRole('button', { name: 'Byt om' }));
    await waitFor(() => expect(d.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' }).disabled).toBe(false));
    mocks.submit.mockResolvedValueOnce(gemt({ flyttet_fakta: 1, flyttet_godser: 0, flyttet_boern: 0, koordinat: null, opslag_aendret: false }));
    saetSteder([A, C]);
    fireEvent.click(d.getByRole('button', { name: 'Læg sammen' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    await iRo();
    expect((await kryds()).checked).toBe(true);
  });

  test('går de tabt under »Ret navn«, siges det stadig, når dialogen er lukket', async () => {
    vis();
    await vaelg();
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Ret navn…' }).disabled).toBe(false));
    klik('Ret navn…');
    skriv(dialog('Ret navn').getByLabelText('Navn'), 'Eksempelby Nord');
    mocks.brug.mockImplementation(ingenBrug);
    fireEvent.click(dialog('Ret navn').getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(await screen.findByText(/1 valgt begivenhed står ikke længere på stedet/)).toBeTruthy();
    await raekke('Andet Eksempel');
    expect(screen.queryByText(/1 valgt begivenhed står ikke længere på stedet/)).toBeNull();
  });

  test('en egen flytning melder ikke, at begivenheden er taget ud af valget', async () => {
    vis();
    await vaelg();
    klik('Flyt valgte til…');
    const d = dialog(/^Flyt valgte til/);
    skriv(d.getByLabelText('Mål'), 'Andet Eksempel');
    fireEvent.click(d.getByRole('option', { name: /^Andet Eksempel/ }));
    await waitFor(() => expect(d.getByRole<HTMLButtonElement>('button', { name: 'Flyt' }).disabled).toBe(false));
    mocks.submit.mockResolvedValueOnce(gemt({ flyttet: 1, navneform_id: null, slettet_relativt: [] }));
    mocks.brug.mockImplementation(ingenBrug);
    fireEvent.click(d.getByRole('button', { name: 'Flyt' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    await iRo();
    expect(screen.queryByText(/står ikke længere på stedet/)).toBeNull();
  });

  test('fjerner »Fortryd« selve stedet, forklares kun det', async () => {
    vis();
    await vaelg();
    mocks.brug.mockRejectedValue(new Error('Eksempelfejl'));
    saetSteder([B, C]);
    klik('Fortryd i historik');
    expect(await screen.findByText(/oprettelsen er fortrudt/)).toBeTruthy();
    expect(screen.queryByText(/Brugt af« kunne ikke hentes/)).toBeNull();
  });
});
