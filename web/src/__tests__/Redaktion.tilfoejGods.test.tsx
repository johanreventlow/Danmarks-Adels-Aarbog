// @vitest-environment jsdom
// #749: personsidens »+ Tilføj gods (med kilde)« skriver intet, men åbner godsets side med personen valgt i
// »Tilføj ejer«. Eksempeldata er opdigtede.
import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchEntityRecords: vi.fn(),
  fetchHoererUnder: vi.fn(),
  fetchForaeldreKonfliktAntal: vi.fn(),
  fetchRedObjectMedia: vi.fn(),
  fetchPersonRelationer: vi.fn(),
  loadModel: vi.fn(),
  rpc: vi.fn(),
  submitChange: vi.fn(),
}));

vi.mock('../data/personPurge', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/personPurge')>()),
  fetchPurgeUdbakke: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/auth', () => ({
  currentSession: mocks.currentSession, onAuthChange: () => () => undefined, signIn: vi.fn(), signOut: vi.fn(),
}));
vi.mock('../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/redaktionRead')>()),
  fetchOverviewMarks: async () => ({ bySource: new Map(), byNarrative: new Map() }),
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchEntityRecords: mocks.fetchEntityRecords,
  fetchHoererUnder: mocks.fetchHoererUnder,
  fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal,
  fetchRedObjectMedia: mocks.fetchRedObjectMedia,
  fetchPersonRelationer: mocks.fetchPersonRelationer,
  fetchGodsEjerforhold: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/redaktionWrite', async (importOriginal) => {
  const orig = await importOriginal<typeof import('../data/redaktionWrite')>();
  return { ...orig, submitChange: mocks.submitChange.mockImplementation(orig.submitChange) };
});
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()),
  hentHistorik: vi.fn().mockResolvedValue({ saet: [], naeste_foer_id: null }),
}));
vi.mock('../supabase', () => ({ supabase: { rpc: mocks.rpc, from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

import { slaaOevetilstandTil } from '../test/oevetilstand';
import Redaktion from '../Redaktion';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });

describe('Tilføj gods fra personsiden', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    window.localStorage.clear();
    mocks.currentSession.mockResolvedValue(session('redaktion'));
    mocks.fetchRedaktionPersoner.mockResolvedValue([{ id: '70', navn: 'Anna Prøvesen', aar: '1750-1810' }]);
    mocks.fetchSources.mockResolvedValue([{ id: 3, titel: 'Prøveårbogen', udgave: 'Prøveudgave 1900', slags: 'DAA-udgave', aar: 1900 }]);
    mocks.fetchEntityRecords.mockResolvedValue([
      { id: '102', label: 'Hovedgården', sub: 'gård', badge: '⌂', slags: 'gård' },
      { id: '103', label: 'Skjulestedet', sub: 'ikke_gods', badge: '⌂', slags: 'ikke_gods' },
    ]);
    mocks.fetchHoererUnder.mockResolvedValue([]);
    mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(0);
    mocks.fetchRedObjectMedia.mockResolvedValue([]);
    mocks.fetchPersonRelationer.mockResolvedValue([]);
    mocks.loadModel.mockResolvedValue(null);
  });

  // Vælger et gods fra personsiden. Skrivning fanges på submitChange (alle skrivninger går gennem run -> submitChange,
  // også i dry-run), så testen fejler, hvis valget igen sender en ændring.
  const vaelgGods = async (live: boolean) => {
    window.history.pushState(null, '', '/redaktion/person/70');
    render(<Redaktion />);
    const knap = await screen.findByText('+ Tilføj gods (med kilde)');
    expect(knap.getAttribute('title')).toBe('Vælg gods — kilden udfyldes på godsets side');
    if (live) {
      expect(screen.queryByText('Øvetilstand: intet bliver gemt')).toBeNull();
    } else {
      await slaaOevetilstandTil();
      expect(screen.getByText('Øvetilstand: intet bliver gemt')).toBeTruthy();
    }
    fireEvent.click(knap);
    expect(await screen.findByText('Vælg gods — kilden udfyldes på godsets side')).toBeTruthy();
    expect(await screen.findByText('Hovedgården')).toBeTruthy();
    expect(screen.queryByText('Skjulestedet')).toBeNull();
    fireEvent.click(screen.getByText('Hovedgården'));
    await waitFor(() => expect(window.location.pathname).toBe('/redaktion/estate/102'));
    expect((await screen.findByText(/Valgt:/)).textContent).toMatch(/Anna Prøvesen/);
    expect(mocks.submitChange).not.toHaveBeenCalled();
    // Hverken »Øvetilstand: ville …« eller »… tilføjet«: kvitteringens plads er der, men tom.
    expect(document.querySelector('[data-kvittering]')!.textContent).toBe('');
    // Læsekald (fx overblik) er fine; ingen skrive-RPC må være sendt.
    const navne = mocks.rpc.mock.calls.map((c) => String(c[0]));
    expect(navne.filter((n) => /tilfoej|ejerforhold|relation|slet|saet/.test(n))).toEqual([]);
  };

  test('dry-run: gods vælges, intet sendes, godssiden åbnes med personen valgt, ikke_gods vises ikke', async () => {
    await vaelgGods(false);
  });

  test('LIVE: gods vælges, intet sendes, godssiden åbnes med personen valgt', async () => {
    await vaelgGods(true);
  });

  test('et medlem (ikke redaktør) ser ikke knappen', async () => {
    mocks.currentSession.mockResolvedValue(session('medlem'));
    window.history.pushState(null, '', '/redaktion/person/70');
    render(<Redaktion />);
    await screen.findByText('Godser & besiddelser');
    await waitFor(() => expect(mocks.fetchSources).toHaveBeenCalled());
    expect(screen.queryByText('+ Tilføj gods (med kilde)')).toBeNull();
  });
});
