// @vitest-environment jsdom
// Øvetilstand er slået fra som standard for redaktionen og vælges til (#552). Andre roller starter i øvetilstand som før.
// Skrivevejen er den rigtige (`submitChange`); kun `supabase.rpc` og læsningerne er mocket. Opdigtede data.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import { slaaOevetilstandTil } from '../test/oevetilstand';
import { rpcSvar } from '../test/rpcSvar';

const mocks = vi.hoisted(() => ({
  rpc: vi.fn(), currentSession: vi.fn(), signIn: vi.fn(), signOut: vi.fn(),
  authCb: null as null | ((event: string, userId: string | null) => void),
}));

vi.mock('../supabase', () => {
  // Enhver tabellæsning, testene ikke selv mocker, er tom.
  const tom: unknown = new Proxy(function kaede() {}, {
    get: (_t, p) => (p === 'then' ? (r: (v: unknown) => unknown) => r({ data: [], error: null }) : () => tom),
  });
  return { supabase: { rpc: mocks.rpc, from: () => tom, storage: { from: () => tom }, auth: { onAuthStateChange: vi.fn() } } };
});
vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()), fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, signIn: mocks.signIn, signOut: mocks.signOut, loginFejlTekst: () => 'Login lykkedes ikke.',
  onAuthChange: (cb: (event: string, userId: string | null) => void) => { mocks.authCb = cb; return () => undefined; },
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchRedaktionPersoner: vi.fn(async () => [{ id: '-1', navn: 'Anna Eksempel', aar: '', born: null, levende: false, privat: false, efternavnAfledt: false }]),
  fetchSources: vi.fn(async () => []), fetchPersonEvidence: vi.fn(async () => ({ felter: {}, koen: null })),
  fetchHaendelserForPerson: vi.fn(async () => []), fetchStoriesForPerson: vi.fn(async () => []), fetchNarrativer: vi.fn(async () => []),
  fetchPersonFamilie: vi.fn(async () => ({ somPartner: [], somBarn: [] })), fetchPersonRelationer: vi.fn(async () => []),
  fetchSammeSomLinks: vi.fn(async () => []), fetchRedPersonMedia: vi.fn(async () => []),
  fetchForaeldreUkendtMarkering: vi.fn(async () => null), fetchForaeldreSlot: vi.fn(async () => null),
  fetchBarnFamilie: vi.fn(async () => null), fetchPersonNarrativeRecords: vi.fn(async () => ({ records: [], legacyPublications: [] })), fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
}));
vi.mock('../data/model', () => ({ loadModel: vi.fn(async () => null) }));

import Redaktion from '../Redaktion';

const session = (role: string, userId = 'u1'): RedSession => ({ email: `${userId}@example.dk`, role, userId });
const baand = () => screen.queryByRole('region', { name: 'Øvetilstand' });
const kontakt = () => screen.getByRole('button', { name: 'Øvetilstand' });
const skrivekald = () => mocks.rpc.mock.calls.filter((c) => c[0] === 'red_set_privat' || c[0] === 'red_suggest');
const ro = () => act(async () => { await new Promise((r) => setTimeout(r, 30)); });
const skjul = async () => {
  fireEvent.click(await screen.findByRole('button', { name: /privat/i }));
  fireEvent.click(await screen.findByRole('button', { name: 'Skjul personen' }));
};
async function aabn() {
  const r = render(<Redaktion />);
  expect((await screen.findAllByText(/Anna Eksempel/)).length).toBeGreaterThan(0);
  return r;
}
async function logUdOgInd(ny: RedSession) {
  fireEvent.click(screen.getByText('Log ud'));
  await act(async () => { mocks.authCb!('SIGNED_OUT', null); });
  mocks.signIn.mockResolvedValue(ny);
  fireEvent.change(screen.getByLabelText('E-mail'), { target: { value: ny.email } });
  fireEvent.change(screen.getByLabelText('Adgangskode'), { target: { value: 'opdigtet' } });
  fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
  await screen.findByText('Log ud');
}
const erFra = () => {
  expect(baand()).toBeNull();
  expect(kontakt().getAttribute('aria-pressed')).toBe('false');
};
const erTil = () => {
  expect(baand()).not.toBeNull();
  expect(kontakt().getAttribute('aria-pressed')).toBe('true');
};

beforeEach(() => {
  vi.clearAllMocks();
  window.localStorage.clear();
  window.sessionStorage.clear();
  window.history.pushState(null, '', '/redaktion/person/-1');
  mocks.signOut.mockResolvedValue(undefined);
  mocks.currentSession.mockResolvedValue(session('redaktion'));
  mocks.rpc.mockImplementation((navn: string) => rpcSvar({
    data: navn === 'red_historik' ? { saet: [], naeste_foer_id: null } : navn === 'red_min_handling' ? { saet: [], antal: 0 } : null,
    error: null,
  }));
});

describe('Redaktion — øvetilstand (#552)', () => {
  test('redaktøren starter uden bånd, og det første gem sendes', async () => {
    await aabn();
    erFra();
    await skjul();
    await waitFor(() => expect(skrivekald().map((c) => c[0])).toEqual(['red_set_privat']));
  });

  test('slået til: båndet vises, og intet sendes', async () => {
    await aabn();
    await slaaOevetilstandTil();
    erTil();
    await skjul();
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('Øvetilstand: ville'));
    expect(skrivekald()).toEqual([]);
  });

  // Slutreview F2: en tur til læsersiden og tilbage må ikke slå øvetilstanden fra uden at sige det.
  test('valget huskes i fanen: arbejdsbordet monteres på ny i øvetilstand, og et gem skriver ikke', async () => {
    const { unmount } = await aabn();
    await slaaOevetilstandTil();
    unmount();
    await aabn();
    erTil();
    await skjul();
    await ro();
    expect(skrivekald()).toEqual([]);
  });

  test('slået fra forbliver fra', async () => {
    const { unmount } = await aabn();
    await slaaOevetilstandTil();
    fireEvent.click(kontakt());
    unmount();
    await aabn();
    erFra();
  });

  test('en ny bruger arver den ikke, heller ikke når den første kommer tilbage', async () => {
    const { unmount } = await aabn();
    await slaaOevetilstandTil();
    unmount();
    mocks.currentSession.mockResolvedValue(session('redaktion', 'u2'));
    const anden = await aabn();
    erFra();
    anden.unmount();
    mocks.currentSession.mockResolvedValue(session('redaktion'));
    await aabn();
    erFra();
  });

  test('logout rydder den', async () => {
    await aabn();
    await slaaOevetilstandTil();
    await logUdOgInd(session('redaktion'));
    erFra();
  });

  test('kan fanens lager ikke læses, starter redaktøren som før, og kontakten virker', async () => {
    const fejl = () => { throw new Error('spærret'); };
    const spion = [vi.spyOn(Storage.prototype, 'getItem').mockImplementation(fejl), vi.spyOn(Storage.prototype, 'setItem').mockImplementation(fejl), vi.spyOn(Storage.prototype, 'removeItem').mockImplementation(fejl)];
    try {
      await aabn();
      erFra();
      await slaaOevetilstandTil();
      erTil();
    } finally { spion.forEach((x) => x.mockRestore()); }
  });

  test('et medlem starter i øvetilstand som før, og intet sendes', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    await aabn();
    erTil();
    // Et medlem spørges ikke først: klikket går direkte til skrivevejen.
    fireEvent.click(await screen.findByRole('button', { name: /privat/i }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('Øvetilstand: ville sende forslag'));
    expect(skrivekald()).toEqual([]);
  });

  test('samme bruger logger ind igen som medlem: øvetilstanden er til', async () => {
    await aabn();
    erFra();
    await logUdOgInd(session('medlem'));
    erTil();
  });

  test('et medlem logger ud, og en redaktør logger ind: øvetilstanden er fra', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    await aabn();
    erTil();
    await logUdOgInd(session('redaktion', 'u2'));
    erFra();
  });

  test('brugerskift i en anden fane fra redaktør til medlem: øvetilstanden er til', async () => {
    await aabn();
    erFra();
    mocks.currentSession.mockResolvedValue(session('medlem', 'u2'));
    await act(async () => { mocks.authCb!('SIGNED_IN', 'u2'); });
    await screen.findByText(/medlem · forslag/);
    erTil();
  });

  test('brugerskift i en anden fane fra medlem til redaktør: øvetilstanden er fra, og gemmet sendes direkte', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    await aabn();
    erTil();
    mocks.currentSession.mockResolvedValue(session('redaktion', 'u2'));
    await act(async () => { mocks.authCb!('SIGNED_IN', 'u2'); });
    await waitFor(() => expect(screen.queryByText(/medlem · forslag/)).toBeNull());
    await screen.findByRole('button', { name: 'Øvetilstand', pressed: false });
    erFra();
    // Redaktøren spørges først og skriver selv: intet forslag i medlemmets rolle.
    await skjul();
    await waitFor(() => expect(skrivekald().map((c) => c[0])).toEqual(['red_set_privat']));
  });

  test('redaktørens eget valg holder, når sessionen fornys for samme bruger', async () => {
    await aabn();
    await slaaOevetilstandTil();
    mocks.currentSession.mockResolvedValue(session('medlem'));
    await act(async () => { mocks.authCb!('TOKEN_REFRESHED', 'u1'); mocks.authCb!('SIGNED_IN', 'u1'); });
    await ro();
    // Rollen slås ikke op igen for samme bruger, så hverken rolle eller øvetilstand skifter undervejs.
    expect(mocks.currentSession).toHaveBeenCalledTimes(1);
    expect(screen.queryByText(/medlem · forslag/)).toBeNull();
    erTil();
  });
});
