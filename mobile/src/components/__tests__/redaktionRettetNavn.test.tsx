// R39-10 (#860): et rettet eller fortrudt navn vises uden genstart af appen, også på »Familie«. Personerne er opdigtede.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react-native';
import { Alert } from 'react-native';

const mockLoad = jest.fn();
const mockFamilie = jest.fn();
let mockGemt: (result?: unknown) => unknown;
jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({
  // Biografien har sit eget ark uden onError; kun skærmens ark skal fanges.
  SkrivePreviewSheet: (p: { onApplied: typeof mockGemt; onError?: unknown }) => { if (p.onError) mockGemt = p.onApplied; return null; },
}));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn(), signOut: () => Promise.resolve({ error: null }) } },
}));
jest.mock('../../data/redaktionRead', () => {
  const venter = () => new Promise(() => undefined);
  return {
    ...jest.requireActual('../../data/redaktionRead'),
    fetchPersonEvidence: venter, fetchPersonRelationer: venter, fetchHaendelserForPerson: venter,
    fetchStoriesForPerson: venter, fetchForaeldreUkendtMarkering: venter, fetchSammeSomLinks: venter,
    fetchForaeldreSlot: venter, fetchBarnFamilie: venter, fetchPersonMedia: venter, fetchPersonPrivat: venter,
    fetchPersonFamilie: (...a: unknown[]) => mockFamilie(...a),
    fetchNarrativeEditorState: () => Promise.resolve({ kind: 'editable', sourceId: 1, tekst: 'Gemt tekst', privat: false, side: '' }),
    fetchHistorik: () => Promise.resolve([]), fetchDoedeLinks: () => Promise.resolve([]),
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import HistorikSkaerm from '../../app/redaktion/historik/[id]';
import { useStore } from '../../store/useStore';

const svar = (name: string) => ({
  db: { persons: [{ id: '-1', name, born: null, died: null, years: '', title: '', bio: '', privat: false }],
    unions: [], parentChild: [] },
  aux: { sourcesBy: {}, godsListe: [], kildeListe: [], orgListe: [], medieListe: [], vaabenListe: [] },
});
const navnIStoren = () => useStore.getState().redaktionModel?.byId['-1']?.name;

beforeEach(async () => {
  jest.spyOn(Alert, 'alert').mockReset();
  mockFamilie.mockReset().mockResolvedValue({ somPartner: [], somBarn: [] });
  mockLoad.mockReset().mockResolvedValue(svar('Eksempel Gammel'));
  useStore.setState({ session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null,
    redaktionModel: null, redaktionAux: null, redaktionStatus: 'idle' });
  await useStore.getState().loadRedaktionModel();
});

test('efter et gem står det nye navn i overskriften, »Familie« hentes med det, og ugemt tekst består', async () => {
  render(<PersonEditor />);
  fireEvent.changeText(await screen.findByDisplayValue('Gemt tekst'), 'Ugemt tekst');
  expect(screen.getByText('Eksempel Gammel')).toBeTruthy();
  mockLoad.mockResolvedValue(svar('Eksempel Ny'));
  await act(async () => { await mockGemt(); });
  expect(await screen.findByText('Eksempel Ny')).toBeTruthy();
  expect(screen.queryByText('Eksempel Gammel')).toBeNull();
  await waitFor(() => expect(mockFamilie.mock.lastCall![1].byId['-1'].name).toBe('Eksempel Ny'));
  expect(screen.getByDisplayValue('Ugemt tekst')).toBeTruthy();
});

test('to hurtige gem: et sent svar på det første lægger ikke et ældre navn tilbage', async () => {
  render(<PersonEditor />);
  await screen.findByText('Eksempel Gammel');
  let landFoerste!: (v: unknown) => void;
  mockLoad.mockReturnValueOnce(new Promise((r) => { landFoerste = r; })).mockResolvedValueOnce(svar('Eksempel Nyest'));
  await act(async () => { await mockGemt(); await mockGemt(); });
  expect(await screen.findByText('Eksempel Nyest')).toBeTruthy();
  await act(async () => { landFoerste(svar('Eksempel Mellem')); });
  await act(async () => { await new Promise((f) => setTimeout(f, 50)); });
  expect(screen.getByText('Eksempel Nyest')).toBeTruthy();
  expect(Alert.alert).not.toHaveBeenCalled();
});

test('kan navnet ikke hentes efter et gem, siges det', async () => {
  render(<PersonEditor />);
  await screen.findByText('Eksempel Gammel');
  mockLoad.mockRejectedValue(new Error('net'));
  await act(async () => { await mockGemt(); });
  await waitFor(() => expect(Alert.alert).toHaveBeenCalledTimes(1));
  expect(screen.getByText('Eksempel Gammel')).toBeTruthy();
});

test('en fortrydelse i historikken henter også navnet igen', async () => {
  render(<HistorikSkaerm />);
  await screen.findByText('Ingen ændringer registreret.');
  mockLoad.mockResolvedValue(svar('Eksempel Fortrudt'));
  await act(async () => { await mockGemt(); });
  await waitFor(() => expect(navnIStoren()).toBe('Eksempel Fortrudt'));
});
