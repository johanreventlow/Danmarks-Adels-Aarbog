// R39-03 (#860): »Bekræft samme« skal lægge den ÆLDRE udgaves person ind under den nyeste, uanset hvilken udgave
// der er valgt. Alle personer er opdigtede.
import { fireEvent, render, waitFor } from '@testing-library/react-native';

const mockHent = { graf: jest.fn() };
let mockUdenfor: string[] = [];
let mockChange: { subjektId?: string; payload?: unknown } | null = null;
const mockPerson = (id: string, navn: string, sourceIds: number[]) => ({
  id, navn, fuldtNavn: navn, sourceIds, koen: 'k', bogReferencer: [],
  foedsel: { date_min: '1700-01-01', date_max: '1700-12-31' }, doed: { date_min: '1760-01-01', date_max: '1760-12-31' },
});

jest.mock('../../data/redaktionRead', () => ({
  fetchSources: async () => [{ id: 1, titel: 'Eksempelbog', udgave: 'Gammel bog', aar: 1939 }, { id: 2, titel: 'Eksempelbog', udgave: 'Ny bog', aar: 2018 }],
  fetchMatchPersoner: async () => ([
    mockPerson('18', 'Anna Eksempel', [2]), mockPerson('39', 'Anna Eksempel', [1]),
    // Ægtefællen uden eget nummer i 1939-bogen; hendes mand (40) står i den.
    mockPerson('28', 'Rigmor Prøvesen', [2]), mockPerson('41', 'Rigmor Prøvesen', []),
    { ...mockPerson('40', 'Bent Attrap', [1]), koen: 'm' },
  ]).map((p) => ({ ...p, udenforMatchning: mockUdenfor.includes(p.id), ...(mockUdenfor.includes(p.id) ? { slaegtUdenModpart: true } : {}) })),
  fetchIkkeSammeSomPar: async () => [],
  fetchSammeSomPar: async () => [],
  fetchFamilyGraph: () => mockHent.graf(),
}));
let mockBruger = 'u1';
jest.mock('../../store/useStore', () => ({ useStore: (sel: (s: unknown) => unknown) => sel({ rolle: 'redaktion', session: { user: { id: mockBruger } } }) }));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({
  SkrivePreviewSheet: ({ change }: { change: typeof mockChange }) => { mockChange = change; return null; },
}));

import SammenlignUdgaver from '../../app/redaktion/sammenlign';

beforeEach(() => {
  mockUdenfor = [];
  mockChange = null;
  mockBruger = 'u1';
  mockHent.graf.mockReset().mockResolvedValue({ unions: [{ id: 'f1', p1: '40', p2: '41', p2_name: null, year: null }], parentChild: [] });
});

const trykVed = async (udgave: string, nr: number) => {
  const view = render(<SammenlignUdgaver />);
  await waitFor(() => expect(view.getAllByText('Bekræft samme').length).toBeGreaterThan(1));
  fireEvent.press(view.getByText(udgave));
  await waitFor(() => expect(view.getAllByText('Bekræft samme').length).toBeGreaterThan(nr));
  const ud: unknown[] = [];
  for (const knap of view.getAllByText('Bekræft samme')) {
    fireEvent.press(knap);
    ud.push(mockChange?.payload);
    expect(mockChange?.subjektId).toBe((mockChange?.payload as { aliasId: string }).aliasId);
  }
  return ud;
};

describe('»Bekræft samme« på mobilen', () => {
  it('nyeste udgave valgt: personen fra 1939 lægges ind under den fra 2018', async () => {
    expect(await trykVed('Ny bog (2018)', 0)).toContainEqual({ aliasId: '39', objektId: '18' });
  });
  it('ældste udgave valgt: samme retning', async () => {
    expect(await trykVed('Gammel bog (1939)', 0)).toContainEqual({ aliasId: '39', objektId: '18' });
  });
  it('en ægtefælle uden eget nummer får udgaven fra sin partner', async () => {
    expect(await trykVed('Ny bog (2018)', 1)).toContainEqual({ aliasId: '41', objektId: '28' });
  });
  it('en slægt uden stamtavle i den anden udgave: hverken personen eller ægtefællen uden nummer foreslås', async () => {
    mockUdenfor = ['40'];
    const view = render(<SammenlignUdgaver />);
    await waitFor(() => expect(view.getAllByText('Bekræft samme').length).toBe(1)); // kun Anna; Rigmor er gift med 40
    expect(view.getByText(/^1 person er holdt ude, fordi/)).toBeTruthy();
  });
  it('en ventende ændring overlever ikke et brugerskift', async () => {
    const view = render(<SammenlignUdgaver />);
    fireEvent.press((await view.findAllByText('Bekræft samme'))[0]);
    expect(mockChange).not.toBeNull();
    mockBruger = 'u2';
    view.rerender(<SammenlignUdgaver />);
    expect(mockChange).toBeNull();
    await view.findAllByText('Bekræft samme');
  });
  it('kan ægteskaberne ikke hentes, vises en fejl og ingen knapper', async () => {
    mockHent.graf.mockRejectedValue(new Error('Eksempelfejl'));
    const view = render(<SammenlignUdgaver />);
    expect(await view.findByText(/Eksempelfejl/)).toBeTruthy();
    expect(view.queryByText('Bekræft samme')).toBeNull();
  });
});
