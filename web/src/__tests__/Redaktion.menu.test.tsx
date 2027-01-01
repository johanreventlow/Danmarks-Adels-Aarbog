// @vitest-environment jsdom
// #552, etape 3: menuen har seks pladser, og alle 15 punkter kan nås. »Embeder & hverv« og »Narrativer« er ude af menuen
// (projektejeren 1/12), og »Familier« forklarer sig i stedet for en tom liste. Navne og numre er opdigtede.
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchEntityRecords: vi.fn(),
  fetchForaeldreKonfliktAntal: vi.fn(),
  loadModel: vi.fn(), seneste: vi.fn(), koe: vi.fn(), purge: vi.fn(), rettigheder: vi.fn(), steder: vi.fn(), familier: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: mocks.purge,
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn(),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchEntityRecords: mocks.fetchEntityRecords,
  fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal, fetchRettighedskoeAntal: mocks.rettigheder, fetchSammeSomPar: async () => [],
}));
vi.mock('../data/historik', async (i) => ({ ...(await i<typeof import('../data/historik')>()), hentSenesteAendringer: mocks.seneste }));
vi.mock('../data/sourcePersona', async (i) => ({ ...(await i<typeof import('../data/sourcePersona')>()), fetchSourcePersonaQueue: mocks.koe }));
vi.mock('../data/familieArk', async (i) => ({ ...(await i<typeof import('../data/familieArk')>()), fetchFamilieArk: mocks.familier }));
vi.mock('../data/kortredaktoer', async (i) => ({ ...(await i<typeof import('../data/kortredaktoer')>()), hentKortredaktoerListe: mocks.steder,
  hentAlleNavneformer: async () => new Map(), hentStedRegister: async () => [], hentStedTyper: async () => [] }));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));

import Redaktion from '../Redaktion';
import { SLAGS } from '../redaktion/slags';
import { navigate } from '../router';
import { saet } from '../test/historikFixtur';
import { slaaOevetilstandTil } from '../test/oevetilstand';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.history.pushState(null, '', '/redaktion/family');
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.fetchRedaktionPersoner.mockResolvedValue([]);
  mocks.fetchSources.mockResolvedValue([]);
  mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(7);
  mocks.loadModel.mockResolvedValue(null);
  mocks.fetchEntityRecords.mockResolvedValue([{ id: '-11', label: 'Eksempelgaard', sub: 'gods' }]);
  mocks.seneste.mockResolvedValue({ raekker: [], naeste_foer_id: null });
  mocks.steder.mockResolvedValue({ steder: [], godser: [] });
  mocks.rettigheder.mockResolvedValue(0);
  for (const m of [mocks.koe, mocks.purge, mocks.familier]) m.mockResolvedValue([]);
});

const menu = () => within(screen.getByRole('navigation', { name: 'Redaktionen' }));
const links = (rod: { getAllByRole: (r: string) => HTMLElement[] }) => rod.getAllByRole('link').map((a) => [a.textContent, a.getAttribute('href')]);
const aabnMere = () => fireEvent.click(menu().getByRole('button', { name: /^Mere/ }));

test('alle_punkter_kan_naas og punkter_er_links: menu, faner, »Mere« og Overblik giver alle 15', async () => {
  render(<Redaktion />);
  await screen.findByRole('navigation', { name: 'Redaktionen' });
  aabnMere();
  expect(links(menu()).map(([navn]) => navn)).toEqual(['Overblik', 'Personer', 'Godser', 'Steder', 'Billeder', 'Slægten', 'Organisationer', 'Våben', 'Kilder', 'Feed-styring', 'Slettede personer']);
  const set = new Set(links(menu()).map(([, href]) => href));
  for (const sti of ['/redaktion/person', '/redaktion/estate', '/redaktion/overblik']) {
    act(() => navigate(sti));
    for (const a of await screen.findAllByRole('link')) set.add(a.getAttribute('href')!.split('?')[0]);
  }
  for (const s of SLAGS.filter((x) => x.iMenu)) expect(set, s.flertal).toContain(`/redaktion/${s.key}`);
  expect(screen.queryByText('Embeder & hverv')).toBeNull();
  expect(screen.queryByText('Narrativer')).toBeNull();
  expect(screen.queryByText('Reventlow ▾')).toBeNull();
});

test('»Mere« lukker ved valg, Escape og klik udenfor', async () => {
  render(<Redaktion />);
  await screen.findByRole('navigation', { name: 'Redaktionen' });
  const luk = [() => fireEvent.keyDown(document, { key: 'Escape' }), () => fireEvent.mouseDown(document.body), () => fireEvent.click(menu().getByRole('link', { name: 'Kilder' }))];
  for (const l of luk) {
    aabnMere();
    expect(menu().getByRole('link', { name: 'Kilder' })).toBeTruthy();
    l();
    expect(menu().queryByRole('link', { name: 'Kilder' })).toBeNull();
  }
  expect(window.location.pathname).toBe('/redaktion/source');
});

test('redaktøren lander på Overblik, uden at en post åbnes', async () => {
  window.history.pushState(null, '', '/redaktion');
  render(<Redaktion />);
  expect(await screen.findByRole('heading', { name: 'Overblik' })).toBeTruthy();
  expect(await screen.findByText('7')).toBeTruthy();
});

test.each(['/redaktion', '/redaktion/overblik'])('ikke_redaktoer_lander_paa_personer fra %s, og ikke_redaktoer_ingen_kald', async (sti) => {
  window.history.pushState(null, '', sti);
  mocks.currentSession.mockResolvedValue(session('medlem'));
  render(<Redaktion />);
  await waitFor(() => expect(window.location.pathname).toBe('/redaktion/person'));
  expect(await screen.findByRole('heading', { name: /^Personer/ })).toBeTruthy();
  aabnMere();
  expect(menu().queryByRole('link', { name: 'Overblik' })).toBeNull();
  for (const navn of ['Forældre-konflikter', 'Kildepersonaer', 'Sammenlign udgaver']) expect(menu().getByRole('link', { name: navn })).toBeTruthy();
  for (const kald of [mocks.fetchForaeldreKonfliktAntal, mocks.seneste, mocks.koe, mocks.purge, mocks.rettigheder]) expect(kald).not.toHaveBeenCalled();
});

test('intet_hentes_foer_soegningen_aabnes, og soegning_i_adressen_uden_nyt_trin', async () => {
  window.history.pushState(null, '', '/redaktion/person');
  render(<Redaktion />);
  const felt = await screen.findByLabelText('Søg på tværs');
  fireEvent.change(felt, { target: { value: 'prøve' } });
  expect(mocks.steder).not.toHaveBeenCalled();
  expect(mocks.fetchEntityRecords).not.toHaveBeenCalled();
  expect(mocks.familier).not.toHaveBeenCalled();
  fireEvent.submit(screen.getByRole('search'));
  const side = await screen.findByLabelText<HTMLInputElement>('Søg i redaktionen');
  expect(side.value).toBe('prøve');
  expect(mocks.steder).toHaveBeenCalledTimes(1);
  expect(mocks.familier).toHaveBeenCalledTimes(1);
  expect(mocks.fetchEntityRecords.mock.calls.map((k) => k[0]).sort()).toEqual(['estate', 'org', 'source']);
  const trin = window.history.length;
  fireEvent.change(side, { target: { value: 'eksempel' } });
  await waitFor(() => expect(window.location.search).toBe('?q=eksempel'));
  expect(window.history.length).toBe(trin);
  expect(await within(screen.getByRole('region', { name: 'Godser' })).findByRole('link', { name: /^Eksempelgaard/ })).toBeTruthy();
});

test('oevetilstand_baand_paa_alle_sider', async () => {
  render(<Redaktion />);
  await screen.findByRole('navigation', { name: 'Redaktionen' });
  await slaaOevetilstandTil();
  for (const s of ['overblik', 'soeg', ...SLAGS.map((x) => x.key)]) {
    act(() => navigate(`/redaktion/${s}`));
    expect(screen.getByRole('region', { name: 'Øvetilstand' }), s).toBeTruthy();
  }
});

describe('telefon', () => {
  beforeEach(() => { vi.stubGlobal('matchMedia', () => ({ matches: true, addEventListener: () => undefined, removeEventListener: () => undefined })); });
  afterEach(() => { vi.unstubAllGlobals(); });
  test('telefon_bundmenu: Overblik, Søg og Mere med alle punkter', async () => {
    window.history.pushState(null, '', '/redaktion/estate');
    render(<Redaktion />);
    await screen.findByRole('navigation', { name: 'Redaktionen' });
    expect(links(menu())).toEqual([['Overblik', '/redaktion/overblik'], ['Søg', '/redaktion/soeg']]);
    expect(screen.queryByText('Bedst på computer')).toBeNull();
    aabnMere();
    expect(links(menu()).slice(2).map(([, href]) => href)).toEqual(SLAGS.filter((s) => s.iMenu).map((s) => `/redaktion/${s.key}`));
    fireEvent.click(menu().getByRole('link', { name: 'Billeder' }));
    expect(await screen.findByText('Bedst på computer')).toBeTruthy();
  });
  test('telefon_liste_eller_post', async () => {
    window.history.pushState(null, '', '/redaktion/estate/-11');
    render(<Redaktion />);
    await screen.findByText('Bedst på computer');
    await waitFor(() => expect(mocks.fetchEntityRecords).toHaveBeenCalled());
    expect(screen.queryByRole('heading', { name: /^Godser/ })).toBeNull();
    act(() => navigate('/redaktion/estate'));
    expect(await screen.findByRole('heading', { name: 'Godser · 1' })).toBeTruthy();
  });
  // Den samlede side er kun for redaktører; andre roller beholder den gamle (R40-11).
  test.each([['redaktion', '/samlet'], ['admin', '']])('liste og søgning åbner personen for %s', async (rolle, slut) => {
    mocks.currentSession.mockResolvedValue(session(rolle));
    mocks.fetchRedaktionPersoner.mockResolvedValue([{ id: '-1', navn: 'Anna Eksempel', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }]);
    window.history.pushState(null, '', '/redaktion/soeg?q=anna');
    render(<Redaktion />);
    const person = () => screen.findByRole('link', { name: /Anna Eksempel/ });
    expect((await person()).getAttribute('href')).toBe(`/redaktion/person/-1${slut}`);
    act(() => navigate('/redaktion/person'));
    await screen.findByRole('heading', { name: 'Personer · 1' });
    fireEvent.click(await person());
    expect(window.location.pathname).toBe(`/redaktion/person/-1${slut}`);
  });
});

test('oevetilstand_intet_kald: »Fortryd« på Overblik siger, hvad der ville ske', async () => {
  window.history.pushState(null, '', '/redaktion');
  mocks.seneste.mockResolvedValue({ raekker: [{ noegle: 'n1', antal: 1, antal_fortrudt: 0, saet: saet({ id: 900001 }), andre_poster: [] }], naeste_foer_id: null });
  render(<Redaktion />);
  await slaaOevetilstandTil();
  fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
  expect((await screen.findByTestId('kvittering-tekst')).textContent).toMatch(/^Øvetilstand: ville/);
  expect(screen.queryByText('Fortrudt')).toBeNull();
});

test('forklaringer_kun_paa_gammel_person', async () => {
  mocks.fetchRedaktionPersoner.mockResolvedValue([{ id: '-1', navn: 'Anna Eksempel', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }]);
  render(<Redaktion />);
  await screen.findByRole('navigation', { name: 'Redaktionen' });
  expect(screen.queryByRole('button', { name: /^Forklaringer/ })).toBeNull();
  act(() => navigate('/redaktion/person/-1'));
  expect(await screen.findByText('Sådan virker evidens-laget')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: /^Forklaringer/ }));
  expect(screen.queryByText('Sådan virker evidens-laget')).toBeNull();
});

test('»Filer der venter på sletning« står på Slettede personer', async () => {
  window.history.pushState(null, '', '/redaktion/slettede-personer');
  render(<Redaktion />);
  expect(await screen.findByRole('region', { name: 'Filer der venter på sletning' })).toBeTruthy();
});

test('en organisation lover ikke længere et forslag, der aldrig behandles', async () => {
  window.history.pushState(null, '', '/redaktion/org/5');
  mocks.fetchEntityRecords.mockResolvedValue([{ id: '5', label: 'Testamt', sub: 'amt', badge: '◈' }]);
  render(<Redaktion />);
  expect(await screen.findByText(/Organisationer kan endnu ikke rettes her/)).toBeTruthy();
  expect(screen.queryByText('Foreslå ændring')).toBeNull();
  expect(screen.queryByText(/afventer redaktionel godkendelse/)).toBeNull();
});

test('Familier forklarer en ikke-redaktør, hvor familier redigeres, i stedet for en tom liste', async () => {
  mocks.currentSession.mockResolvedValue(session('medlem'));
  render(<Redaktion />);
  expect(await screen.findByText(/Familier redigeres indtil videre inde på personen/)).toBeTruthy();
  expect(screen.queryByText('Ingen liste-kilde for denne entitet endnu.')).toBeNull();
  expect(screen.getByRole('link', { name: 'Gå til Personer →' }).getAttribute('href')).toBe('/redaktion/person');
});
