// R39-13 (#860): en genindlæsning af redaktionens data må ikke fjerne skærmen og dermed tekst, der ikke er gemt; og en
// fejlet hentning skal kunne prøves igen. Personen er opdigtet.
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { Alert } from 'react-native';

const mockLoad = jest.fn();
jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1', type: 'gods' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: () => null }));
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
    fetchPersonFamilie: venter, fetchPersonMedia: venter, fetchPersonPrivat: venter,
    fetchNarrativeEditorState: () => Promise.resolve({ kind: 'editable', sourceId: 1, tekst: 'Gemt tekst', privat: false, side: '' }),
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import EntitetListe from '../../app/redaktion/entitet/[type]';
import Entiteter from '../../app/redaktion/(red-tabs)/entiteter';
import { genindlaesRedaktion } from '../../store/genindlaesRedaktion';
import { useStore } from '../../store/useStore';

const svar = () => ({
  db: { persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
    unions: [], parentChild: [] },
  aux: { sourcesBy: {}, godsListe: [], kildeListe: [], orgListe: [], medieListe: [], vaabenListe: [] },
});

beforeEach(async () => {
  jest.spyOn(Alert, 'alert').mockReset();
  mockLoad.mockReset().mockResolvedValue(svar());
  useStore.setState({ session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null,
    redaktionModel: null, redaktionAux: null, redaktionStatus: 'idle' });
});

const skriv = async () => {
  await useStore.getState().loadRedaktionModel();
  render(<PersonEditor />);
  fireEvent.changeText(await screen.findByDisplayValue('Gemt tekst'), 'Ugemt tekst');
};

test('ugemt tekst bliver stående, mens data hentes igen, og efter svaret', async () => {
  await skriv();
  let land!: (v: unknown) => void;
  mockLoad.mockReturnValue(new Promise((r) => { land = r; }));
  let hentning!: Promise<unknown>;
  act(() => { hentning = genindlaesRedaktion(); });
  expect(screen.getByDisplayValue('Ugemt tekst')).toBeTruthy();
  await act(async () => { land(svar()); await hentning; });
  expect(screen.getByDisplayValue('Ugemt tekst')).toBeTruthy();
  expect(Alert.alert).not.toHaveBeenCalled();
});

test('fejler genindlæsningen, bliver teksten stående, og redaktøren får besked og kan prøve igen', async () => {
  await skriv();
  mockLoad.mockRejectedValue(new Error('net'));
  await act(async () => { await genindlaesRedaktion(); });
  expect(screen.getByDisplayValue('Ugemt tekst')).toBeTruthy();
  const knapper = (Alert.alert as jest.Mock).mock.calls[0][2] as { text: string; onPress?: () => void }[];
  mockLoad.mockClear().mockResolvedValue(svar());
  await act(async () => { knapper.find((k) => k.text === 'Prøv igen')!.onPress!(); });
  expect(mockLoad).toHaveBeenCalledTimes(1);
  expect(Alert.alert).toHaveBeenCalledTimes(1);
});

test('logout under genindlæsningen giver ingen fejlbesked', async () => {
  await useStore.getState().loadRedaktionModel();
  let fejl!: (e: unknown) => void;
  mockLoad.mockReturnValue(new Promise((_, r) => { fejl = r; }));
  const hentning = genindlaesRedaktion();
  await useStore.getState().doSignOut();
  fejl(new Error('net'));
  await hentning;
  expect(Alert.alert).not.toHaveBeenCalled();
});

test.each([['personen', PersonEditor], ['listen', EntitetListe], ['oversigten', Entiteter]])(
  'fejler den første hentning, kan den prøves igen fra %s', async (_navn, Skaerm) => {
    mockLoad.mockRejectedValue(new Error('net'));
    await useStore.getState().loadRedaktionModel();
    render(<Skaerm />);
    expect(screen.getByText('Kunne ikke hente redaktion-data.')).toBeTruthy();
    mockLoad.mockResolvedValue(svar());
    await act(async () => { fireEvent.press(screen.getByText('Prøv igen')); });
    expect(screen.queryByText('Kunne ikke hente redaktion-data.')).toBeNull();
    expect(useStore.getState().redaktionStatus).toBe('ready');
  });
