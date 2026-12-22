// @vitest-environment jsdom
// #554 trin 1: Majorater viser gårdene under et majorat over tid (kronologisk, med periode og kilde), og et
// gods viser de majorater, det har hørt under. Eksempeldata er opdigtede.
import { render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { RedSession } from '../data/auth';
import type { HoererUnder } from '../data/redaktionRead';

const mocks = vi.hoisted(() => ({
  currentSession: vi.fn(),
  fetchRedaktionPersoner: vi.fn(),
  fetchSources: vi.fn(),
  fetchEntityRecords: vi.fn(),
  fetchHoererUnder: vi.fn(),
  fetchForaeldreKonfliktAntal: vi.fn(),
  fetchRedObjectMedia: vi.fn(),
  loadModel: vi.fn(),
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
  fetchRedaktionPersoner: mocks.fetchRedaktionPersoner,
  fetchSources: mocks.fetchSources,
  fetchEntityRecords: mocks.fetchEntityRecords,
  fetchHoererUnder: mocks.fetchHoererUnder,
  fetchForaeldreKonfliktAntal: mocks.fetchForaeldreKonfliktAntal,
  fetchRedObjectMedia: mocks.fetchRedObjectMedia,
  fetchGodsEjerforhold: vi.fn().mockResolvedValue([]),
}));
vi.mock('../data/model', () => ({ loadModel: mocks.loadModel }));
vi.mock('../data/historik', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../data/historik')>()),
  hentHistorik: vi.fn().mockResolvedValue({ saet: [], naeste_foer_id: null }),
}));

import Redaktion from '../Redaktion';
import { sorterHoererUnder } from '../data/redaktionRead';

const session = (role: string): RedSession => ({ email: 'red@example.dk', role, userId: 'u1' });
const kobling = (o: Partial<HoererUnder> & { relationId: number; gaardNavn: string; periode: string }): HoererUnder => ({
  gaardId: String(o.relationId + 100), majoratId: '9', majoratNavn: 'Grevskabet Prøvested',
  fraAar: /\d{4}/.exec(o.periode) ? Number(/\d{4}/.exec(o.periode)![0]) : null, kilder: [], ...o,
});

describe('sorterHoererUnder', () => {
  test('kronologisk efter første årstal, ukendt periode sidst, ellers efter navn', () => {
    const rows = [
      kobling({ relationId: 1, gaardNavn: 'Øgård', periode: '1750-' }),
      kobling({ relationId: 2, gaardNavn: 'Bgård', periode: '' }),
      kobling({ relationId: 3, gaardNavn: 'Agård', periode: '1700-1800' }),
      kobling({ relationId: 4, gaardNavn: 'Cgård', periode: '1700-1750' }),
    ];
    expect(sorterHoererUnder(rows, (r) => r.gaardNavn).map((r) => r.gaardNavn)).toEqual(['Agård', 'Cgård', 'Øgård', 'Bgård']);
  });
});

describe('Majorater i redaktionen', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    window.localStorage.clear();
    mocks.currentSession.mockResolvedValue(session('redaktion'));
    mocks.fetchRedaktionPersoner.mockResolvedValue([]);
    mocks.fetchSources.mockResolvedValue([{ id: 3, titel: 'Prøveårbogen', udgave: 'Prøveudgave 1900', slags: 'DAA-udgave', aar: 1900 }]);
    mocks.fetchForaeldreKonfliktAntal.mockResolvedValue(0);
    mocks.fetchRedObjectMedia.mockResolvedValue([]);
    mocks.loadModel.mockResolvedValue(null);
  });

  test('et majorat viser sine gårde kronologisk med periode, kilde og link til godset', async () => {
    window.history.pushState(null, '', '/redaktion/majorat/9');
    mocks.fetchEntityRecords.mockResolvedValue([{ id: '9', label: 'Grevskabet Prøvested', sub: 'grevskab', badge: '⚜' }]);
    mocks.fetchHoererUnder.mockResolvedValue([
      kobling({ relationId: 1, gaardNavn: 'Senere Gård', periode: '1760-' }),
      kobling({ relationId: 2, gaardNavn: 'Hovedgården', periode: '1720-1900', kilder: [{ sourceId: 3, citat: null }] }),
    ]);
    render(<Redaktion />);
    const afsnit = (await screen.findByText('Gårde og byejendomme under majoratet')).nextElementSibling as HTMLElement;
    const links = await within(afsnit).findAllByRole('link');
    expect(links.map((a) => a.textContent)).toEqual(['Hovedgården', 'Senere Gård']);
    expect(links[0].getAttribute('href')).toBe('/redaktion/estate/102');
    expect(within(afsnit).getByText('1720-1900')).toBeTruthy();
    expect(within(afsnit).getByText('Prøveudgave 1900')).toBeTruthy();
    expect(mocks.fetchHoererUnder).toHaveBeenCalledWith('majorat', '9');
  });

  test('en hentefejl vises som fejl, ikke som »ingen gårde«', async () => {
    window.history.pushState(null, '', '/redaktion/majorat/9');
    mocks.fetchEntityRecords.mockResolvedValue([{ id: '9', label: 'Grevskabet Prøvested', sub: 'grevskab', badge: '⚜' }]);
    mocks.fetchHoererUnder.mockRejectedValue(new Error('permission denied'));
    render(<Redaktion />);
    expect(await screen.findByText(/Kunne ikke hente koblingerne/)).toBeTruthy();
    expect(screen.queryByText(/Ingen gårde eller byejendomme er registreret/)).toBeNull();
  });

  test('et gods viser de majorater, det har hørt under, og intet afsnit når der ingen er', async () => {
    window.history.pushState(null, '', '/redaktion/estate/102');
    mocks.fetchEntityRecords.mockResolvedValue([{ id: '102', label: 'Hovedgården', sub: 'gård', badge: '⌂' }]);
    mocks.fetchHoererUnder.mockResolvedValue([kobling({ relationId: 2, gaardNavn: 'Hovedgården', periode: '1720-1900' })]);
    const { unmount } = render(<Redaktion />);
    const link = await screen.findByRole('link', { name: 'Grevskabet Prøvested' });
    expect(link.getAttribute('href')).toBe('/redaktion/majorat/9');
    expect(mocks.fetchHoererUnder).toHaveBeenCalledWith('gaard', '102');
    unmount();

    mocks.fetchHoererUnder.mockResolvedValue([]);
    render(<Redaktion />);
    await screen.findByText('Navn og art');
    await waitFor(() => expect(mocks.fetchHoererUnder).toHaveBeenCalledTimes(2));
    expect(screen.queryByText('Hører under majorat')).toBeNull();
  });
});
