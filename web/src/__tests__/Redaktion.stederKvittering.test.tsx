// @vitest-environment jsdom
// Steder bruger den fælles kvittering (#552): ét sæt slås op på handlingens egen nøgle, »Fortryd« går gennem den fælles
// fortrydelse med Steder låst imens, og hverken »Fortryd«, »Se historik« eller »Vis ›X‹« må slette ugemt tekst uden at spørge.
// Skrivevejen er den rigtige (`submitChange`); kun `supabase.rpc` og læsningerne er mocket. Opdigtede data; skriveren
// afviser negative id'er, så de er positive fra 900001.
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { HistorikSaet } from '@daa/core';
import type { RedSession } from '../data/auth';
import type { KortSted } from '../data/kortredaktoer';
import { saet } from '../test/historikFixtur';
import { rpcSvar } from '../test/rpcSvar';
import { ugemteFormularer } from '../data/ugemt';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), currentSession: vi.fn(), liste: vi.fn(), register: vi.fn(), brug: vi.fn(), former: vi.fn(), personer: vi.fn(), evidens: vi.fn(), slettede: vi.fn() }));

vi.mock('../supabase', () => {
  const tom: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? (r: (v: unknown) => unknown) => r({ data: [], error: null }) : () => tom),
  });
  return { supabase: { rpc: mocks.rpc, from: () => tom, storage: { from: () => tom }, auth: { onAuthStateChange: vi.fn() } } };
});
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({ currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn() }));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.personer, fetchPersonEvidence: mocks.evidens, fetchSlettedePersoner: mocks.slettede, fetchSources: vi.fn(async () => []), fetchForaeldreKonfliktAntal: vi.fn(async () => 0),
}));
vi.mock('../data/kortredaktoer', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/kortredaktoer')>()),
  hentAlleNavneformer: async () => new Map(), hentKortredaktoerListe: mocks.liste, hentStedRegister: mocks.register,
  hentStedTyper: vi.fn(async () => [{ code: 'by', label: 'By' }]), hentFaktaDetaljer: vi.fn(async () => new Map()),
  hentNavneformer: mocks.former, hentStedBrug: mocks.brug,
}));
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/model', () => ({ loadModel: vi.fn(async () => null) }));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import { vaelgUnderMere } from '../test/menu';
import Redaktion from '../Redaktion';

const session: RedSession = { email: 'red@example.dk', role: 'redaktion', userId: 'u1' };
const sted = (id: string, navn: string, over: Partial<KortSted> = {}): KortSted => ({
  id, navn, type: 'by', parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null,
  wikidata_qid: null, fakta: 1, godser: 0, godssted_for: [], laast_7b: false, ...over,
});
const A = sted('900001', 'Eksempelby');
const B = sted('900002', 'Eksempelrup');
const EGET = 900101;
const FREMMED = 900102;

// Fakta i et steds »Brugt af«: `<sted-id><nummer>`.
const brugAf = (id: string, numre = [1, 2]) => ({
  sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
  fakta: numre.map((n) => ({ fact_id: `${id}${n}`, faktatype: 'Eksempeldåb', subjekt_type: 'family', subjekt_id: '900021', navn: null,
    levende: null, partnere: [], konklusion_status: null, dato_raw: null, date_min: null, date_max: null, kilder: [], narrativ: null })),
  godser: [], boern: [], antal: { fakta: numre.length, godser: 0, boern: 0 }, afkortet: false,
});
let steder: KortSted[];
let eget: HistorikSaet;
let svar: Record<string, () => unknown>;
const ok = (data: unknown = null) => () => ({ data, error: null });
const kald = (navn: string) => mocks.rpc.mock.calls.filter((c) => c[0] === navn).map((c) => c[1]);
const noegleFor = (navn: string) => {
  const i = mocks.rpc.mock.calls.findIndex((c) => c[0] === navn);
  return (mocks.rpc.mock.results[i].value as { headere: Record<string, string> }).headere['x-daa-handling'];
};

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/steder');
  steder = [A, B];
  eget = saet({ id: EGET, operation: 'steder', handling: 'kort_placer_sted', antal_poster: 0, poster: [] });
  mocks.currentSession.mockResolvedValue(session);
  mocks.liste.mockImplementation(async () => ({ steder, godser: [] }));
  mocks.register.mockImplementation(async () => steder);
  mocks.brug.mockImplementation(async (id: string) => brugAf(id));
  mocks.former.mockResolvedValue([]);
  mocks.personer.mockResolvedValue([]);
  mocks.slettede.mockResolvedValue([]);
  mocks.evidens.mockResolvedValue({ felter: { foedt: [{ felt: 'foedt', faktatype: 'fødsel', factId: 900041, konklusionAssertionId: 900051, uenig: false,
    stedId: 900001, stedNavn: 'Eksempelby', oplysninger: [{ assertionId: 900051, vaerdi: '1700', kilder: [], erKonklusion: true, uforanderlig: true }] }] }, koen: null });
  svar = {
    red_min_handling: () => ({ data: { saet: [eget], antal: 1 }, error: null }),
    red_historik: () => ({ data: { saet: [saet({ id: FREMMED, aktoer: 'Anden Eksempelredaktør' }), eget], naeste_foer_id: null }, error: null }),
    red_sammenlaeg_sted: () => {
      steder = [B];
      return { data: { flyttet_fakta: 1, flyttet_godser: 0, flyttet_boern: 0, koordinat: null, opslag_aendret: false }, error: null };
    },
    red_fortryd_change_set: () => { steder = [A, B]; return { data: null, error: null }; },
  };
  mocks.rpc.mockImplementation((navn: string) => rpcSvar((svar[navn] ?? ok())()));
});
const iRo = () => act(async () => { await new Promise((r) => setTimeout(r, 30)); });
afterEach(iRo);

const klik = (navn: string | RegExp) => fireEvent.click(screen.getByRole('button', { name: navn }));
const raekke = async (navn: string) => fireEvent.click(await screen.findByRole('button', { name: (n) => n.startsWith(navn) }));
const raekken = (navn: string) => screen.queryByRole('button', { name: (n) => n.startsWith(navn) });
const koord = () => screen.getByLabelText<HTMLInputElement>(/^Koordinat/);
const skriv = (el: HTMLElement, v: string) => fireEvent.change(el, { target: { value: v } });
const gemKnap = () => screen.getByRole<HTMLButtonElement>('button', { name: 'Gem' });
const kvittering = () => within(document.querySelector<HTMLElement>('[data-kvittering]')!);
const fortrydKnap = () => kvittering().findByRole('button', { name: 'Fortryd' });
const ugemt = () => screen.queryByRole('dialog', { name: 'Du har ugemte ændringer' });
const findUgemt = () => screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });

async function vis() {
  render(<Redaktion />);
  await screen.findByRole('button', { name: 'Øvetilstand', pressed: false }); // redaktøren starter uden øvetilstand (#552)
}
async function placer(navn = 'Eksempelby', punkt = '55.1, 10.2') {
  await raekke(navn);
  skriv(koord(), punkt);
  klik('Gem');
  await fortrydKnap();
}
async function aabnSammenlaeg() {
  await raekke('Eksempelby');
  await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
  klik('Læg sammen…');
  const d = within(await screen.findByRole('dialog', { name: /^Læg ›/ }));
  skriv(d.getByLabelText('Mål'), 'Eksempelrup');
  fireEvent.click(await d.findByRole('option', { name: /^Eksempelrup/ }));
  const knap = d.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' });
  await waitFor(() => expect(knap.disabled).toBe(false));
  return knap;
}
const boksene = () => within(screen.getByTestId('sted-brug')).getAllByRole<HTMLInputElement>('checkbox');
const valgte = () => boksene().map((b) => b.checked);
async function vaelgFakta() {
  fireEvent.click(await screen.findByRole('button', { name: 'Vælg alle viste (højst 200)' }));
}
async function aabnRetNavn() {
  await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Ret navn…' }).disabled).toBe(false));
  klik('Ret navn…');
  return within(await screen.findByRole('dialog', { name: 'Ret navn' }));
}
describe('Steders kvittering', () => {
  test('et placeret punkt giver én kvittering; sættet findes på handlingens egen nøgle, aldrig i historikken', async () => {
    await vis();
    await placer();
    expect(document.querySelectorAll('[data-kvittering]')).toHaveLength(1);
    expect(kvittering().getByTestId('kvittering-tekst').textContent).toBe('Sted placeret på kortet');
    expect(kvittering().getByText('Ændring i ›Eksempelby‹')).toBeTruthy();
    expect(screen.queryByText('Gemt.')).toBeNull();
    expect(noegleFor('red_placer_sted')).toBeTruthy();
    expect(kald('red_min_handling')).toEqual([{ p_noegle: noegleFor('red_placer_sted') }]);
    expect(kald('hist_for_subjekt')).toEqual([]);
  });

  test('en anden har gemt samtidig: »Fortryd« rammer det egne sæt', async () => {
    await vis();
    await placer();
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    expect(kald('red_fortryd_change_set')[0]).toMatchObject({ p_change_set_id: EGET, p_force: false });
    await waitFor(() => expect(kvittering().getByTestId('kvittering-tekst').textContent).toBe('Fortrudt: Sted placeret på kortet'));
  });

  test('sammenlægning: linjer og »Fortryd«; fortrudt genvises det slettede sted', async () => {
    eget = { ...eget, handling: 'sted_sammenlaeg' };
    await vis();
    fireEvent.click(await aabnSammenlaeg());
    await fortrydKnap();
    expect(kvittering().getByText('Flyttet: 1 fakta, 0 godser, 0 underordnede steder')).toBeTruthy();
    expect(kvittering().getByText('Ændring i ›Eksempelrup‹')).toBeTruthy();
    await waitFor(() => expect(raekken('Eksempelby')).toBeNull());
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(raekken('Eksempelby')).toBeTruthy());
    expect(kald('hist_for_subjekt')).toEqual([]);
  });

  test('Steder er låst, mens kvitteringens fortrydelse er undervejs, og åbnes igen, når den fejler', async () => {
    await vis();
    await placer();
    let afvis!: (v: unknown) => void;
    svar.red_fortryd_change_set = () => new Promise((r) => { afvis = r; });
    fireEvent.click(await fortrydKnap());
    skriv(koord(), '55.2, 10.3');
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: '+ Nyt sted' }).disabled).toBe(true));
    expect(gemKnap().disabled).toBe(true);
    await act(async () => { afvis({ data: null, error: { message: 'Eksempelfejl' } }); });
    await screen.findByRole('dialog', { name: 'Fortryd fejlede' });
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: '+ Nyt sted' }).disabled).toBe(false));
    expect(koord().value).toBe('55.2, 10.3');
  });

  test('efter fortrydelsen sender næste gem forventningen fra den genhentede række', async () => {
    await vis();
    await placer();
    steder = [{ ...A, lat: 54.5, lon: 9.5, koord_sikkerhed: 'sikker' }, B];
    svar.red_fortryd_change_set = ok();
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(koord().value).toBe('54.500000, 9.500000'));
    await waitFor(() => expect(koord().disabled).toBe(false));
    skriv(koord(), '55.3, 10.4');
    klik('Gem');
    await waitFor(() => expect(kald('red_placer_sted')).toHaveLength(2));
    expect(kald('red_placer_sted')[1]).toMatchObject({ p_forventet_lat: 54.5, p_forventet_lon: 9.5, p_forventet_sikkerhed: 'sikker' });
  });

  test('konflikt: ingen tvang fra kvitteringen; »Se historik« går til stedets panel', async () => {
    await vis();
    await placer();
    svar.red_fortryd_change_set = () => ({ data: null, error: { message: 'Fortrydelsen er afvist: nyere ændringer rører samme data. Brug force.' } });
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(kvittering().getByTestId('kvittering-tekst').textContent).toBe('Noget nyere rører det samme. Se historik.'));
    expect(kvittering().queryByRole('button', { name: /Fortryd/ })).toBeNull();
    expect(kald('red_fortryd_change_set').map((a) => a.p_force)).toEqual([false]);
    await raekke('Eksempelrup');
    fireEvent.click(kvittering().getByRole('button', { name: 'Se historik' }));
    await waitFor(() => expect(kald('red_historik').at(-1)).toMatchObject({ p_type: 'place', p_id: 900001 }));
    const panel = screen.getByText('Historik', { selector: 'summary' }).closest('details')!;
    await waitFor(() => expect(panel.open).toBe(true));
    // Panelet er den eneste vej til tvang: først uden, og efter konflikten med.
    await waitFor(() => expect(within(panel).getAllByTestId('historik-raekke')).toHaveLength(2));
    const raekken2 = () => within(within(panel).getAllByTestId('historik-raekke')[1]);
    fireEvent.click(raekken2().getByRole('button', { name: 'Fortryd' }));
    fireEvent.click(await within(panel).findByRole('button', { name: 'Fortryd alligevel' }));
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(3));
    expect(kald('red_fortryd_change_set').map((a) => a.p_force)).toEqual([false, false, true]);
  });

  test('»Se historik« spørger, før ugemt tekst på et andet sted forlades', async () => {
    await vis();
    await placer();
    await raekke('Eksempelrup');
    skriv(koord(), '55.4, 10.5');
    fireEvent.click(kvittering().getByRole('button', { name: 'Se historik' }));
    await findUgemt();
    klik('Bliv');
    expect(koord().value).toBe('55.4, 10.5');
    expect(kvittering().getByRole('button', { name: 'Se historik' })).toBeTruthy();
  });

  test('»Se historik« fra en anden side vælger stedet i Steder', async () => {
    await vis();
    await placer();
    await raekke('Eksempelrup');
    vaelgUnderMere('Feed-styring');
    await waitFor(() => expect(window.location.pathname).not.toBe('/redaktion/steder'));
    fireEvent.click(kvittering().getByRole('button', { name: 'Se historik' }));
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/steder'));
    await waitFor(() => expect(kald('red_historik').at(-1)).toMatchObject({ p_type: 'place', p_id: 900001 }));
  });

  test('fortrydes ændringen på A, mens der skrives på B, står B’s tekst og valg urørt, uden spørgsmål', async () => {
    await vis();
    await placer();
    await raekke('Eksempelrup');
    skriv(koord(), '55.4, 10.5');
    fireEvent.click(screen.getByLabelText('omtrentlig'));
    await vaelgFakta();
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await waitFor(() => expect(mocks.liste.mock.calls.length).toBeGreaterThan(2));
    await iRo();
    expect(ugemt()).toBeNull();
    expect(koord().value).toBe('55.4, 10.5');
    expect(screen.getByLabelText<HTMLInputElement>('omtrentlig').checked).toBe(true);
    expect(valgte()).toEqual([true, true]);
    expect(ugemteFormularer().map((f) => f.noegle)).toEqual(['kort:placering:sted:900002']);
  });

  const fortrydOgVent = async () => {
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await waitFor(() => expect(mocks.liste.mock.calls.length).toBeGreaterThan(2));
    await iRo();
  };
  const aabnUdfyldtFlyt = async () => {
    await vis();
    await placer();
    await raekke('Eksempelrup');
    await vaelgFakta();
    klik('Flyt valgte til…');
    const d = within(await screen.findByRole('dialog', { name: /^Flyt valgte/ }));
    skriv(d.getByLabelText('Navneform (bogens ordlyd)'), 'Eksempelrup kirke');
    return d;
  };

  test('fortrydes A, består B’s afkrydsninger og åbne Flyt-dialog, uden spørgsmål', async () => {
    const d = await aabnUdfyldtFlyt();
    await fortrydOgVent();
    expect(ugemt()).toBeNull();
    expect(d.getByLabelText<HTMLInputElement>('Navneform (bogens ordlyd)').value).toBe('Eksempelrup kirke');
    expect(valgte()).toEqual([true, true]);
  });

  test('falder et valgt faktum bort, fjernes netop det, og Flyt lukkes med besked om den tabte tekst', async () => {
    await aabnUdfyldtFlyt();
    mocks.brug.mockImplementation(async (id: string) => brugAf(id, [1]));
    await fortrydOgVent();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(valgte()).toEqual([true]);
    expect(screen.getByText('1 valgt begivenhed står ikke længere på stedet og er taget ud af valget. »Flyt valgte til…« er lukket.')).toBeTruthy();
    expect(screen.getByText(/Flyt fra Eksempelrup: Eksempelrup kirke/)).toBeTruthy();
  });

  test('kan »Brugt af« ikke hentes efter fortrydelsen, kan intet ubekræftet flyttes', async () => {
    await aabnUdfyldtFlyt();
    mocks.brug.mockRejectedValueOnce(new Error('Eksempelfejl'));
    await fortrydOgVent();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(valgte()).toEqual([false, false]);
    expect(screen.queryByRole('button', { name: 'Flyt valgte til…' })).toBeNull();
    expect(screen.getByText('Stedets »Brugt af« kunne ikke hentes, så valget er ryddet. »Flyt valgte til…« er lukket.')).toBeTruthy();
  });

  test('»Hent igen« beskærer valget til det, der stadig står på stedet', async () => {
    await vis();
    await placer();
    await raekke('Eksempelrup');
    await vaelgFakta();
    mocks.liste.mockRejectedValueOnce(new Error('Eksempelfejl'));
    await fortrydOgVent();
    mocks.brug.mockImplementation(async (id: string) => brugAf(id, [1]));
    fireEvent.click(screen.getByRole('button', { name: 'Hent igen' }));
    expect(await screen.findByText('1 valgt begivenhed står ikke længere på stedet og er taget ud af valget.')).toBeTruthy();
    await waitFor(() => expect(valgte()).toEqual([true]));
  });

  test('skift af sted rydder stadig afkrydsningerne', async () => {
    await vis();
    await raekke('Eksempelrup');
    await vaelgFakta();
    await raekke('Eksempelby');
    await raekke('Eksempelrup');
    await waitFor(() => expect(valgte()).toEqual([false, false]));
  });

  test.each(['en navneformskladde', 'en udfyldt Flyt'])('efter en rigtig flytning A→B spørger »Fortryd« ved %s på B', async (hvad) => {
    eget = { ...eget, handling: 'sted_flyt_fakta' };
    svar.red_flyt_fakta_sted = ok({ flyttet: 1, navneform_id: 900031, slettet_relativt: [] });
    mocks.former.mockResolvedValue([{ id: '900031', navneform: 'Eksempelkirken', detalje: 'kor', antal_fakta: 2, detalje_redaktion: false, opslag: true, oprindelse: 'import' }]);
    await vis();
    await raekke('Eksempelby');
    await vaelgFakta();
    klik('Flyt valgte til…');
    const d = within(await screen.findByRole('dialog', { name: /^Flyt valgte/ }));
    skriv(d.getByLabelText('Mål'), 'Eksempelrup');
    fireEvent.click(await d.findByRole('option', { name: /^Eksempelrup/ }));
    await waitFor(() => expect(d.getByRole<HTMLButtonElement>('button', { name: 'Flyt' }).disabled).toBe(false));
    fireEvent.click(d.getByRole('button', { name: 'Flyt' }));
    await fortrydKnap();
    fireEvent.click(kvittering().getByRole('button', { name: 'Vis ›Eksempelrup‹' }));
    if (hvad === 'en navneformskladde') {
      fireEvent.click(await screen.findByRole('button', { name: 'Ret' }));
      skriv(screen.getByLabelText(/^Detalje \(vises/), 'tårnet');
    } else {
      await vaelgFakta();
      klik('Flyt valgte til…');
      skriv(within(await screen.findByRole('dialog', { name: /^Flyt valgte/ })).getByLabelText('Navneform (bogens ordlyd)'), 'Eksempelrup kirke');
    }
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Bliv');
    expect(kald('red_fortryd_change_set')).toEqual([]);
  });

  test('forsvinder det valgte sted ved fortrydelsen, bliver en udfyldt »Nyt sted« stående', async () => {
    eget = { ...eget, handling: 'sted_opret' };
    await vis();
    await placer('Eksempelrup');
    svar.red_fortryd_change_set = () => { steder = [A]; return { data: null, error: null }; };
    klik('+ Nyt sted');
    const nyt = within(screen.getByRole('dialog', { name: 'Nyt sted' }));
    skriv(nyt.getByLabelText('Navn'), 'Eksempelholm');
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(screen.queryByRole('button', { name: (n) => n.startsWith('Eksempelrup') })).toBeNull());
    await iRo();
    expect(screen.getByRole('dialog', { name: 'Nyt sted' })).toBeTruthy();
    expect(nyt.getByLabelText<HTMLInputElement>('Navn').value).toBe('Eksempelholm');
  });

  // B er omdøbt ved en fejl; fortrydelsen giver det gamle navn tilbage, mens Flyt står åben med det forkerte forudfyldt.
  const FEJLNAVN = 'Eksempelfejlnavn';
  const flytFraOmdoebt = async () => {
    eget = { ...eget, handling: 'sted_ret' };
    steder = [A, { ...B, navn: FEJLNAVN }];
    svar.red_fortryd_change_set = () => { steder = [A, B]; return { data: null, error: null }; };
    await vis();
    await placer(FEJLNAVN);
    await vaelgFakta();
    klik('Flyt valgte til…');
    const d = within(await screen.findByRole('dialog', { name: /^Flyt valgte/ }));
    expect(d.getByLabelText<HTMLInputElement>('Navneform (bogens ordlyd)').value).toBe(FEJLNAVN);
    return d;
  };
  const LUKKET = 'Stedet er ændret, så »Flyt valgte til…« er lukket.';

  test('er kildestedets navn fortrudt, lukkes Flyt med besked, og det fortrudte navn sendes ikke', async () => {
    await flytFraOmdoebt();
    await fortrydOgVent();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByText(LUKKET)).toBeTruthy();
    expect(valgte()).toEqual([true, true]);
    expect(kald('red_flyt_fakta_sted')).toEqual([]);
  });

  test('en udfyldt Flyt på et omdøbt sted spørger først og lukkes derefter med besked', async () => {
    const d = await flytFraOmdoebt();
    skriv(d.getByLabelText(/^Detalje \(vises/), 'tårnet');
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Forlad uden at gemme');
    await waitFor(() => expect(screen.getByText(LUKKET)).toBeTruthy());
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('tabt tekst fra en lukket dialog får ikke overskriften om et forsvundet sted', async () => {
    await aabnUdfyldtFlyt();
    mocks.brug.mockImplementation(async (id: string) => brugAf(id, [1]));
    await fortrydOgVent();
    expect(screen.getByText('Dialogen blev lukket, så dette er ikke gemt:')).toBeTruthy();
    expect(screen.queryByText(/Stedet kunne ikke længere vises/)).toBeNull();
  });

  test.each([
    ['fejler registret, lukkes Flyt, fordi stedet ikke kan bekræftes', () => mocks.register.mockRejectedValueOnce(new Error('Eksempelfejl')),
      'Stedets oplysninger kunne ikke bekræftes, så »Flyt valgte til…« er lukket.', [true, true]],
    ['kaster genhentningen, ryddes valget, og Steder låses ikke', () => mocks.register.mockResolvedValueOnce(null), null, [false, false]],
  ])('%s', async (_navn, fejl, besked, efter) => {
    await aabnUdfyldtFlyt();
    vi.spyOn(console, 'warn').mockImplementationOnce(() => {});
    fejl();
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    if (besked) expect(screen.getByText(besked)).toBeTruthy();
    await waitFor(() => expect(valgte()).toEqual(efter));
    // Efter et kast står ruden som ved en fejlet genhentning: »Hent igen« giver den fri.
    if (!besked) fireEvent.click(await screen.findByRole('button', { name: 'Hent igen' }));
    await waitFor(() => expect(boksene()[0].disabled).toBe(false));
  });

  // »Læg sammen«: C får et punkt (kvitteringen), mens dialogen åbnes fra A (9 henvisninger) med B (5) som mål; systemet vender.
  const C = sted('900003', 'Eksempelholm');
  const LUKKET_SAMMEN = '»Læg sammen« er lukket efter fortrydelsen. Åbn den igen for at se et nyt forslag.';
  const antal = (a: number, b: number) => mocks.brug.mockImplementation(async (id: string) =>
    brugAf(id, Array.from({ length: id === A.id ? a : id === B.id ? b : 0 }, (_, i) => i + 1)));
  const aabnSammenFraA = async () => {
    await raekke(steder[0].navn!);
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
    klik('Læg sammen…');
    const d = within(await screen.findByRole('dialog', { name: /^Læg ›/ }));
    skriv(d.getByLabelText('Mål'), 'Eksempelrup');
    fireEvent.click(await d.findByRole('option', { name: /^Eksempelrup/ }));
    await waitFor(() => expect(d.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' }).disabled).toBe(false));
    return d;
  };
  const sammenKlar = async (handling: string, navnA = 'Eksempelby') => {
    eget = { ...eget, handling };
    steder = [{ ...A, navn: navnA }, B, C];
    antal(9, 5);
    svar.red_sammenlaeg_sted = () => ({ data: null, error: { message: 'Eksempelfejl' } });
    await vis();
    await placer('Eksempelholm');
    const d = await aabnSammenFraA();
    expect(await d.findByText(/er valgt som mål/)).toBeTruthy();
    await waitFor(() => expect(d.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' }).disabled).toBe(false));
    return d;
  };
  const sendtePar = () => kald('red_sammenlaeg_sted').map((a) => [a.p_fra, a.p_til]);
  // Fortryder (og bekræfter et eventuelt spørgsmål); står dialogen der stadig bagefter, trykkes »Læg sammen«.
  const fortrydOgLaegSammen = async () => {
    fireEvent.click(await fortrydKnap());
    if (ugemt()) klik('Forlad uden at gemme');
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await iRo();
    const d = screen.queryByRole('dialog', { name: /^Læg ›/ });
    if (d) {
      const knap = within(d).getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' });
      await waitFor(() => expect(knap.disabled).toBe(false));
      fireEvent.click(knap);
      await iRo();
    }
  };

  test('»Læg sammen« efter en fortrydelse, der kun ændrer antallet i »Brugt af«: intet sendes, og genåbning giver den nye retning', async () => {
    await sammenKlar('sted_flyt_fakta');
    svar.red_fortryd_change_set = () => { antal(1, 5); return { data: null, error: null }; };
    await fortrydOgLaegSammen();
    expect(sendtePar()).toEqual([]);
    expect(screen.getByText(LUKKET_SAMMEN)).toBeTruthy();
    const d = await aabnSammenFraA();
    await iRo();
    fireEvent.click(d.getByRole('button', { name: 'Læg sammen' }));
    await waitFor(() => expect(sendtePar()).toEqual([[Number(A.id), Number(B.id)]]));
  });

  test('»Læg sammen« med skrevet detalje efter et fortrudt navn: intet sendes, og genåbning giver retningen af de nye data', async () => {
    const foer = await sammenKlar('sted_ret', 'Eksempelfejlnavn');
    skriv(foer.getByLabelText(/^Detalje \(vises/), 'tårnet');
    svar.red_fortryd_change_set = () => { steder = [A, B, C]; return { data: null, error: null }; };
    await fortrydOgLaegSammen();
    expect(sendtePar()).toEqual([]);
    const d = await aabnSammenFraA();
    expect(await d.findByText(/er valgt som mål/)).toBeTruthy();
    await waitFor(() => expect(d.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen' }).disabled).toBe(false));
    expect(d.getByLabelText<HTMLInputElement>(/^Detalje \(vises/).value).toBe('');
    fireEvent.click(d.getByRole('button', { name: 'Læg sammen' }));
    await waitFor(() => expect(sendtePar()).toEqual([[Number(B.id), Number(A.id)]]));
  });

  // Alt, redaktøren kan have valgt eller skrevet i dialogen, ikke kun dens tekst.
  const indhold = () => {
    const d = screen.getByRole('dialog', { name: /^Læg ›/ });
    return { tekst: d.textContent, felter: [...d.querySelectorAll('input')].map((i) => (i.type === 'checkbox' ? i.checked : i.value)) };
  };

  test.each([
    ['en skrevet detalje', (d: ReturnType<typeof within>) => skriv(d.getByLabelText(/^Detalje \(vises/), 'tårnet')],
    ['et fjernet flueben', (d: ReturnType<typeof within>) => fireEvent.click(d.getByRole('checkbox', { name: /^Importen må genkende/ }))],
    ['»Byt om«', (d: ReturnType<typeof within>) => fireEvent.click(d.getByRole('button', { name: 'Byt om' }))],
    ['et valgt mål', () => {}],
    ['kun et fjernet flueben', (d: ReturnType<typeof within>) => {
      fireEvent.click(d.getByRole('checkbox', { name: /^Importen må genkende/ }));
      fireEvent.click(d.getByRole('button', { name: 'Ryd valg' }));
    }],
  ])('»Læg sammen« med %s: »Fortryd« spørger, og »Bliv« lader alt stå', async (_navn, udfyld) => {
    const d = await sammenKlar('sted_flyt_fakta');
    udfyld(d);
    await iRo(); // forhåndsvisningen må være færdig, før dialogens indhold aflæses
    const foer = indhold();
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Bliv');
    await iRo();
    expect(kald('red_fortryd_change_set')).toEqual([]);
    expect(indhold()).toEqual(foer);
  });

  test('en urørt »Læg sammen« lukkes uden spørgsmål', async () => {
    eget = { ...eget, handling: 'sted_flyt_fakta' };
    await vis();
    await placer('Eksempelrup');
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
    klik('Læg sammen…');
    await screen.findByRole('dialog', { name: /^Læg ›/ });
    fireEvent.click(await fortrydKnap());
    expect(ugemt()).toBeNull();
    await waitFor(() => expect(screen.getByText(LUKKET_SAMMEN)).toBeTruthy());
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  // Panelets egen »Fortryd« på B, mens to begivenheder er valgt.
  const panelFortryd = async () => {
    fireEvent.click(screen.getByText('Historik', { selector: 'summary' }));
    const panel = screen.getByText('Historik', { selector: 'summary' }).closest('details')!;
    await waitFor(() => expect(within(panel).getAllByTestId('historik-raekke').length).toBeGreaterThan(1));
    fireEvent.click(within(within(panel).getAllByTestId('historik-raekke')[1]).getByRole('button', { name: 'Fortryd' }));
  };

  test('tabt tekst fra en lukket dialog og fra et forsvundet sted får hver sin overskrift', async () => {
    await aabnUdfyldtFlyt();
    mocks.brug.mockImplementation(async (id: string) => brugAf(id, [1]));
    await fortrydOgVent();
    skriv(koord(), '55.7, 10.8');
    svar.red_fortryd_change_set = () => { steder = [A]; return { data: null, error: null }; };
    await panelFortryd();
    if (ugemt()) klik('Forlad uden at gemme');
    const vaek = await screen.findByText(/Stedet kunne ikke længere vises/);
    const lukket = screen.getByText(/Dialogen blev lukket/);
    expect(lukket.textContent).toContain('Flyt fra Eksempelrup');
    expect(lukket.textContent).not.toContain('55.7');
    expect(vaek.textContent).toContain('55.7');
    expect(vaek.textContent).not.toContain('Flyt fra');
  });

  test('skiftes der sted under genhentningen, får det nye sted ingen besked om det gamles valg', async () => {
    await vis();
    await placer();
    await raekke('Eksempelrup');
    await vaelgFakta();
    let slip!: () => void;
    const venter = new Promise<void>((r) => { slip = r; });
    mocks.liste.mockImplementationOnce(async () => { await venter; return { steder, godser: [] }; });
    const foer = mocks.liste.mock.calls.length;
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(mocks.liste.mock.calls.length).toBe(foer + 1));
    await raekke('Eksempelby');
    await act(async () => { slip(); });
    await iRo();
    expect(screen.queryByText(/står ikke længere på stedet/)).toBeNull();
  });

  // Oprettelsen af B fortrydes, mens en dialog har B valgt som forælder.
  const FORAELDER_VAEK = 'Den valgte forælder findes ikke længere og er fjernet.';
  const vaelgForaelderB = async (d: ReturnType<typeof within>) => {
    skriv(d.getByRole('combobox', { name: 'Forælder' }), 'Eksempelrup');
    fireEvent.click(await d.findByRole('option', { name: /^Eksempelrup/ }));
  };
  const bOprettet = async () => {
    eget = { ...eget, handling: 'sted_opret' };
    await vis();
    await placer('Eksempelrup');
    svar.red_fortryd_change_set = () => { steder = [A]; return { data: null, error: null }; };
  };

  test.each([['Nyt sted', '+ Nyt sted'], ['Ret navn', 'Ret navn…']])(
    'fjerner fortrydelsen den valgte forælder, ryddes den i »%s« med besked', async (titel, knap) => {
      await bOprettet();
      if (titel === 'Ret navn') await raekke('Eksempelby');
      await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: knap }).disabled).toBe(false));
      klik(knap);
      const d = within(await screen.findByRole('dialog', { name: titel }));
      skriv(d.getByLabelText('Navn'), 'Eksempelholm');
      await vaelgForaelderB(d);
      fireEvent.click(await fortrydKnap());
      expect(await d.findByText(titel === 'Nyt sted' ? FORAELDER_VAEK
        : 'Den valgte forælder findes ikke længere, så valget er taget tilbage.')).toBeTruthy();
      expect(d.queryByRole('button', { name: 'Ryd valg' })).toBeNull();
      expect(d.getByLabelText<HTMLInputElement>('Navn').value).toBe('Eksempelholm');
    });

  test('»Fortryd« spørger, før en udfyldt Flyt på det ændrede sted', async () => {
    await vis();
    await placer('Eksempelrup');
    await vaelgFakta();
    klik('Flyt valgte til…');
    const d = within(await screen.findByRole('dialog', { name: /^Flyt valgte/ }));
    skriv(d.getByLabelText('Navneform (bogens ordlyd)'), 'Eksempelrup kirke');
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Bliv');
    expect(kald('red_fortryd_change_set')).toEqual([]);
    expect(d.getByLabelText<HTMLInputElement>('Navneform (bogens ordlyd)').value).toBe('Eksempelrup kirke');
  });

  test('»Se historik« lukker en urørt »Ret navn« fra et andet sted, og den dukker ikke op igen', async () => {
    await vis();
    await placer();
    await raekke('Eksempelrup');
    await aabnRetNavn();
    fireEvent.click(kvittering().getByRole('button', { name: 'Se historik' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    await raekke('Eksempelrup');
    await iRo();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  // Kvitteringen er for et punkt på B; handlingen sættes til den, der ville ændre navnet.
  const omdoebVedFortryd = async () => {
    eget = { ...eget, handling: 'sted_ret' };
    await vis();
    await placer('Eksempelrup');
    svar.red_fortryd_change_set = () => { steder = [A, { ...B, navn: 'Eksempelrup Gamle' }]; return { data: null, error: null }; };
    return aabnRetNavn();
  };

  test('»Fortryd« lukker en urørt »Ret navn«, når stedets navn er ændret', async () => {
    await omdoebVedFortryd();
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  test('»Fortryd« spørger ved en udfyldt »Ret navn«', async () => {
    const d = await omdoebVedFortryd();
    skriv(d.getByLabelText('Navn'), 'Eksempelrup Ny');
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Bliv');
    expect(kald('red_fortryd_change_set')).toEqual([]);
    expect(d.getByLabelText<HTMLInputElement>('Navn').value).toBe('Eksempelrup Ny');
  });

  test.each(['sted_flyt_fakta', 'sted_sammenlaeg', 'sted_navneform_detalje'])('»Fortryd« af %s spørger ved en navneformskladde på stedet', async (handling) => {
    eget = { ...eget, handling };
    mocks.former.mockResolvedValue([{ id: '900031', navneform: 'Eksempelkirken', detalje: 'kor', antal_fakta: 2, detalje_redaktion: false, opslag: true, oprindelse: 'import' }]);
    await vis();
    await placer('Eksempelrup');
    fireEvent.click(await screen.findByRole('button', { name: 'Ret' }));
    const felt = screen.getByLabelText<HTMLInputElement>(/^Detalje \(vises/);
    skriv(felt, 'tårnet');
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Bliv');
    expect(kald('red_fortryd_change_set')).toEqual([]);
    expect(felt.value).toBe('tårnet');
  });

  test('fortrydes en oprettelse, mens der skrives på det nye sted, spørges der først', async () => {
    eget = { ...eget, handling: 'sted_opret' };
    const NY = sted('900003', 'Eksempelholm');
    svar.red_opret_sted = () => { steder = [A, B, NY]; return { data: { id: 900003, ny: true }, error: null }; };
    await vis();
    await screen.findByRole('button', { name: (n) => n.startsWith('Eksempelby') });
    klik('+ Nyt sted');
    skriv(screen.getByLabelText('Navn'), 'Eksempelholm');
    fireEvent.click(within(screen.getByRole('dialog', { name: 'Nyt sted' })).getByRole('button', { name: 'Gem' }));
    await fortrydKnap();
    skriv(await screen.findByLabelText(/^Koordinat/), '55.6, 10.7');
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Bliv');
    expect(kald('red_fortryd_change_set')).toEqual([]);
    expect(koord().value).toBe('55.6, 10.7');
    expect(ugemteFormularer().map((f) => f.noegle)).toEqual(['kort:placering:sted:900003']);
    svar.red_fortryd_change_set = () => { steder = [A, B]; return { data: null, error: null }; };
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Forlad uden at gemme');
    await screen.findByText('Posten findes ikke længere: oprettelsen er fortrudt.');
    expect(raekken('Eksempelholm')).toBeNull();
    expect(kald('red_fortryd_change_set')).toHaveLength(1);
  });

  test('fortrydes samme sæt fra stedets panel, siger kvitteringen det', async () => {
    await vis();
    await placer();
    await fortrydKnap();
    fireEvent.click(screen.getByText('Historik', { selector: 'summary' }));
    const panel = screen.getByText('Historik', { selector: 'summary' }).closest('details')!;
    await waitFor(() => expect(within(panel).getAllByRole('button', { name: 'Fortryd' }).length).toBeGreaterThan(0));
    const raekker = within(panel).getAllByTestId('historik-raekke');
    fireEvent.click(within(raekker[1]).getByRole('button', { name: 'Fortryd' }));
    await waitFor(() => expect(kvittering().getByTestId('kvittering-tekst').textContent).toBe('Fortrudt: Sted placeret på kortet'));
    expect(kald('red_fortryd_change_set')).toMatchObject([{ p_change_set_id: EGET }]);
  });

  test('flytning: én kvittering med linjer og »Fortryd«; »Vis ›X‹« spørger ved ugemt tekst', async () => {
    eget = { ...eget, handling: 'sted_flyt_fakta' };
    svar.red_flyt_fakta_sted = ok({ flyttet: 1, navneform_id: 900031, slettet_relativt: [] });
    await vis();
    await raekke('Eksempelby');
    fireEvent.click(await screen.findByRole('button', { name: 'Vælg alle viste (højst 200)' }));
    klik('Flyt valgte til…');
    const d = within(await screen.findByRole('dialog', { name: /^Flyt valgte/ }));
    skriv(d.getByLabelText('Mål'), 'Eksempelrup');
    fireEvent.click(await d.findByRole('option', { name: /^Eksempelrup/ }));
    const flyt = d.getByRole<HTMLButtonElement>('button', { name: 'Flyt' });
    await waitFor(() => expect(flyt.disabled).toBe(false));
    fireEvent.click(flyt);
    await fortrydKnap();
    expect(document.querySelectorAll('[data-kvittering]')).toHaveLength(1);
    expect(kvittering().getByText('Ændring i ›Eksempelrup‹')).toBeTruthy();
    expect(kvittering().getByText('2 begivenheder har nu ingen præcisering')).toBeTruthy();
    expect(kald('red_min_handling')).toEqual([{ p_noegle: noegleFor('red_flyt_fakta_sted') }]);
    await raekke('Eksempelby');
    skriv(koord(), '55.7, 10.8');
    fireEvent.click(kvittering().getByRole('button', { name: 'Vis ›Eksempelrup‹' }));
    await findUgemt();
    klik('Bliv');
    expect(koord().value).toBe('55.7, 10.8');
    expect(kald('hist_for_subjekt')).toEqual([]);
  });

  test('»Fortryd« spørger også, før Flyt-dialogen lukkes, når kvitteringen intet sted har', async () => {
    eget = { ...eget, handling: 'sted_opret' };
    svar.red_opret_sted = ok({ uventet: true });
    await vis();
    await screen.findByRole('button', { name: (n) => n.startsWith('Eksempelby') });
    klik('+ Nyt sted');
    const nyt = within(screen.getByRole('dialog', { name: 'Nyt sted' }));
    skriv(nyt.getByLabelText('Navn'), 'Eksempelholm');
    fireEvent.click(nyt.getByRole('button', { name: 'Gem' }));
    await fortrydKnap();
    expect(kvittering().queryByRole('button', { name: 'Se historik' })).toBeNull();
    fireEvent.click(nyt.getByRole('button', { name: 'Annullér' }));
    if (ugemt()) klik('Forlad uden at gemme');
    await raekke('Eksempelrup');
    fireEvent.click(await screen.findByRole('button', { name: 'Vælg alle viste (højst 200)' }));
    klik('Flyt valgte til…');
    const d = within(await screen.findByRole('dialog', { name: /^Flyt valgte/ }));
    skriv(d.getByLabelText('Navneform (bogens ordlyd)'), 'Eksempelrup kirke');
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Bliv');
    expect(kald('red_fortryd_change_set')).toEqual([]);
    expect(d.getByLabelText<HTMLInputElement>('Navneform (bogens ordlyd)').value).toBe('Eksempelrup kirke');
  });

  test('fejler opslaget, er ændringen stadig gemt: kvitteringen har »Se historik« og ingen »Fortryd«', async () => {
    svar.red_min_handling = () => ({ data: null, error: { message: 'Eksempelfejl i opslaget' } });
    vi.spyOn(console, 'warn').mockImplementationOnce(() => {});
    await vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    klik('Gem');
    await waitFor(() => expect(kald('red_min_handling')).toHaveLength(1));
    await iRo();
    expect(kvittering().getByTestId('kvittering-tekst').textContent).toBe('Sted placeret på kortet');
    expect(kvittering().getByRole('button', { name: 'Se historik' })).toBeTruthy();
    expect(kvittering().queryByRole('button', { name: 'Fortryd' })).toBeNull();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('i øvetilstand vises kun Steders egen øvebesked, ingen kvittering', async () => {
    render(<Redaktion />);
    await slaaOevetilstandTil();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    klik('Gem');
    await screen.findByText(/^Øvetilstand: ville/);
    expect(document.querySelector('[data-testid="kvittering-tekst"]')).toBeNull();
  });

  // --- Låsen: enhver fortrydelse uden for Steders eget panel ---
  const nytSted = () => screen.getByRole<HTMLButtonElement>('button', { name: '+ Nyt sted' });
  const laastIndtil = () => {
    let slip!: (v: unknown) => void;
    svar.red_fortryd_change_set = () => new Promise((r) => { slip = r; });
    return async (udfald: () => unknown = ok()) => {
      await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
      await act(async () => { slip(udfald()); });
    };
  };
  const tabtSvar = { data: null, error: { message: 'Failed to fetch' }, status: 0 };
  const PERSONER = [{ id: '900021', navn: 'Eksempel Eksempelsen', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }];
  // Fortrydelsen fra personsidens egen historik.
  const fortrydPaaPersonen = async () => {
    fireEvent.click(within((await screen.findAllByTestId('historik-raekke'))[1]).getByRole('button', { name: 'Fortryd' }));
    if (screen.queryByRole('dialog', { name: 'Fortryd ændringen?' })) klik(/^Fortryd hele ændringen$|^Fortryd$/);
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
  };
  const visPerson = async () => {
    window.history.pushState(null, '', '/redaktion/person/900021');
    mocks.personer.mockResolvedValue(PERSONER);
    await vis();
  };
  const tilSteder = async () => {
    fireEvent.click(screen.getByText('Steder'));
    await screen.findByRole('button', { name: '+ Nyt sted' });
  };
  // »Skift sted« på en person: kvitteringen hører til personen og følger med over i Steder.
  const skiftStedOgGaaTilSteder = async () => {
    eget = { ...eget, handling: 'sted_flyt_fakta' };
    svar.red_flyt_fakta_sted = ok({ flyttet: 1, navneform_id: null, slettet_relativt: [] });
    await visPerson();
    fireEvent.click(await screen.findByText('1 oplysning'));
    klik('Skift sted');
    const d = within(await screen.findByRole('dialog'));
    fireEvent.change(await d.findByPlaceholderText('Søg på navn'), { target: { value: 'Eksempelrup' } });
    fireEvent.click(d.getByRole('option', { name: /^Eksempelrup/ }));
    await waitFor(() => expect(d.getByRole<HTMLButtonElement>('button', { name: 'Skift sted' }).disabled).toBe(false));
    fireEvent.click(d.getByRole('button', { name: 'Skift sted' }));
    await fortrydKnap();
    await tilSteder();
  };

  test('fortrydes »Skift sted« fra Steder, kan »Læg sammen« intet sende, før de nye data er hentet', async () => {
    antal(9, 5);
    await skiftStedOgGaaTilSteder();
    await aabnSammenFraA();
    const slip = laastIndtil();
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Forlad uden at gemme');
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    const d = within(screen.getByRole('dialog', { name: /^Læg ›/ }));
    skriv(d.getByLabelText('Mål'), 'Eksempelrup');
    fireEvent.click(await d.findByRole('option', { name: /^Eksempelrup/ }));
    await iRo();
    antal(1, 5); // databasen har udført fortrydelsen, men svaret er undervejs
    fireEvent.click(d.getByRole('button', { name: 'Læg sammen' }));
    await iRo();
    expect(sendtePar()).toEqual([]);
    await slip();
    expect(await screen.findByText(LUKKET_SAMMEN)).toBeTruthy();
    const ny = await aabnSammenFraA();
    await iRo();
    fireEvent.click(ny.getByRole('button', { name: 'Læg sammen' }));
    await waitFor(() => expect(sendtePar()).toEqual([[Number(A.id), Number(B.id)]]));
  });

  test('en kvittering uden post låser også Steder', async () => {
    eget = { ...eget, handling: 'sted_opret' };
    svar.red_opret_sted = ok({ uventet: true });
    await vis();
    await screen.findByRole('button', { name: (n) => n.startsWith('Eksempelby') });
    klik('+ Nyt sted');
    const nyt = within(screen.getByRole('dialog', { name: 'Nyt sted' }));
    skriv(nyt.getByLabelText('Navn'), 'Eksempelholm');
    fireEvent.click(nyt.getByRole('button', { name: 'Gem' }));
    await fortrydKnap();
    fireEvent.click(nyt.getByRole('button', { name: 'Annullér' }));
    const slip = laastIndtil();
    fireEvent.click(await fortrydKnap());
    expect(nytSted().disabled).toBe(true);
    await slip();
    await waitFor(() => expect(nytSted().disabled).toBe(false));
  });

  test.each([
    ['konflikt', () => ({ data: null, error: { message: 'Fortrydelsen er afvist: nyere ændringer rører samme data. Brug force.' } })],
    ['fejl', () => ({ data: null, error: { message: 'Eksempelfejl' } })],
    ['kast', () => Promise.reject(new Error('Eksempelkast'))],
  ])('en klar afvisning (%s) giver Steder fri igen og lader »Læg sammen« og listen være', async (_navn, udfald) => {
    await skiftStedOgGaaTilSteder();
    await raekke('Eksempelby');
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
    klik('Læg sammen…');
    const hentet = mocks.liste.mock.calls.length;
    const slip = laastIndtil();
    fireEvent.click(await fortrydKnap());
    expect(nytSted().disabled).toBe(true);
    await slip(udfald);
    await waitFor(() => expect(nytSted().disabled).toBe(false));
    await iRo();
    expect(screen.getByRole('dialog', { name: /^Læg ›/ })).toBeTruthy();
    expect(mocks.liste.mock.calls.length).toBe(hentet);
  });

  test('sideskift under fortrydelsen: Steder er stadig låst ved tilbagekomst og fri efter svaret', async () => {
    await vis();
    await placer();
    const slip = laastIndtil();
    fireEvent.click(await fortrydKnap());
    vaelgUnderMere('Feed-styring');
    await waitFor(() => expect(window.location.pathname).not.toBe('/redaktion/steder'));
    await tilSteder();
    await raekke('Eksempelby');
    await iRo();
    expect(nytSted().disabled).toBe(true);
    expect(koord().disabled).toBe(true);
    expect(gemKnap().disabled).toBe(true);
    await slip();
    await waitFor(() => expect(nytSted().disabled).toBe(false));
  });

  test('en fortrydelse fra personsiden venter ikke på en skrivning i Steder, men låser ruden, når man går derhen', async () => {
    let gemt!: (v: unknown) => void;
    svar.red_placer_sted = () => new Promise((r) => { gemt = r; });
    mocks.personer.mockResolvedValue(PERSONER);
    await vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    klik('Gem');
    await waitFor(() => expect(kald('red_placer_sted')).toHaveLength(1));
    // Under rudens egen skrivning findes der ingen kvittering, og dermed ingen fortrydelse udefra.
    expect(kvittering().queryByRole('button', { name: 'Fortryd' })).toBeNull();
    act(() => { window.history.pushState(null, '', '/redaktion/person/900021'); window.dispatchEvent(new PopStateEvent('popstate')); });
    if (ugemt()) klik('Forlad uden at gemme');
    const slip = laastIndtil();
    await fortrydPaaPersonen();
    await tilSteder();
    await act(async () => { gemt({ data: null, error: null }); });
    await iRo();
    expect(nytSted().disabled).toBe(true); // skrivningen er færdig, men fortrydelsen er stadig undervejs
    await slip();
    await waitFor(() => expect(nytSted().disabled).toBe(false));
  });

  test('fra personsidens historik: Steders panel, »Læg sammen« og »Ret navn« er spærret, til de nye data er hentet', async () => {
    await visPerson();
    const slip = laastIndtil();
    await fortrydPaaPersonen();
    await tilSteder();
    await raekke('Eksempelby');
    await iRo();
    const panel = within(screen.getByText('Historik', { selector: 'summary' }).closest('details')!);
    const spaerret = () => [nytSted(), screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }),
      screen.getByRole<HTMLButtonElement>('button', { name: 'Ret navn…' }), panel.getAllByRole<HTMLButtonElement>('button', { name: 'Fortryd' })[0]].map((k) => k.disabled);
    expect(spaerret()).toEqual([true, true, true, true]);
    let hentet!: () => void;
    const venter = new Promise<void>((r) => { hentet = r; });
    mocks.liste.mockImplementation(async () => { await venter; return { steder, godser: [] }; });
    await slip();
    await iRo();
    expect(spaerret()).toEqual([true, true, true, true]);
    await act(async () => { hentet(); });
    await waitFor(() => expect(spaerret()).toEqual([false, false, false, false]));
  });

  test('»Fortryd sletning« af en person låser Steder, til svaret er kommet', async () => {
    window.history.pushState(null, '', '/redaktion/slettede-personer');
    mocks.slettede.mockResolvedValue([{ changeSetId: '900103', personId: '900022', navn: 'Eksempel Slettet', slettetNaar: '2026-01-02T10:00:00Z', actorNavn: null }]);
    await vis();
    await screen.findByText('Eksempel Slettet');
    const slip = laastIndtil();
    klik(/^Fortryd sletning/);
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await tilSteder();
    await iRo();
    expect(nytSted().disabled).toBe(true);
    await slip();
    await waitFor(() => expect(nytSted().disabled).toBe(false));
  });

  // --- Uklart udfald: svaret gik tabt, og opslaget fejler ---
  test('uklart udfald: Steder henter igen, »Læg sammen« lukkes, og intet uden for Steder røres', async () => {
    await skiftStedOgGaaTilSteder();
    await raekke('Eksempelby');
    await waitFor(() => expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Læg sammen…' }).disabled).toBe(false));
    klik('Læg sammen…');
    await screen.findByRole('dialog', { name: /^Læg ›/ });
    svar.red_fortryd_change_set = () => tabtSvar;
    svar.red_min_handling = () => ({ data: null, error: { message: 'Eksempelfejl i opslaget' } });
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    const hentet = mocks.liste.mock.calls.length;
    const evidens = mocks.evidens.mock.calls.length;
    fireEvent.click(await fortrydKnap());
    expect(await screen.findByText(/Vi fik intet svar/)).toBeTruthy();
    await waitFor(() => expect(screen.getByText(LUKKET_SAMMEN)).toBeTruthy());
    expect(screen.queryByRole('dialog', { name: /^Læg ›/ })).toBeNull();
    expect(mocks.liste.mock.calls.length).toBe(hentet + 1);
    expect(mocks.evidens.mock.calls.length).toBe(evidens);
    await waitFor(() => expect(nytSted().disabled).toBe(false));
  });

  test('uklart udfald fra stedets eget panel: ruden henter igen', async () => {
    await vis();
    await raekke('Eksempelby');
    svar.red_fortryd_change_set = () => { steder = [{ ...A, navn: 'Eksempelnavn' }, B]; return tabtSvar; };
    svar.red_min_handling = () => ({ data: null, error: { message: 'Eksempelfejl i opslaget' } });
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    const hentet = mocks.liste.mock.calls.length;
    await panelFortryd();
    expect(await screen.findByText(/Vi fik intet svar/)).toBeTruthy();
    await waitFor(() => expect(raekken('Eksempelnavn')).toBeTruthy());
    await waitFor(() => expect(nytSted().disabled).toBe(false));
    expect(mocks.liste.mock.calls.length).toBe(hentet + 1);
  });

  // --- Udfaldet af rudens egen skrivning ---
  test('går svaret på en sammenlægning tabt, lukkes dialogen, kvitteringen siger, at den er gemt, og ingen fortrydelse kan lukke den imens', async () => {
    const knap = await (async () => { await vis(); await placer('Eksempelrup'); return aabnSammenlaeg(); })();
    let slip!: (v: unknown) => void;
    svar.red_sammenlaeg_sted = () => new Promise((r) => { slip = r; });
    fireEvent.click(knap);
    await waitFor(() => expect(sendtePar()).toHaveLength(1));
    expect(kvittering().queryByRole('button', { name: 'Fortryd' })).toBeNull();
    steder = [B];
    await act(async () => { slip(tabtSvar); });
    await waitFor(() => expect(screen.queryByRole('dialog', { name: /^Læg ›/ })).toBeNull());
    expect(kvittering().getByText(/Svaret gik tabt undervejs, men ændringen er gemt/)).toBeTruthy();
    expect(raekken('Eksempelby')).toBeNull();
    expect(screen.queryByText(/så dette er ikke gemt/)).toBeNull();
    expect(sendtePar()).toHaveLength(1);
  });

  // --- B4: tabt svar på en skrivning i Steder ---
  const ukendt = () => { svar.red_min_handling = () => ({ data: { saet: [], antal: 0 }, error: null }); };
  test('et gods, der er placeret, men hvis svar gik tabt, kaldes gemt, aldrig »ikke gemt«, og godsets sted vælges', async () => {
    const GODS = { id: '900301', navn: 'Eksempelgård', slags: 'gård', sted_id: null, ejerforhold: 0, laast_7b: false };
    let godser = [GODS] as unknown[];
    mocks.liste.mockImplementation(async () => ({ steder, godser }));
    svar.red_placer_gods = () => { steder = [A, B, sted('900302', 'Eksempelgård', { lat: 55.1, lon: 10.2, godssted_for: ['900301'], godser: 1 })]; godser = []; return tabtSvar; };
    await vis();
    await raekke('Eksempelgård');
    skriv(koord(), '55.1, 10.2');
    klik('Gem');
    await waitFor(() => expect(kvittering().getByText(/Svaret gik tabt undervejs, men ændringen er gemt/)).toBeTruthy());
    expect(screen.queryByText(/ikke gemt/)).toBeNull();
    expect(ugemteFormularer()).toEqual([]);
    expect(kald('red_placer_gods')).toHaveLength(1);
    await waitFor(() => expect(screen.queryByText(/Vælg et sted eller et gods/)).toBeNull());
  });

  test('uklart udfald, men godset er placeret: teksten kaldes ikke »ikke gemt«', async () => {
    ukendt();
    mocks.liste.mockImplementation(async () => ({ steder, godser: steder.length > 2 ? [] : [{ id: '900301', navn: 'Eksempelgård', slags: 'gård', sted_id: null, ejerforhold: 0, laast_7b: false }] }));
    svar.red_placer_gods = () => { steder = [A, B, sted('900302', 'Eksempelgård', { lat: 55.1, lon: 10.2, godssted_for: ['900301'], godser: 1 })]; return tabtSvar; };
    await vis();
    await raekke('Eksempelgård');
    skriv(koord(), '55.1, 10.2');
    klik('Gem');
    expect(await screen.findByText(/Vi ved ikke, om dette er gemt/)).toBeTruthy();
    expect(screen.queryByText(/så dette er ikke gemt/)).toBeNull();
  });

  test('et nyt sted, der er gemt uden svar: dialogen lukker, så det ikke oprettes igen', async () => {
    svar.red_opret_sted = () => { steder = [A, B, sted('900003', 'Eksempelholm')]; return tabtSvar; };
    await vis();
    await waitFor(() => expect(nytSted().disabled).toBe(false));
    klik('+ Nyt sted');
    const d = within(await screen.findByRole('dialog', { name: 'Nyt sted' }));
    skriv(d.getByLabelText('Navn'), 'Eksempelholm');
    fireEvent.click(d.getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(screen.queryByRole('dialog', { name: 'Nyt sted' })).toBeNull());
    expect(screen.getByText(/Stedet er gemt, men svaret gik tabt/)).toBeTruthy();
    expect(ugemteFormularer()).toEqual([]);
  });

  test('et nyt sted med uklart udfald: dialogen og navnet bliver stående, og listen hentes igen', async () => {
    ukendt();
    svar.red_opret_sted = () => tabtSvar;
    await vis();
    await waitFor(() => expect(nytSted().disabled).toBe(false));
    klik('+ Nyt sted');
    const d = within(await screen.findByRole('dialog', { name: 'Nyt sted' }));
    skriv(d.getByLabelText('Navn'), 'Eksempelholm');
    const hentet = mocks.liste.mock.calls.length;
    fireEvent.click(d.getByRole('button', { name: 'Gem' }));
    expect(await d.findByText(/vi ved ikke, om ændringen er gemt/)).toBeTruthy();
    expect(d.getByLabelText<HTMLInputElement>('Navn').value).toBe('Eksempelholm');
    await waitFor(() => expect(mocks.liste.mock.calls.length).toBe(hentet + 1));
  });

  test('en sammenlægning med uklart udfald, der slog igennem: beskeden står, og teksten kaldes ikke »ikke gemt«', async () => {
    ukendt();
    await vis();
    const knap = await aabnSammenlaeg();
    svar.red_sammenlaeg_sted = () => { steder = [B]; return tabtSvar; };
    fireEvent.click(knap);
    await waitFor(() => expect(raekken('Eksempelby')).toBeNull());
    await waitFor(() => expect(screen.getByText(/vi ved ikke, om ændringen er gemt/)).toBeTruthy());
    expect(screen.queryByText(/så dette er ikke gemt/)).toBeNull();
  });

  test('er Steder åben og selv i gang, venter fortrydelsen, til ruden er færdig', async () => {
    await vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    mocks.liste.mockRejectedValueOnce(new Error('Eksempelfejl'));
    klik('Gem');
    const fortrydIgen = await fortrydKnap();
    let hentet!: () => void;
    const venter = new Promise<void>((r) => { hentet = r; });
    mocks.liste.mockImplementationOnce(async () => { await venter; return { steder, godser: [] }; });
    klik('Hent igen');
    fireEvent.click(fortrydIgen);
    await iRo();
    expect(kald('red_fortryd_change_set')).toEqual([]);
    await act(async () => { hentet(); });
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await waitFor(() => expect(nytSted().disabled).toBe(false));
  });

  test('stedregistrets »Prøv igen« kan ikke afløse en genhentning, der er i gang, så ruden låses op på gamle data', async () => {
    await vis();
    await placer();
    let hentet!: () => void;
    const venter = new Promise<void>((r) => { hentet = r; });
    mocks.liste.mockImplementationOnce(async () => { await venter; return { steder, godser: [] }; });
    mocks.register.mockRejectedValueOnce(new Error('Eksempelfejl'));
    fireEvent.click(await fortrydKnap());
    const igen = await screen.findByRole<HTMLButtonElement>('button', { name: 'Prøv igen' });
    expect(igen.disabled).toBe(true);
    await act(async () => { hentet(); });
    await waitFor(() => expect(igen.disabled).toBe(false));
  });

  test('kunne listen ikke hentes efter en fortrydelse, kan en åben »Ret navn« ikke gemme på de gamle data', async () => {
    await vis();
    await placer('Eksempelrup');
    const d = await aabnRetNavn();
    mocks.liste.mockRejectedValueOnce(new Error('Eksempelfejl'));
    fireEvent.click(await fortrydKnap());
    await screen.findByRole('button', { name: 'Hent igen' });
    await iRo();
    skriv(d.getByLabelText('Navn'), 'Eksempelrup Ny');
    fireEvent.click(d.getByRole('button', { name: 'Gem' }));
    await iRo();
    expect(kald('red_ret_sted')).toEqual([]);
    expect(d.getByRole<HTMLButtonElement>('button', { name: 'Gem' }).disabled).toBe(true);
    expect(d.getByLabelText<HTMLInputElement>('Navn').value).toBe('Eksempelrup Ny');
  });

  // --- »Slet sted« (#746): kvitteringen er den eneste vej tilbage ---
  const U = sted('900005', 'Eksempelmose', { fakta: 0 });
  const slettet = () => kald('red_slet_sted');
  const sletKlar = async () => {
    steder = [A, B, U];
    eget = { ...eget, operation: 'red_slet_sted', handling: 'red_slet_sted' };
    svar.red_slet_sted = () => { steder = [A, B]; return { data: { id: 900005, navneformer: 2 }, error: null }; };
    svar.red_fortryd_change_set = () => { steder = [A, B, U]; return { data: null, error: null }; };
    await vis();
    await raekke('Eksempelmose');
  };
  const spoergSlet = async () => {
    klik('Slet sted…');
    await screen.findByRole('dialog', { name: 'Slet Eksempelmose?' });
  };
  const slet = async () => {
    await sletKlar();
    await spoergSlet();
    klik('Slet sted');
    await fortrydKnap();
  };

  test('»Slet sted«: kvitteringen siger det, står ved valg af et andet sted og har intet »Se historik«', async () => {
    await slet();
    expect(kvittering().getByTestId('kvittering-tekst').textContent).toBe('Sted slettet');
    expect(kvittering().getByText('Stedet er slettet med 2 navneformer.')).toBeTruthy();
    expect(raekken('Eksempelmose')).toBeNull();
    expect(slettet()).toEqual([{ p_id: 900005 }]);
    expect(kald('red_min_handling')).toEqual([{ p_noegle: noegleFor('red_slet_sted') }]);
    await raekke('Eksempelrup');
    expect(kvittering().getByText('Stedet er slettet med 2 navneformer.')).toBeTruthy();
    expect(await fortrydKnap()).toBeTruthy();
    expect(kvittering().queryByRole('button', { name: 'Se historik' })).toBeNull();
    expect(kvittering().queryByRole('button', { name: /^Vis / })).toBeNull();
  });

  test('»Fortryd« efter »Slet sted« rammer sletningens sæt, låser Steder imens og henter stedet tilbage', async () => {
    await slet();
    await raekke('Eksempelrup');
    const slip = laastIndtil();
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    expect(kald('red_fortryd_change_set')[0]).toMatchObject({ p_change_set_id: EGET, p_force: false });
    expect(nytSted().disabled).toBe(true);
    steder = [A, B, U];
    await slip();
    await waitFor(() => expect(raekken('Eksempelmose')).toBeTruthy());
    await waitFor(() => expect(nytSted().disabled).toBe(false));
    expect(kvittering().getByTestId('kvittering-tekst').textContent).toBe('Fortrudt: Sted slettet');
    expect(screen.queryByText(/oprettelsen er fortrudt/)).toBeNull();
  });

  test('fejler »Fortryd« efter »Slet sted«, står kvitteringen stadig, så der kan prøves igen', async () => {
    await slet();
    const virker = svar.red_fortryd_change_set;
    svar.red_fortryd_change_set = () => ({ data: null, error: { message: 'Eksempelfejl' } });
    fireEvent.click(await fortrydKnap());
    await screen.findByRole('dialog', { name: 'Fortryd fejlede' });
    svar.red_fortryd_change_set = virker;
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(raekken('Eksempelmose')).toBeTruthy());
  });

  test('konflikt efter »Slet sted« henviser ikke til en historik, der ikke kan åbnes', async () => {
    await slet();
    svar.red_fortryd_change_set = () => ({ data: null, error: { message: 'Fortrydelsen er afvist: nyere ændringer rører samme data. Brug force.' } });
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(kvittering().getByTestId('kvittering-tekst').textContent)
      .toBe('Noget nyere rører det samme. Ændringen kan ikke fortrydes herfra.'));
    expect(kvittering().queryByRole('button', { name: 'Se historik' })).toBeNull();
  });

  test('går svaret på »Slet sted« tabt, efter at den er gemt, kan den stadig fortrydes', async () => {
    await sletKlar();
    svar.red_slet_sted = () => { steder = [A, B]; return tabtSvar; };
    await spoergSlet();
    klik('Slet sted');
    await fortrydKnap();
    expect(kvittering().getByTestId('kvittering-tekst').textContent).toContain('Sted slettet. Svaret gik tabt undervejs');
    expect(kvittering().getByText('Stedet er slettet.')).toBeTruthy();
    expect(raekken('Eksempelmose')).toBeNull();
  });

  test('uklart udfald af »Slet sted«: listen hentes igen, så det slettede sted ikke bliver stående', async () => {
    await sletKlar();
    svar.red_slet_sted = () => { steder = [A, B]; return tabtSvar; };
    svar.red_min_handling = () => ({ data: null, error: { message: 'Eksempelfejl i opslaget' } });
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    await spoergSlet();
    klik('Slet sted');
    expect(await screen.findByText(/Vi fik intet svar/)).toBeTruthy();
    await waitFor(() => expect(raekken('Eksempelmose')).toBeNull());
    expect(slettet()).toHaveLength(1);
  });

  test('spørgsmålet om »Slet sted« lukkes af en fortrydelse udefra, og intet slettes på de gamle data', async () => {
    steder = [A, B, U];
    svar.red_slet_sted = ok({ id: 900005, navneformer: 0 });
    await vis();
    await placer('Eksempelrup');
    const fortrydIgen = await fortrydKnap();
    await raekke('Eksempelmose');
    await spoergSlet();
    const knap = screen.getByRole('button', { name: 'Slet sted' });
    const slip = laastIndtil();
    fireEvent.click(fortrydIgen);
    fireEvent.click(knap);
    await iRo();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Slet sted…' }).disabled).toBe(true);
    // Fortrydelsen gav stedet et faktum tilbage: det er ikke længere ubrugt.
    steder = [A, B, { ...U, fakta: 1 }];
    await slip();
    await waitFor(() => expect(nytSted().disabled).toBe(false));
    expect(screen.queryByRole('button', { name: 'Slet sted…' })).toBeNull();
    expect(slettet()).toEqual([]);
  });

  test('»Slet sted« i øvetilstand sletter intet og siger det', async () => {
    await sletKlar();
    await slaaOevetilstandTil();
    await spoergSlet();
    klik('Slet sted');
    expect(await screen.findByText('Øvetilstand: ville slette et ubrugt sted. Intet er gemt.')).toBeTruthy();
    await iRo();
    expect(slettet()).toEqual([]);
    expect(raekken('Eksempelmose')).toBeTruthy();
    expect(kvittering().queryByRole('button', { name: 'Fortryd' })).toBeNull();
  });

  // --- Rettelsesrunde 1: uden historik må vejen tilbage ikke forsvinde ---
  const OEVET = 'Øvetilstand: ville fortryde ændringen. Intet er gemt.';
  const tekst = () => kvittering().getByTestId('kvittering-tekst').textContent;

  test('»Fortryd« i øvetilstand lader sletningens kvittering stå, så den kan fortrydes rigtigt bagefter', async () => {
    await slet();
    await slaaOevetilstandTil();
    for (let i = 0; i < 2; i++) {
      fireEvent.click(await fortrydKnap());
      await iRo();
      expect(tekst()).toBe('Sted slettet');
      expect(kvittering().getAllByText(OEVET)).toHaveLength(1);
    }
    expect(kvittering().getByText('Stedet er slettet med 2 navneformer.')).toBeTruthy();
    expect(kald('red_fortryd_change_set')).toEqual([]);
    klik('Slå fra');
    // Fejler den rigtige fortrydelse, står øvelsens »Intet er gemt« der ikke længere.
    const virker = svar.red_fortryd_change_set;
    svar.red_fortryd_change_set = () => ({ data: null, error: { message: 'Eksempelfejl' } });
    fireEvent.click(await fortrydKnap());
    await screen.findByRole('dialog', { name: 'Fortryd fejlede' });
    expect(kvittering().getByText('Stedet er slettet med 2 navneformer.')).toBeTruthy();
    expect(kvittering().queryByText(OEVET)).toBeNull();
    svar.red_fortryd_change_set = virker;
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(raekken('Eksempelmose')).toBeTruthy());
    expect(kald('red_fortryd_change_set').map((a) => a.p_change_set_id)).toEqual([EGET, EGET]);
    expect(tekst()).toBe('Fortrudt: Sted slettet');
    expect(kvittering().queryByText(OEVET)).toBeNull();
  });

  const opslagsfejl = () => ({ data: null, error: { message: 'Eksempelfejl i opslaget' } });
  const proevIgen = () => kvittering().findByRole<HTMLButtonElement>('button', { name: 'Prøv igen' });
  const IKKE_HENTET = 'Vi kunne ikke hente fortrydelsen.';
  const sletMedOpslag = async (opslag: () => unknown) => {
    await sletKlar();
    svar.red_min_handling = opslag;
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    await spoergSlet();
    klik('Slet sted');
    await waitFor(() => expect(tekst()).toBe('Sted slettet'));
  };

  test('fejler opslaget én gang efter »Slet sted«, prøves det igen af sig selv', async () => {
    let nr = 0;
    await sletMedOpslag(() => (nr++ === 0 ? opslagsfejl() : { data: { saet: [eget], antal: 1 }, error: null }));
    expect(await fortrydKnap()).toBeTruthy();
    expect(kald('red_min_handling')).toHaveLength(2);
    expect(kvittering().queryByText(IKKE_HENTET)).toBeNull();
  });

  test('fejler opslaget to gange efter »Slet sted«, kan det prøves igen på samme nøgle', async () => {
    await sletMedOpslag(opslagsfejl);
    fireEvent.click(await proevIgen());
    // Fejler det igen, kommer knappen igen; ændringen er stadig gemt, og der meldes ingen fejl.
    await waitFor(() => expect(kald('red_min_handling')).toHaveLength(3));
    await waitFor(async () => expect((await proevIgen()).disabled).toBe(false));
    expect(kvittering().getAllByText(IKKE_HENTET)).toHaveLength(1);
    expect(tekst()).toBe('Sted slettet');
    expect(screen.queryByRole('dialog')).toBeNull();
    svar.red_min_handling = () => ({ data: { saet: [eget], antal: 1 }, error: null });
    fireEvent.click(await proevIgen());
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(raekken('Eksempelmose')).toBeTruthy());
    const noegle = noegleFor('red_slet_sted');
    expect(kald('red_min_handling').map((a) => a.p_noegle)).toEqual([noegle, noegle, noegle, noegle]);
    expect(kvittering().queryByText(IKKE_HENTET)).toBeNull();
  });

  test('siger det nye opslag, at sættet ikke kan fortrydes, er der intet at prøve igen', async () => {
    await sletMedOpslag(opslagsfejl);
    svar.red_min_handling = () => ({ data: { saet: [], antal: 0 }, error: null });
    fireEvent.click(await proevIgen());
    await waitFor(() => expect(kvittering().queryByRole('button', { name: 'Prøv igen' })).toBeNull());
    await iRo();
    expect(kvittering().queryByText(IKKE_HENTET)).toBeNull();
    expect(kvittering().queryByRole('button', { name: 'Fortryd' })).toBeNull();
    expect(tekst()).toBe('Sted slettet');
  });

  test('et sent svar på »Prøv igen« rammer ikke en nyere kvittering', async () => {
    await sletMedOpslag(opslagsfejl);
    let sent!: (v: unknown) => void;
    svar.red_min_handling = () => new Promise((r) => { sent = r; });
    fireEvent.click(await proevIgen());
    svar.red_min_handling = () => ({ data: { saet: [], antal: 0 }, error: null });
    await raekke('Eksempelrup');
    skriv(koord(), '55.1, 10.2');
    klik('Gem');
    await waitFor(() => expect(tekst()).toBe('Sted placeret på kortet'));
    await act(async () => { sent({ data: { saet: [eget], antal: 1 }, error: null }); });
    await iRo();
    expect(kvittering().queryByRole('button', { name: 'Fortryd' })).toBeNull();
  });

  test('er arbejdsbordet lukket (logout, brugerskift), slås der ikke op igen', async () => {
    let foerste!: (v: unknown) => void;
    await sletMedOpslag(() => new Promise((r) => { foerste = r; }));
    cleanup();
    await act(async () => { foerste(opslagsfejl()); });
    await iRo();
    expect(kald('red_min_handling')).toHaveLength(1);
  });

  test('fejler opslaget for en ændring med historik, er kvitteringen som før', async () => {
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    svar.red_min_handling = opslagsfejl;
    await vis();
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    klik('Gem');
    expect(await kvittering().findByRole('button', { name: 'Se historik' })).toBeTruthy();
    await iRo();
    expect(kald('red_min_handling')).toHaveLength(1);
    expect(kvittering().queryByRole('button', { name: 'Prøv igen' })).toBeNull();
  });

  test('var den første »Fortryd« slået igennem uden svar, siger den næste, at ændringen er fortrudt', async () => {
    await slet();
    svar.red_fortryd_change_set = () => tabtSvar;
    svar.red_min_handling = opslagsfejl;
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    fireEvent.click(await fortrydKnap());
    await screen.findByRole('dialog', { name: 'Vi ved ikke, om ændringen er gemt' });
    await iRo();
    expect(raekken('Eksempelmose')).toBeNull();
    // Den landede først efter genhentningen: listen skal hentes igen, når databasen siger, at den er fortrudt.
    steder = [A, B, U];
    svar.red_fortryd_change_set = () => ({ data: null, error: { message: `FEJL: change_set ${EGET} er allerede fortrudt`, code: 'P0001' } });
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(tekst()).toBe('Ændringen er allerede fortrudt: Sted slettet'));
    expect(kvittering().queryByRole('button', { name: 'Fortryd' })).toBeNull();
    expect(screen.queryByRole('dialog', { name: /fejlede|Vi ved ikke/ })).toBeNull();
    await waitFor(() => expect(raekken('Eksempelmose')).toBeTruthy());
    await waitFor(() => expect(nytSted().disabled).toBe(false));
  });
});
