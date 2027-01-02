// @vitest-environment jsdom
// #444 §3: er opstartens hentning kun delvist lykkedes, siger siden det og lader læseren prøve igen, uden at den viste
// side skiftes ud. Kun opdigtede data.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeAll, beforeEach, describe, expect, test, vi } from 'vitest';
import { buildModel, EMPTY_GEO } from '@daa/core';

const mocks = vi.hoisted(() => ({
  loadModel: vi.fn(),
  auth: null as null | ((event: string, userId: string | null) => void),
  session: null as null | { email: string; role: string; userId: string },
}));
const locCache = vi.hoisted(() => ({ v: null as { path: string; search: string } | null }));

vi.mock('../useSmalSkaerm', () => ({ useSmalSkaerm: () => false }));
vi.mock('../router', () => ({
  navigate: vi.fn(),
  usePath: () => window.location.pathname,
  useLocation: () => {
    const c = locCache;
    if (c.v && c.v.path === window.location.pathname && c.v.search === window.location.search) return c.v;
    c.v = { path: window.location.pathname, search: window.location.search };
    return c.v;
  },
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
// Én slægt: også slægtens sider bruger hele registret. Med flere bruger de udsnittet (Folgesvend.udsnit.test.tsx).
vi.mock('../data/slaegtRaekker', () => ({
  hentSlaegtRaekker: () => Promise.resolve([{ id: 1, slug: 'reventlow', navn: 'Reventlow', sorteringsnavn: 'Reventlow', status: 'active' }]), glemSlaegtRaekker: () => {},
}));
vi.mock('../data/public', async (importOriginal) => ({
  ...await importOriginal<typeof import('../data/public')>(),
  fetchEstates: () => Promise.resolve({ estates: [], sammenlagt: new Map(), hoererUnder: [], ikkeGods: [] }),
}));
vi.mock('../data/auth', () => ({
  currentSession: () => Promise.resolve(mocks.session),
  onAuthChange: (cb: (event: string, userId: string | null) => void) => { mocks.auth = cb; return () => {}; },
  signIn: vi.fn(), signOut: vi.fn(), loginFejlTekst: () => 'Login lykkedes ikke.',
}));
vi.mock('../data/bookmarks', () => ({
  useBookmarks: () => ({ canSave: false, ready: true, hydrationVersion: 1, ids: new Set<string>(), viste: new Set<string>(), has: () => false, toggle: vi.fn() }),
}));
vi.mock('../components/MinSide', () => ({ MinSide: () => <main>Min side-indhold</main> }));
vi.mock('../components/OverviewMapView', () => ({
  OverviewMapView: ({ model, geoLoading }: { model: { geo?: { points: unknown[] } } | null; geoLoading: boolean }) => (
    <main>{geoLoading ? 'Kortet henter' : `Kort med ${model?.geo?.points.length ?? 0} punkter`}</main>
  ),
}));

import Folgesvend from '../Folgesvend';
import { hentAlleSider } from '../test/hentSider';

const TEKST = 'Nogle oplysninger kunne ikke hentes, så der kan mangle noget på siden.';
const geo = (antal: number) => ({ ...EMPTY_GEO, points: Array.from({ length: antal }, (_, i) => ({ id: i })) });
const model = (ufuldstaendig: boolean, loadGeo: () => Promise<unknown> = () => new Promise(() => {})) => ({
  ...buildModel({ persons: [{ id: '1', name: 'Eksempel Person', born: null, died: 1900, years: '', title: '', bio: '', privat: false }], unions: [], parentChild: [] }),
  geo: EMPTY_GEO,
  ...(ufuldstaendig ? { ufuldstaendig: true } : {}),
  loadGeo: () => loadGeo().then((g) => ({ geo: g, fejl: false })),
});
function udskudt<T>() {
  let loes!: (v: T) => void, afvis!: (e: unknown) => void;
  const p = new Promise<T>((r, a) => { loes = r; afvis = a; });
  return { p, loes, afvis };
}
const knap = () => screen.getByRole('button', { name: 'Prøv igen' }) as HTMLButtonElement;

beforeAll(hentAlleSider);
beforeEach(() => {
  vi.clearAllMocks();
  mocks.session = null;
  window.history.replaceState({}, '', '/min-side');
  vi.spyOn(console, 'warn').mockImplementation(() => {});
});

describe('beskeden om manglende oplysninger (#444 §3)', () => {
  test('vises med rolle status og en »Prøv igen«-knap, når modellen er ufuldstændig', async () => {
    mocks.loadModel.mockResolvedValue(model(true));
    render(<Folgesvend />);
    expect((await screen.findByRole('status')).textContent).toContain(TEKST);
    expect(knap().disabled).toBe(false);
  });

  test('vises ikke, når alt blev hentet', async () => {
    mocks.loadModel.mockResolvedValue(model(false));
    render(<Folgesvend />);
    await screen.findByText('Min side-indhold');
    await act(async () => {});
    expect(screen.queryByText(TEKST)).toBeNull();
  });

  test('vises ikke på en ukendt adresse', async () => {
    mocks.loadModel.mockResolvedValue(model(true));
    render(<Folgesvend />);
    await screen.findByText(TEKST);
    window.history.replaceState({}, '', '/findes-ikke');
    await act(async () => { mocks.auth!('TOKEN_REFRESHED', null); });
    // Ny render med den nye adresse.
    fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
    expect(await screen.findByText('Siden findes ikke')).toBeTruthy(); // siden hentes i sin egen fil
    expect(screen.queryByText(TEKST)).toBeNull();
  });

  test('»Prøv igen«: siden bliver stående, knappen hedder »Henter …«, og linjen forsvinder, når alt lykkes', async () => {
    mocks.loadModel.mockResolvedValueOnce(model(true));
    render(<Folgesvend />);
    await screen.findByText(TEKST);
    const svar = udskudt<ReturnType<typeof model>>();
    mocks.loadModel.mockReturnValueOnce(svar.p);
    fireEvent.click(knap());
    const henter = screen.getByRole('button', { name: 'Henter …' }) as HTMLButtonElement;
    expect(henter.disabled).toBe(true);
    expect(screen.getByText('Min side-indhold')).toBeTruthy();
    await act(async () => svar.loes(model(false)));
    expect(screen.queryByText(TEKST)).toBeNull();
    expect(screen.getByText('Min side-indhold')).toBeTruthy();
    expect(mocks.loadModel).toHaveBeenCalledTimes(2);
  });

  test('stadig ufuldstændig: linjen bliver, og der kan prøves igen', async () => {
    mocks.loadModel.mockResolvedValue(model(true));
    render(<Folgesvend />);
    await screen.findByText(TEKST);
    fireEvent.click(knap());
    await waitFor(() => expect(knap().disabled).toBe(false));
    expect(mocks.loadModel).toHaveBeenCalledTimes(2);
    expect(screen.getByText(TEKST)).toBeTruthy();
    expect(screen.getByText('Min side-indhold')).toBeTruthy();
  });

  test('hele hentningen fejler: siden og linjen står, ingen fejlskærm', async () => {
    mocks.loadModel.mockResolvedValueOnce(model(true));
    render(<Folgesvend />);
    await screen.findByText(TEKST);
    mocks.loadModel.mockRejectedValueOnce(new Error('opdigtet fejl'));
    fireEvent.click(knap());
    await waitFor(() => expect(knap().disabled).toBe(false));
    expect(screen.getByText(TEKST)).toBeTruthy();
    expect(screen.getByText('Min side-indhold')).toBeTruthy();
    expect(screen.queryByText('Aarbogen svarer ikke lige nu')).toBeNull();
  });

  test('logout under et forsøg: det sene svar kasseres, og knappen hænger ikke i »Henter …«', async () => {
    mocks.session = { email: 'red@example.test', role: 'redaktion', userId: 'u1' };
    mocks.loadModel.mockResolvedValue(model(true));
    render(<Folgesvend />);
    await screen.findByText(TEKST);
    await act(async () => {});
    const sent = udskudt<ReturnType<typeof model>>();
    mocks.loadModel.mockReturnValueOnce(sent.p);
    fireEvent.click(knap());
    await act(async () => { mocks.auth!('SIGNED_OUT', null); });
    expect(await screen.findByText(TEKST)).toBeTruthy();
    expect(knap().disabled).toBe(false);
    await act(async () => sent.loes(model(false))); // redaktørens sene svar må ikke erstatte den anonyme model
    expect(screen.getByText(TEKST)).toBeTruthy();
    expect(knap().disabled).toBe(false);
  });
});

describe('»Prøv igen« og den hentede geo-kæde (#444 §3)', () => {
  beforeEach(() => { window.history.replaceState({}, '', '/slaegt/reventlow/besiddelser?visning=kort'); });

  test('et åbent kort bliver stående med de gamle punkter, til de nye er hentet', async () => {
    mocks.loadModel.mockResolvedValueOnce(model(true, () => Promise.resolve(geo(2))));
    render(<Folgesvend />);
    await screen.findByText('Kort med 2 punkter');
    const nyGeo = udskudt<ReturnType<typeof geo>>();
    const loadGeo = vi.fn(() => nyGeo.p);
    mocks.loadModel.mockResolvedValueOnce(model(false, loadGeo));
    fireEvent.click(knap());
    await waitFor(() => expect(loadGeo).toHaveBeenCalledTimes(1));
    expect(screen.queryByText(TEKST)).toBeNull();
    expect(screen.getByText('Kort med 2 punkter')).toBeTruthy();
    await act(async () => nyGeo.loes(geo(3)));
    expect(screen.getByText('Kort med 3 punkter')).toBeTruthy();
  });

  test('mislykket forsøg, mens geo stadig hentes: den oprindelige geo-kæde når stadig kortet', async () => {
    const foerste = udskudt<ReturnType<typeof geo>>();
    mocks.loadModel.mockResolvedValueOnce(model(true, () => foerste.p));
    render(<Folgesvend />);
    await screen.findByText('Kortet henter');
    mocks.loadModel.mockRejectedValueOnce(new Error('opdigtet fejl'));
    fireEvent.click(knap());
    await waitFor(() => expect(knap().disabled).toBe(false));
    await act(async () => foerste.loes(geo(2)));
    expect(screen.getByText('Kort med 2 punkter')).toBeTruthy();
  });

  test('lykket forsøg, mens den gamle geo stadig hentes: det gamle svar hverken vises eller standser ventetilstanden', async () => {
    const gammel = udskudt<ReturnType<typeof geo>>(), ny = udskudt<ReturnType<typeof geo>>();
    mocks.loadModel.mockResolvedValueOnce(model(true, () => gammel.p));
    render(<Folgesvend />);
    await screen.findByText('Kortet henter');
    mocks.loadModel.mockResolvedValueOnce(model(false, () => ny.p));
    fireEvent.click(knap());
    await waitFor(() => expect(screen.queryByText(TEKST)).toBeNull());
    await act(async () => gammel.loes(geo(2)));
    expect(screen.getByText('Kortet henter')).toBeTruthy();
    await act(async () => ny.loes(geo(3)));
    expect(screen.getByText('Kort med 3 punkter')).toBeTruthy();
  });
});

describe('opstarten trækker ud (#820, R38-14)', () => {
  const LANGSOMT = 'Det tager længere end normalt.';
  const frem = (ms: number) => act(async () => { await vi.advanceTimersByTimeAsync(ms); });

  test('besked efter 10 s; »Prøv igen« kasserer ikke et sent svar på det første forsøg', async () => {
    vi.useFakeTimers();
    try {
      const foerste = udskudt<ReturnType<typeof model>>();
      mocks.loadModel.mockReturnValueOnce(foerste.p).mockReturnValue(new Promise(() => {}));
      render(<Folgesvend />);
      await frem(9_000);
      expect(screen.queryByText(LANGSOMT)).toBeNull();
      await frem(1_500);
      expect(screen.getByText(LANGSOMT)).toBeTruthy();
      fireEvent.click(knap());
      expect(mocks.loadModel).toHaveBeenCalledTimes(2);
      expect(screen.queryByText(LANGSOMT)).toBeNull();
      await act(async () => foerste.loes(model(true)));
      expect(screen.getByText(TEKST)).toBeTruthy(); // modellen er landet
      await frem(20_000);
      expect(screen.queryByText(LANGSOMT)).toBeNull();
    } finally { vi.useRealTimers(); }
  });

  test('skifter login under »Prøv igen«, må svar hentet før skiftet aldrig lande', async () => {
    mocks.session = { email: 'eksempel@example.invalid', role: 'redaktion', userId: 'u1' };
    vi.useFakeTimers();
    try {
      const foerste = udskudt<ReturnType<typeof model>>(), andet = udskudt<ReturnType<typeof model>>();
      mocks.loadModel.mockReturnValue(new Promise(() => {})).mockReturnValueOnce(foerste.p).mockReturnValueOnce(andet.p);
      render(<Folgesvend />);
      await frem(10_500);
      fireEvent.click(knap());
      mocks.session = null;
      await act(async () => { mocks.auth!('SIGNED_OUT', null); });
      await frem(0);
      const kald = mocks.loadModel.mock.calls.length;
      expect(kald).toBeGreaterThan(2); // skiftet henter selv på ny
      await act(async () => { foerste.loes(model(true)); andet.loes(model(true)); });
      expect(screen.queryByText(TEKST)).toBeNull();
    } finally { vi.useRealTimers(); }
  });

  test('fejler det nye forsøg, mens det første hænger, er knappen der straks; fejlskærmen kommer først, når begge er fejlet', async () => {
    vi.useFakeTimers();
    try {
      const foerste = udskudt<ReturnType<typeof model>>();
      mocks.loadModel.mockReturnValueOnce(foerste.p).mockRejectedValueOnce(new Error('net'));
      render(<Folgesvend />);
      await frem(10_500);
      fireEvent.click(knap());
      await frem(0);
      expect(screen.getByText(LANGSOMT)).toBeTruthy();
      await act(async () => foerste.afvis(new Error('net')));
      expect(screen.getByText('Aarbogen svarer ikke lige nu')).toBeTruthy();
    } finally { vi.useRealTimers(); }
  });
});
