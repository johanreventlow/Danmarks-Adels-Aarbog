// @vitest-environment jsdom
import { saet } from '../../../test/historikFixtur';
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import {
  hentFaktaDetaljer, hentKortredaktoerListe, hentNavneformer, hentStedBrug, hentStedRegister,
  type KortSted, type Navneform, type StedBrug as StedBrugData,
} from '../../../data/kortredaktoer';
import { submitChange } from '../../../data/redaktionWrite';
import type { FortrydUdfald } from '../../useFortryd';
import { FlytDialog } from '../FlytDialog';
import { StedSide } from '../../../test/stedHarness';

const rpc = vi.hoisted(() => vi.fn());
vi.mock('../../../supabase', () => ({ supabase: { rpc, auth: { onAuthStateChange: vi.fn() } } }));
vi.mock('../PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../../../data/redaktionWrite', async (orig) => ({
  ...(await orig<typeof import('../../../data/redaktionWrite')>()),
  submitChange: vi.fn(),
}));
vi.mock('../../../data/kortredaktoer', async (orig) => ({
  ...(await orig<typeof import('../../../data/kortredaktoer')>()),
  hentFaktaDetaljer: vi.fn(),
  hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: vi.fn(),
  hentStedRegister: vi.fn(),
  hentStedTyper: vi.fn().mockResolvedValue([{ code: 'kirke', label: 'Kirke' }]),
  hentNavneformer: vi.fn(),
  hentStedBrug: vi.fn(),
}));

const sted = (id: string, navn: string | null, over: Partial<KortSted> = {}): KortSted => ({
  id, navn, type: 'kirke', parent_id: null, lat: null, lon: null, wikidata_qid: null,
  koord_kilde: null, koord_sikkerhed: null, fakta: 2, godser: 0, godssted_for: [], laast_7b: false, ...over,
});
const KILDE = sted('3', 'i Testby ved Testrup Kirke');
const MAAL = sted('4', 'Testrup Kirke');
const STEDER = [
  KILDE, MAAL,
  sted('6', 'Testland', { type: 'land' }),
  sted('7', 'Testregion', { type: 'region' }),
  sted('8', 'Testhenvisning', { type: 'relativ_henvisning' }),
];
const brug = (id: string, factIds: string[]): StedBrugData => ({
  sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
  fakta: factIds.map((fact_id) => ({
    fact_id, faktatype: id === '3' ? 'Testdåb' : 'Testvielse', subjekt_type: 'family', subjekt_id: fact_id,
    navn: null, levende: null, partnere: [], konklusion_status: null,
    dato_raw: null, date_min: null, date_max: null, kilder: [], narrativ: null,
  })),
  godser: [], boern: [], antal: { fakta: factIds.length, godser: 0, boern: 0 }, afkortet: false,
});
const FORM: Navneform = {
  id: '9', navneform: 'TESTRUP  Kirke', detalje: 'kor', oprindelse: 'flytning',
  opslag: true, antal_fakta: 3, detalje_redaktion: false,
};
const RESULTAT = { flyttet: 2, navneform_id: 9, slettet_relativt: [] };
const SVAR = { noegle: 'n', direkte: true, dryRun: false, call: { fn: 'red_flyt_fakta_sted', args: {} }, result: RESULTAT } as const;
const SAMME_DETALJE = new Map([['11', 'kor'], ['12', 'kor']]);
const dialog = () => within(screen.getByRole('dialog'));
const navneform = () => dialog().getByLabelText<HTMLInputElement>('Navneform (bogens ordlyd)');
const detalje = () => dialog().getByLabelText<HTMLInputElement>('Detalje (vises ved begivenheden i Livsrejse og på kortet)');
const flyt = () => dialog().getByRole<HTMLButtonElement>('button', { name: 'Flyt' });
const soegning = () => screen.getByRole<HTMLInputElement>('textbox', { name: 'Søg på navn' });
const brugAf = () => within(screen.getByTestId('sted-brug'));
const afkrydsninger = () => brugAf().getAllByRole<HTMLInputElement>('checkbox');

function brugSteder(steder: KortSted[]) {
  vi.mocked(hentKortredaktoerListe).mockResolvedValue({ steder, godser: [] });
  vi.mocked(hentStedRegister).mockResolvedValue(steder);
}

function monterSide(dryRun = false) {
  const fortryd = vi.fn<() => Promise<FortrydUdfald>>().mockResolvedValue('ok');
  const side = (aendringsRevision: number) => <StedSide role="redaktion" dryRun={dryRun} fortryd={fortryd} aendringsRevision={aendringsRevision} />;
  const { rerender } = render(side(0));
  return { fortryd, fortrudtUdefra: () => rerender(side(1)) };
}

async function aabnFlyt(kilde = KILDE) {
  await userEvent.click(await screen.findByRole('button', { name: (navn) => navn.startsWith(kilde.navn || '(uden navn)') }));
  await userEvent.click(await brugAf().findByRole('button', { name: 'Vælg alle viste (højst 200)' }));
  await userEvent.click(screen.getByRole('button', { name: 'Flyt valgte til…' }));
}

async function vaelgMaal() {
  const felt = dialog().getByLabelText('Mål');
  fireEvent.change(felt, { target: { value: 'Testrup Kirke' } });
  await userEvent.click(dialog().getByRole('option', { name: /Testrup Kirke .*#4$/ }));
}

async function klarMedForventning() {
  await aabnFlyt();
  await vaelgMaal();
  fireEvent.change(navneform(), { target: { value: 'Testrup Kirke' } });
  await dialog().findByText('I dag: ›kor‹ → efter flytning: ›kor‹');
  await waitFor(() => expect(flyt().disabled).toBe(false));
}

beforeEach(() => {
  brugSteder(STEDER);
  vi.mocked(hentStedBrug).mockReset().mockImplementation(async (id) => brug(id, id === '3' ? ['11', '12'] : ['21']));
  vi.mocked(hentFaktaDetaljer).mockReset().mockResolvedValue(SAMME_DETALJE);
  vi.mocked(hentNavneformer).mockReset().mockImplementation(async (id) => id === '4' ? [FORM] : []);
  vi.mocked(submitChange).mockReset().mockResolvedValue(SVAR);
  rpc.mockReset().mockResolvedValue({ data: [], error: null });
});
afterEach(() => cleanup());

it('spærrer flytning når kun én af de valgte begivenheder har en præcisering', async () => {
  vi.mocked(hentFaktaDetaljer).mockResolvedValue(new Map([['11', 'kor']]));
  monterSide();
  await aabnFlyt();
  await vaelgMaal();
  expect(await dialog().findByText('Flyt begivenheder med forskellig præcisering hver for sig.')).toBeTruthy();
  expect(flyt().disabled).toBe(true);
  expect(submitChange).not.toHaveBeenCalled();
});

it.each(['Testby s.st.', null])('forudfylder ingen navneform fra kilden %s', async (navn) => {
  const kilde = { ...KILDE, navn };
  brugSteder([kilde, MAAL]);
  monterSide();
  await aabnFlyt(kilde);
  expect(navneform().value).toBe('');
  expect(detalje().disabled).toBe(true);
});

it('forudfylder bogens ordlyd og viser offentlighedsteksterne ved de to felter', async () => {
  monterSide();
  await aabnFlyt();
  expect(navneform().value).toBe(KILDE.navn);
  expect(detalje().disabled).toBe(false);
  expect(dialog().getByText('Navneformen bruges af importen til at genkende stedet; skriv kun bogens egen ordlyd, ikke prosa eller flere steder. Navneformen og dens detalje er stedtekst og kan blive vist offentligt — skriv aldrig noget om en person her.')).toBeTruthy();
  expect(dialog().getByText('Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.')).toBeTruthy();
});

it('bruger målets matchende form til den forventede detalje og advarer når formen ryddes', async () => {
  monterSide();
  await klarMedForventning();
  expect(dialog().getByText('Målet har allerede navneformen med detaljen ›kor‹ (forventet)')).toBeTruthy();
  expect(dialog().getByText('2 begivenheder flyttes. Bogens ordlyd bevares, og flytningen kan fortrydes i ›Testrup Kirke‹s Historik.')).toBeTruthy();
  await userEvent.clear(navneform());
  expect(dialog().getByText('I dag: ›kor‹ → efter flytning: ingen')).toBeTruthy();
  expect(dialog().getByText('Præciseringen forsvinder fra 2 begivenheder.')).toBeTruthy();
});

it('spærrer Flyt for en udfyldt navneform indtil målopslaget lykkes efter Prøv igen', async () => {
  vi.mocked(hentNavneformer).mockImplementation(async (id) => {
    if (id === '4') throw new Error('Testlæsning fejlede');
    return [];
  });
  monterSide();
  await aabnFlyt();
  await vaelgMaal();
  expect(navneform().value).not.toBe('');
  await dialog().findByText('Navneformerne kunne ikke læses til forhåndsvisningen.');
  expect(flyt().disabled).toBe(true);
  await userEvent.click(flyt());
  expect(submitChange).not.toHaveBeenCalled();

  vi.mocked(hentNavneformer).mockResolvedValueOnce([FORM]);
  await userEvent.click(dialog().getByRole('button', { name: 'Prøv igen' }));
  await waitFor(() => expect(flyt().disabled).toBe(false));
});

it('udelukker kilden, lande, regioner og relative henvisninger fra målvælgeren', async () => {
  monterSide();
  await aabnFlyt();
  for (const navn of [KILDE.navn, 'Testland', 'Testregion', 'Testhenvisning']) {
    fireEvent.change(dialog().getByLabelText('Mål'), { target: { value: navn } });
    expect(dialog().getByText('Ingen steder fundet.')).toBeTruthy();
    expect(flyt().disabled).toBe(true);
  }
  await vaelgMaal();
  expect(dialog().getByText(/Testrup Kirke .*#4$/)).toBeTruthy();
});

it('bevarer forhåndsvisningen og Flyt når det samme mål vælges igen', async () => {
  monterSide();
  await klarMedForventning();
  await vaelgMaal();
  expect(dialog().getByText('I dag: ›kor‹ → efter flytning: ›kor‹')).toBeTruthy();
  expect(flyt().disabled).toBe(false);
});

it('spærrer flyttehandlingen i kildens rude når kilden er låst', async () => {
  brugSteder([{ ...KILDE, laast_7b: true }, MAAL]);
  monterSide();
  await userEvent.click(await screen.findByRole('button', { name: /i Testby ved Testrup Kirke/ }));
  await userEvent.click(await brugAf().findByRole('button', { name: 'Vælg alle viste (højst 200)' }));
  expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Flyt valgte til…' }).disabled).toBe(true);
  expect(screen.getByText('Låst: ny import kan stadig fortrydes')).toBeTruthy();
});

it('spærrer Flyt i en åben dialog når kilden er låst', async () => {
  render(<FlytDialog fraSted={KILDE} factIds={['11', '12']} register={new Map(STEDER.map((s) => [s.id, s]))}
    laastIds={new Set(['3'])} korMedKvittering={vi.fn()} vaelgSted={vi.fn()} onLuk={vi.fn()} onMarkeret={vi.fn()} />);
  await vaelgMaal();
  expect(dialog().getByText('Låst: ny import kan stadig fortrydes')).toBeTruthy();
  expect(flyt().disabled).toBe(true);
});

it('spærrer Flyt når målet er låst', async () => {
  brugSteder([KILDE, { ...MAAL, laast_7b: true }]);
  monterSide();
  await aabnFlyt();
  await vaelgMaal();
  expect(dialog().getByText('Låst: ny import kan stadig fortrydes')).toBeTruthy();
  expect(flyt().disabled).toBe(true);
});

it('sender aldrig flytningen med Enter fra dialogens felter', async () => {
  monterSide();
  await klarMedForventning();
  for (const felt of [dialog().getByLabelText('Mål'), navneform(), detalje()]) {
    felt.focus();
    await userEvent.keyboard('{Enter}');
  }
  expect(submitChange).not.toHaveBeenCalled();
});

it('sender eksplicit null for begge felter når en udfyldt navneform ryddes', async () => {
  monterSide();
  await klarMedForventning();
  fireEvent.change(detalje(), { target: { value: 'Kirke' } });
  await userEvent.clear(navneform());
  expect(detalje().disabled).toBe(true);
  expect(detalje().value).toBe('');
  await userEvent.click(flyt());
  expect(submitChange).toHaveBeenCalledWith({
    art: 'flytFaktaSted', subjektType: 'place', subjektId: '4',
    payload: { factIds: ['11', '12'], tilId: '4', navneform: null, detalje: null },
  }, { role: 'redaktion', dryRun: false });
});

it('sender de valgte id’er og viser de genlæste præciseringer samt målet i kvitteringen', async () => {
  monterSide();
  await klarMedForventning();
  await userEvent.click(flyt());
  expect(submitChange).toHaveBeenCalledExactlyOnceWith({
    art: 'flytFaktaSted', subjektType: 'place', subjektId: '4',
    payload: { factIds: ['11', '12'], tilId: '4', navneform: 'Testrup Kirke', detalje: null },
  }, { role: 'redaktion', dryRun: false });
  expect(await screen.findByText('2 begivenheder har nu præciseringen ›kor‹, 0 har ingen')).toBeTruthy();
  expect(hentFaktaDetaljer).toHaveBeenNthCalledWith(2, ['11', '12']);
  expect(screen.getByTestId('kvittering-tekst').textContent).toBe('Oplysninger flyttet til et andet sted');
  expect(screen.getByText('Ændring i ›Testrup Kirke‹')).toBeTruthy();
  expect(rpc).not.toHaveBeenCalledWith('hist_for_subjekt', expect.anything());
  await userEvent.click(screen.getByRole('button', { name: 'Vis ›Testrup Kirke‹' }));
  expect(await brugAf().findByText('Testvielse')).toBeTruthy();
});

it('viser faktisk stavning, antal uden præcisering og afvigelsen fra forhåndsvisningen', async () => {
  monterSide();
  await klarMedForventning();
  vi.mocked(hentFaktaDetaljer).mockResolvedValueOnce(new Map([['11', 'Kor']]));
  await userEvent.click(flyt());
  expect(await screen.findByText('1 begivenheder har nu præciseringen ›Kor‹, 1 har ingen')).toBeTruthy();
  expect(screen.getByText('Resultatet afviger fra det forventede.')).toBeTruthy();
});

it('bekræfter gennemført skrivning selv om efteropslaget fejler', async () => {
  monterSide();
  await klarMedForventning();
  vi.mocked(hentFaktaDetaljer).mockRejectedValueOnce(new Error('Testlæsning fejlede'));
  await userEvent.click(flyt());
  expect(await screen.findByText('Skrivningen er gennemført, men resultatet kunne ikke vises.')).toBeTruthy();
  expect(screen.queryByRole('dialog')).toBeNull();
});

it('beholder kilden og rydder filtre, søgning og afkrydsning efter almindelig flytning', async () => {
  monterSide();
  await screen.findByRole('button', { name: /i Testby ved Testrup Kirke/ });
  fireEvent.change(soegning(), { target: { value: 'Testby' } });
  const mistanke = screen.getByRole<HTMLInputElement>('checkbox', { name: 'Kun mistænkelige navne' });
  await userEvent.click(mistanke);
  await klarMedForventning();
  vi.mocked(hentStedBrug).mockImplementation(async (id) => brug(id, ['13']));
  await userEvent.click(flyt());
  expect(await brugAf().findByText('Familie 13')).toBeTruthy();
  expect(soegning().value).toBe('');
  expect(mistanke.checked).toBe(false);
  expect(screen.getByRole('button', { name: 'Alle' }).getAttribute('aria-pressed')).toBe('true');
  expect(vi.mocked(hentStedBrug).mock.lastCall).toEqual(['3']);
  expect(afkrydsninger().every((række) => !række.checked)).toBe(true);
  expect(screen.queryByRole('button', { name: 'Flyt valgte til…' })).toBeNull();
});

it('vælger målet når den relative kilde slettes, mens efteropslaget stadig venter', async () => {
  const kilde = sted('3', 'Testby s.st.', { type: 'relativ_henvisning' });
  brugSteder([kilde, MAAL]);
  monterSide();
  await aabnFlyt(kilde);
  await vaelgMaal();
  await waitFor(() => expect(flyt().disabled).toBe(false));
  vi.mocked(submitChange).mockResolvedValue({ ...SVAR, result: { ...RESULTAT, slettet_relativt: [3] } });
  let frigiv!: (detaljer: Map<string, string>) => void;
  vi.mocked(hentFaktaDetaljer).mockImplementationOnce(() => new Promise((resolve) => { frigiv = resolve; }));
  brugSteder([MAAL]);
  await userEvent.click(flyt());
  expect(await brugAf().findByText('Testvielse')).toBeTruthy();
  expect(screen.getByRole('dialog')).toBeTruthy();
  await act(async () => { frigiv(SAMME_DETALJE); });
  await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
});

it('vælger målet og bekræfter skrivningen, når flyttesvaret er uden for kontrakten', async () => {
  monterSide();
  await klarMedForventning();
  vi.mocked(submitChange).mockResolvedValue({ ...SVAR, result: { uventet: true } });
  await userEvent.click(flyt());
  expect(await screen.findByText(/begivenheder har nu/)).toBeTruthy();
  await waitFor(() => expect(vi.mocked(hentStedBrug).mock.lastCall).toEqual(['4']));
  expect(await brugAf().findByText('Testvielse')).toBeTruthy();
});

it.each([
  ['står faktummet der stadig, beholdes afkrydsningen', ['13'], true],
  ['er faktummet væk, ryddes den', ['14'], false],
])('en ny afkrydsning ved fortryd udefra: %s', async (_navn, efter, beholdt) => {
  const { fortrudtUdefra } = monterSide();
  await klarMedForventning();
  vi.mocked(hentStedBrug).mockImplementation(async (id) => brug(id, ['13']));
  await userEvent.click(flyt());
  await userEvent.click(await brugAf().findByRole('checkbox'));
  expect(afkrydsninger()[0].checked).toBe(true);
  vi.mocked(hentStedBrug).mockImplementation(async (id) => brug(id, efter));
  fortrudtUdefra();
  await brugAf().findByText(`Familie ${efter[0]}`);
  await waitFor(() => expect(brugAf().getByRole<HTMLInputElement>('checkbox').disabled).toBe(false));
  expect(brugAf().getByRole<HTMLInputElement>('checkbox').checked).toBe(beholdt);
  expect(screen.queryByRole('button', { name: 'Flyt valgte til…' }) !== null).toBe(beholdt);
});

it.each([
  ['fact {"id": 11}', true],
  ['fact_stedform {"fact_id": 11}', true],
  ['place {"id": 11}', false],
])('bevarer udvalget og markerer kun faktumlåse ved %s', async (noegle, markeret) => {
  monterSide();
  await klarMedForventning();
  vi.mocked(submitChange).mockRejectedValueOnce({
    message: `PLACE_7B_LAAST: ${noegle} er skrevet af en ny import`, code: 'P0001', details: null, hint: null,
  });
  await userEvent.click(flyt());
  expect(await dialog().findByRole('alert')).toBeTruthy();
  expect(afkrydsninger().map((række) => række.checked)).toEqual([true, true]);
  if (markeret) {
    const række = brugAf().getByText('Låst af import').closest('li')!;
    expect(within(række).getByText('Familie 11')).toBeTruthy();
    await userEvent.click(dialog().getByRole('button', { name: 'Annullér' }));
    await userEvent.click(within(række).getByRole('checkbox'));
    expect(afkrydsninger().map((række) => række.checked)).toEqual([false, true]);
  } else {
    expect(brugAf().queryByText('Låst af import')).toBeNull();
  }
});

it('bevarer dialog og afkrydsning i dry-run uden at genlæse detaljer', async () => {
  monterSide(true);
  await klarMedForventning();
  vi.mocked(submitChange).mockResolvedValue({ noegle: 'n', direkte: false, dryRun: true, call: SVAR.call });
  await userEvent.click(flyt());
  expect(await dialog().findByText('Øvetilstand · dette ville blive sendt')).toBeTruthy();
  expect(afkrydsninger().map((række) => række.checked)).toEqual([true, true]);
  expect(hentFaktaDetaljer).toHaveBeenCalledExactlyOnceWith(['11', '12']);
});

it('venter på den aktuelle forhåndslæsning før afsendelse og bruger id’erne fra klikket', async () => {
  let frigiv!: (detaljer: Map<string, string>) => void;
  vi.mocked(hentFaktaDetaljer).mockImplementationOnce(() => new Promise((resolve) => { frigiv = resolve; }));
  monterSide();
  await aabnFlyt();
  await vaelgMaal();
  expect(flyt().disabled).toBe(true);
  await act(async () => { frigiv(SAMME_DETALJE); });
  await waitFor(() => expect(flyt().disabled).toBe(false));
  await userEvent.click(flyt());
  await screen.findByRole('button', { name: 'Vis ›Testrup Kirke‹' });
  expect(hentFaktaDetaljer).toHaveBeenNthCalledWith(2, ['11', '12']);
});

it('en fortrydelse udefra under en fejlende flytning prøver valget efter, når flytningen er slut', async () => {
  let afvis!: (e: Error) => void;
  vi.mocked(submitChange).mockReturnValue(new Promise((_, r) => { afvis = r; }));
  const { fortrudtUdefra } = monterSide();
  await klarMedForventning();
  await userEvent.click(flyt());
  await waitFor(() => expect(submitChange).toHaveBeenCalled());
  vi.mocked(hentStedBrug).mockImplementation(async (id) => brug(id, id === '3' ? ['11'] : ['21']));
  fortrudtUdefra();
  await act(async () => { afvis(new Error('Eksempelfejl')); });
  expect(await screen.findByText(/1 valgt begivenhed står ikke længere på stedet/)).toBeTruthy();
  expect(screen.queryByRole('dialog')).toBeNull();
});

it('en åben Flyt henter målets navneformer igen efter en fortrydelse udefra', async () => {
  const { fortrudtUdefra } = monterSide();
  await klarMedForventning();
  expect(dialog().getByText('Målet har allerede navneformen med detaljen ›kor‹ (forventet)')).toBeTruthy();
  vi.mocked(hentNavneformer).mockImplementation(async (id) => id === '4' ? [{ ...FORM, detalje: 'tårn' }] : []);
  fortrudtUdefra();
  expect(await dialog().findByText('Målet har allerede navneformen med detaljen ›tårn‹ (forventet)')).toBeTruthy();
});

// Browserens rækkefølge: revisionen når frem, efter panelets fortrydelse selv er begyndt at hente.
it.each([
  ['henter listen én gang', false],
  ['giver det nyvalgte sted ingen fremmed besked', true],
])('panelets »Fortryd« med sen revision %s', async (_navn, skift) => {
  const s = saet({ id: 7, handling: 'sted_ret', poster: [{ type: 'place', id: 3, navn: null }] });
  rpc.mockImplementation(async (fn: string) => ({ data: fn === 'red_historik' ? { saet: [s], naeste_foer_id: null } : [], error: null }));
  const { fortryd, fortrudtUdefra } = monterSide();
  await userEvent.click(await screen.findByRole('button', { name: (n) => n.startsWith(KILDE.navn!) }));
  await userEvent.click(await brugAf().findByRole('button', { name: 'Vælg alle viste (højst 200)' }));
  await userEvent.click(screen.getByText('Historik', { selector: 'summary' }));
  let slip!: () => void;
  const venter = new Promise<void>((r) => { slip = r; });
  const foer = vi.mocked(hentKortredaktoerListe).mock.calls.length;
  vi.mocked(hentKortredaktoerListe).mockImplementationOnce(async () => { await venter; return { steder: STEDER, godser: [] }; });
  await userEvent.click(within(await screen.findByTestId('historik-raekke')).getByRole('button', { name: 'Fortryd' }));
  await waitFor(() => expect(hentKortredaktoerListe).toHaveBeenCalledTimes(foer + 1));
  expect(fortryd).toHaveBeenCalled();
  fortrudtUdefra();
  if (skift) await userEvent.click(screen.getByRole('button', { name: (n) => n.startsWith(MAAL.navn!) }));
  await act(async () => { slip(); });
  await act(async () => { await new Promise((r) => setTimeout(r, 30)); });
  expect(screen.queryByText(/står ikke længere på stedet/)).toBeNull();
  expect(hentKortredaktoerListe).toHaveBeenCalledTimes(foer + 1);
});
