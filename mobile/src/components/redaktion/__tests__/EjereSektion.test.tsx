import { Modal } from 'react-native';
import { act, fireEvent, render, waitFor } from '@testing-library/react-native';

const mockFetch = jest.fn();
const mockLoad = jest.fn(() => Promise.resolve());
let mockSlags: string | undefined = 'gård';
let mockOnClose: (() => void) | null = null;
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
    redaktionModel: { byId: { '7': { name: 'Testperson', years: '1650–1720', privat: false }, '9': { name: 'Privatperson', years: '', privat: true } } },
  }),
}));
jest.mock('../../../store/genindlaesRedaktion', () => ({ genindlaesRedaktion: () => mockLoad() }));
jest.mock('../SkrivePreviewSheet', () => ({
  SkrivePreviewSheet: ({ change, onApplied, onClose }: { change: unknown; onApplied: () => void; onClose: () => void }) => {
    mockPending = change; mockOnApplied = onApplied; mockOnClose = onClose; return null;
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
    expect(view.getByText('Testperson (1650–1720) #7 · Ejer')).toBeTruthy(); // rollens label, ikke koden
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
    expect(view.getByText('Ingen ejere registreret.')).toBeTruthy();
  });

  it('fejl ved hentning', async () => {
    mockFetch.mockRejectedValue(new Error('x'));
    const view = render(<EjereSektion godsId="3" />);
    await waitFor(() => expect(view.getByText('Kunne ikke hente ejerne')).toBeTruthy());
  });

  it('åbner aldrig af sig selv; den fremhævede knap vises kun med forvalgt person, aux indlæst og ikke ikke_gods', async () => {
    mockFetch.mockResolvedValue([]);
    const a = render(<EjereSektion godsId="3" />);
    await waitFor(() => expect(mockFetch).toHaveBeenCalled());
    expect(a.queryByText(/som ejer/)).toBeNull();
    a.unmount();

    const b = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(b.getByText('+ Tilføj Testperson som ejer')).toBeTruthy());
    expect(b.queryByText('Tilføj ejer')).toBeNull(); // arket er ikke åbnet
    b.unmount();

    mockAuxLaest = false;
    const c = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(mockFetch).toHaveBeenCalled());
    expect(c.queryByText(/som ejer/)).toBeNull();
    c.unmount();

    mockAuxLaest = true; mockSlags = 'ikke_gods';
    const d = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(mockFetch).toHaveBeenCalled());
    expect(d.queryByText(/som ejer/)).toBeNull();
  });

  it('den fremhævede knap åbner arket med personen valgt; + Tilføj ejer åbner uden', async () => {
    mockFetch.mockResolvedValue([]);
    const view = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(view.getByText('+ Tilføj Testperson som ejer')).toBeTruthy());
    fireEvent.press(view.getByText('+ Tilføj Testperson som ejer'));
    expect(view.getByText('Tilføj ejer')).toBeTruthy();
    expect(view.getByText('Testperson')).toBeTruthy();
    fireEvent.press(view.getByText('Annullér'));
    fireEvent.press(view.getByText('+ Tilføj ejer'));
    expect(view.getByText('Vælg person')).toBeTruthy();
  });

  it('efter LIVE genindlæses modellen og listen hentes igen', async () => {
    mockFetch.mockResolvedValue([]);
    const view = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(view.getByText('+ Tilføj Testperson som ejer')).toBeTruthy());
    fireEvent.press(view.getByText('+ Tilføj Testperson som ejer'));
    fireEvent.press(view.getByText('DAA 1900'));
    fireEvent.changeText(view.getByPlaceholderText('Bogens ordlyd'), 'ejede gården');
    fireEvent.press(view.getByText('Gem'));
    expect(mockPending).toMatchObject({
      art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: '3',
      payload: { personId: '7', sourceId: '12', citat: 'ejede gården' },
    });
    mockFetch.mockClear();
    await act(async () => { mockOnApplied!(); });
    expect(mockLoad).toHaveBeenCalledTimes(1);
    await waitFor(() => expect(mockFetch).toHaveBeenCalledWith('3'));
    // I2: arket lukkes først ved LIVE; I3: den fremhævede knap skjules efter gem
    expect(view.queryByText('Vælg person')).toBeNull();
    expect(view.queryByText('+ Tilføj Testperson som ejer')).toBeNull();
  });

  it('I2: arket består skjult under preview; felterne er intakte, når preview lukkes uden LIVE', async () => {
    mockFetch.mockResolvedValue([]);
    const view = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(view.getByText('+ Tilføj Testperson som ejer')).toBeTruthy());
    fireEvent.press(view.getByText('+ Tilføj Testperson som ejer'));
    fireEvent.press(view.getByText('DAA 1900'));
    fireEvent.changeText(view.getByPlaceholderText('Bogens ordlyd'), 'ejede gården');
    fireEvent.press(view.getByText('Gem'));
    expect(mockPending).not.toBeNull();
    expect(view.UNSAFE_getByType(Modal).props.visible).toBe(false);
    act(() => { mockOnClose!(); }); // dry-run lukket
    expect(view.UNSAFE_getByType(Modal).props.visible).toBe(true);
    expect(view.getByDisplayValue('ejede gården')).toBeTruthy();
    expect(view.getByText('● DAA 1900')).toBeTruthy();
  });

  it('M2: ingen tilføj-knapper, mens godsets slags er ukendt', async () => {
    mockSlags = undefined;
    mockFetch.mockResolvedValue([]);
    const view = render(<EjereSektion godsId="3" forvalgtPersonId="7" />);
    await waitFor(() => expect(mockFetch).toHaveBeenCalled());
    expect(view.queryByText('+ Tilføj ejer')).toBeNull();
    expect(view.queryByText(/som ejer/)).toBeNull();
  });

  it('M3: en fejlet genhentning rydder de gamle rækker', async () => {
    mockFetch.mockResolvedValueOnce([{ relationId: '1', personId: '7', rolle: 'ejer', periode: null, udgave: null }]);
    const view = render(<EjereSektion godsId="3" />);
    await waitFor(() => expect(view.getByText(/Testperson/)).toBeTruthy());
    mockFetch.mockRejectedValueOnce(new Error('x'));
    await act(async () => { mockOnApplied!(); });
    await waitFor(() => expect(view.getByText('Kunne ikke hente ejerne')).toBeTruthy());
    expect(view.queryByText(/Testperson/)).toBeNull();
  });

  it('M4: privat-markør og tom tilstand', async () => {
    mockFetch.mockResolvedValueOnce([{ relationId: '1', personId: '9', rolle: 'ejer', periode: null, udgave: null }]);
    const view = render(<EjereSektion godsId="3" />);
    await waitFor(() => expect(view.getByText('Privatperson #9 · privat · Ejer')).toBeTruthy());
  });
});
