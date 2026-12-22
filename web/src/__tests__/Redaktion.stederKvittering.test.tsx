// @vitest-environment jsdom
// Steder bruger den fælles kvittering (#552): ét sæt slås op på handlingens egen nøgle, »Fortryd« går gennem den fælles
// fortrydelse med Steder låst imens, og hverken »Fortryd«, »Se historik« eller »Vis ›X‹« må slette ugemt tekst uden at spørge.
// Skrivevejen er den rigtige (`submitChange`); kun `supabase.rpc` og læsningerne er mocket. Opdigtede data; skriveren
// afviser negative id'er, så de er positive fra 900001.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { HistorikSaet } from '@daa/core';
import type { RedSession } from '../data/auth';
import type { KortSted } from '../data/kortredaktoer';
import { saet } from '../test/historikFixtur';
import { rpcSvar } from '../test/rpcSvar';
import { ugemteFormularer } from '../data/ugemt';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), currentSession: vi.fn(), liste: vi.fn(), register: vi.fn() }));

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
  fetchRedaktionPersoner: vi.fn(async () => []), fetchSources: vi.fn(async () => []), fetchForaeldreKonfliktAntal: vi.fn(async () => 0),
}));
vi.mock('../data/kortredaktoer', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/kortredaktoer')>()),
  hentKortredaktoerListe: mocks.liste, hentStedRegister: mocks.register,
  hentStedTyper: vi.fn(async () => [{ code: 'by', label: 'By' }]), hentFaktaDetaljer: vi.fn(async () => new Map()),
  hentNavneformer: vi.fn(async () => []),
  hentStedBrug: vi.fn(async (id: string) => ({
    sted: { id, navn: null, type: null, parent_id: null, parent_navn: null },
    fakta: [{ fact_id: `${id}1`, faktatype: 'Eksempeldåb', subjekt_type: 'family', subjekt_id: '900021', navn: null, levende: null,
      partnere: [], konklusion_status: null, dato_raw: null, date_min: null, date_max: null, kilder: [], narrativ: null }],
    godser: [], boern: [], antal: { fakta: 1, godser: 0, boern: 0 }, afkortet: false,
  })),
}));
vi.mock('../components/kortredaktoer/PlaceringsKort', () => ({ PlaceringsKort: () => null }));
vi.mock('../data/model', () => ({ loadModel: vi.fn(async () => null) }));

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
  fireEvent.click(await screen.findByRole('button', { name: 'Slå fra' }));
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
async function aabnFlyt() {
  fireEvent.click(await screen.findByRole('button', { name: 'Vælg alle viste (højst 200)' }));
  klik('Flyt valgte til…');
  return within(await screen.findByRole('dialog', { name: /^Flyt valgte/ }));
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
    fireEvent.click(screen.getByText('Feed-styring'));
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
    fireEvent.click(await fortrydKnap());
    await waitFor(() => expect(kald('red_fortryd_change_set')).toHaveLength(1));
    await waitFor(() => expect(mocks.liste.mock.calls.length).toBeGreaterThan(2));
    await iRo();
    expect(ugemt()).toBeNull();
    expect(koord().value).toBe('55.4, 10.5');
    expect(screen.getByLabelText<HTMLInputElement>('omtrentlig').checked).toBe(true);
    expect(ugemteFormularer().map((f) => f.noegle)).toEqual(['kort:placering:sted:900002']);
  });

  test('»Fortryd« spørger, før en udfyldt Flyt-dialog lukkes', async () => {
    await vis();
    await placer();
    await raekke('Eksempelrup');
    const d = await aabnFlyt();
    skriv(d.getByLabelText('Navneform (bogens ordlyd)'), 'Eksempelrup kirke');
    fireEvent.click(await fortrydKnap());
    await findUgemt();
    klik('Bliv');
    expect(kald('red_fortryd_change_set')).toEqual([]);
    expect(d.getByLabelText<HTMLInputElement>('Navneform (bogens ordlyd)').value).toBe('Eksempelrup kirke');
    expect(await fortrydKnap()).toBeTruthy();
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
    expect(kvittering().getByText('1 begivenheder har nu ingen præcisering')).toBeTruthy();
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
    await raekke('Eksempelby');
    skriv(koord(), '55.1, 10.2');
    klik('Gem');
    await screen.findByText(/^Øvetilstand: ville/);
    expect(document.querySelector('[data-testid="kvittering-tekst"]')).toBeNull();
  });
});
