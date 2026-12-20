import { act, fireEvent, render, waitFor } from '@testing-library/react-native';

const mockFetch = jest.fn();
const mockLoad = jest.fn(() => Promise.resolve());
let mockSlags = 'gård';
let mockAuxLaest = true;
let mockPending: unknown = null;
let mockOnApplied: (() => void) | null = null;

jest.mock('../../../data/redaktionRead', () => ({
  fetchGodsEjerforhold: (...a: unknown[]) => mockFetch(...a),
}));
jest.mock('../../../store/useStore', () => ({
  useStore: (sel: (s: unknown) => unknown) => sel({
    redaktionAux: !mockAuxLaest ? null : {
      godsListe: [{ id: '3', navn: 'Testgård', slags: mockSlags, ownerCount: 0 }],
      kildeListe: [{ id: '12', titel: 'Testbogen', slags: 'bog', udgave: 'DAA 1900' }],
    },
    redaktionModel: { byId: { '7': { name: 'Testperson' } } },
    loadRedaktionModel: mockLoad,
  }),
}));
jest.mock('../SkrivePreviewSheet', () => ({
  SkrivePreviewSheet: ({ change, onApplied }: { change: unknown; onApplied: () => void }) => {
    mockPending = change; mockOnApplied = onApplied; return null;
  },
}));
jest.mock('../PersonPicker', () => ({ PersonPicker: () => null }));

import { EjereSektion } from '../EjereSektion';

beforeEach(() => {
  mockFetch.mockReset(); mockLoad.mockClear(); mockSlags = 'gård'; mockAuxLaest = true; mockPending = null; mockOnApplied = null;
});

describe('EjereSektion (#749)', () => {
  it('viser ejere (udgave — ved null) og Tilføj ejer', async () => {
    mockFetch.mockResolvedValue([
      { relationId: '1', personId: '7', rolle: 'ejer', periode: '1700-1720', udgave: 'DAA 1900' },
      { relationId: '2', personId: '8', rolle: 'ejer', periode: null, udgave: null },
    ]);
    const view = render(<EjereSektion godsId="3" />);
    await waitFor(() => expect(view.getByText(/Testperson/)).toBeTruthy());
    expect(view.getByText(/#8/)).toBeTruthy();
    expect(view.getByText('Udgave: DAA 1900')).toBeTruthy();
    expect(view.getByText(/Testperson · Ejer/)).toBeTruthy(); // rollens label, ikke koden
    expect(view.getByText('—')).toBeTruthy(); // række 2: periode null
    expect(view.getByText('Udgave: —')).toBeTruthy();
    expect(view.getByText('+ Tilføj ejer')).toBeTruthy();
  });

  it('skjuler Tilføj ejer for ikke_gods', async () => {
    mockSlags = 'ikke_gods';
    mockFetch.mockResolvedValue([]);
    const view = render(<EjereSektion godsId="3" />);
    await waitFor(() => expect(mockFetch).toHaveBeenCalled());
    expect(view.queryByText('+ Tilføj ejer')).toBeNull();
  });

  it('fejl ved hentning', async () => {
    mockFetch.mockRejectedValue(new Error('x'));
    const view = render(<EjereSektion godsId="3" />);
    await waitFor(() => expect(view.getByText('Kunne ikke hente ejerne')).toBeTruthy());
  });

  it('åbner ikke automatisk, når aux ikke er indlæst eller godset er ikke_gods', async () => {
    mockFetch.mockResolvedValue([]);
    mockAuxLaest = false;
    const a = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(mockFetch).toHaveBeenCalled());
    await act(async () => { await new Promise((r) => setTimeout(r, 20)); });
    expect(a.queryByText('Tilføj ejer')).toBeNull();
    a.unmount();
    mockAuxLaest = true; mockSlags = 'ikke_gods';
    const b = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await act(async () => { await new Promise((r) => setTimeout(r, 20)); });
    expect(b.queryByText('Tilføj ejer')).toBeNull();
  });

  it('forvalgtPersonId åbner arket med personen valgt', async () => {
    mockFetch.mockResolvedValue([]);
    const view = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(view.getByText('Tilføj ejer')).toBeTruthy());
    expect(view.getByText('Testperson')).toBeTruthy();
  });

  it('efter LIVE genindlæses modellen og listen hentes igen', async () => {
    mockFetch.mockResolvedValue([]);
    const view = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(view.getByText('Tilføj ejer')).toBeTruthy());
    fireEvent.press(view.getByText('Testbogen · DAA 1900'));
    fireEvent.changeText(view.getByPlaceholderText('Bogens ordlyd'), 'ejede gården');
    fireEvent.press(view.getByText('Gem'));
    expect(mockPending).toMatchObject({
      art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: '3',
      payload: { personId: '7', sourceId: '12', citat: 'ejede gården' },
    });
    mockFetch.mockClear();
    await act(async () => { mockOnApplied!(); });
    expect(mockLoad).toHaveBeenCalledWith(true);
    await waitFor(() => expect(mockFetch).toHaveBeenCalledWith('3'));
  });
});
