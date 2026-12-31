// R39-10 (#860): et rettet eller fortrudt navn vises uden genstart af appen, også på »Familie«. Personerne er opdigtede.
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react-native';
import { Alert } from 'react-native';

const mockLoad = jest.fn();
const mockFamilie = jest.fn();
let mockGemt: (result?: unknown) => unknown;
let mockUdenSvar: () => void;
let mockFokus: () => void;
const mockEvidens = jest.fn();
const mockHaendelser = jest.fn();
const mockHistorier = jest.fn();
const mockRelationer = jest.fn();
const mockSletPreview = jest.fn();
jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: (f: () => void) => { mockFokus = f; },
  Stack: Object.assign(() => null, { Screen: () => null }),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({
  // Biografien har sit eget ark uden onError; kun skærmens ark skal fanges.
  SkrivePreviewSheet: (p: { onApplied: typeof mockGemt; onUafklaret: () => void; onError?: unknown }) => {
    if (p.onError) { mockGemt = p.onApplied; mockUdenSvar = p.onUafklaret; }
    return null;
  },
}));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn(), signOut: () => Promise.resolve({ error: null }) } },
}));
jest.mock('../../data/redaktionWrite', () => ({
  ...jest.requireActual('../../data/redaktionWrite'), submitChange: () => Promise.resolve({ dryRun: false }),
}));
jest.mock('../../data/redaktionRead', () => {
  const venter = () => new Promise(() => undefined);
  return {
    ...jest.requireActual('../../data/redaktionRead'),
    fetchPersonEvidence: (...a: unknown[]) => mockEvidens(...a), fetchPersonRelationer: (...a: unknown[]) => mockRelationer(...a),
    fetchHaendelserForPerson: (...a: unknown[]) => mockHaendelser(...a),
    fetchStoriesForPerson: (...a: unknown[]) => mockHistorier(...a), fetchForaeldreUkendtMarkering: venter, fetchSammeSomLinks: venter,
    fetchForaeldreSlot: venter, fetchBarnFamilie: venter, fetchPersonMedia: venter, fetchPersonPrivat: venter,
    fetchPersonFamilie: (...a: unknown[]) => mockFamilie(...a),
    fetchNarrativeEditorState: () => Promise.resolve({ kind: 'editable', sourceId: 1, tekst: 'Gemt tekst', privat: false, side: '' }),
    fetchKonflikter: () => Promise.resolve([{ personId: '-1', factId: 1, felt: 'navn' }]),
    fetchSletPreview: (...a: unknown[]) => mockSletPreview(...a),
    fetchHistorik: () => Promise.resolve([]), fetchDoedeLinks: () => Promise.resolve([]),
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import HistorikSkaerm from '../../app/redaktion/historik/[id]';
import RedaktionLayout from '../../app/redaktion/_layout';
import Dashboard from '../../app/redaktion/(red-tabs)/index';
import { SletBekraeftSheet } from '../redaktion/SletBekraeftSheet';
import { genindlaesRedaktion } from '../../store/genindlaesRedaktion';
import { useStore } from '../../store/useStore';

const svar = (name: string) => ({
  db: { persons: [{ id: '-1', name, born: null, died: null, years: '', title: '', bio: '', privat: false }],
    unions: [], parentChild: [] },
  aux: { sourcesBy: {}, godsListe: [], kildeListe: [], orgListe: [], medieListe: [], vaabenListe: [] },
});
const sletPreview = { antalRelationer: 1, antalFacts: 0, antalNarrativer: 0, antalBindinger: 0, antalMedlemskaber: 0,
  relationer: [{ rolle: 'partner', retning: 'ud', modpartId: -1 }], kanFortrydes: true, aarsag: null, spaerring: null };
const navnIStoren = () => useStore.getState().redaktionModel?.byId['-1']?.name;

beforeEach(async () => {
  jest.spyOn(Alert, 'alert').mockReset();
  mockEvidens.mockReset().mockReturnValue(new Promise(() => undefined));
  mockHaendelser.mockReset().mockResolvedValue([]);
  mockHistorier.mockReset().mockResolvedValue([]);
  mockRelationer.mockReset().mockResolvedValue([]);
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

test('trykkes der på et ark fra før hentningen landede, hentes »Familie« og relationer stadig med de nyeste navne', async () => {
  render(<PersonEditor />);
  await screen.findByText('Eksempel Gammel');
  const gammeltArk = mockGemt;
  mockLoad.mockResolvedValue(svar('Eksempel Ny'));
  await act(async () => { await mockGemt(); });
  await screen.findByText('Eksempel Ny');
  mockLoad.mockReturnValue(new Promise(() => undefined));
  await act(async () => { await gammeltArk(); });
  expect(mockFamilie.mock.lastCall![1].byId['-1'].name).toBe('Eksempel Ny');
  expect(mockRelationer.mock.lastCall![1]).toBe(useStore.getState().redaktionAux);
});

test('når skærmen får fokus igen, hentes oplysninger, hændelser og historier også', async () => {
  render(<PersonEditor />);
  await screen.findByText('Eksempel Gammel');
  act(() => mockFokus()); // første fokus ved åbningen
  const kald = () => [mockEvidens, mockHaendelser, mockHistorier].map((m) => m.mock.calls.length);
  const foer = kald();
  await act(async () => { mockFokus(); });
  expect(kald()).toEqual(foer.map((n) => n + 1));
});

test('forsidens »Til gennemsyn« og sletteboksen viser redaktionens navn, ikke læsernes ældre', async () => {
  const laeser = { persons: [], byId: { '-1': { id: '-1', name: 'Eksempel Gammel' } } } as never;
  useStore.setState({ model: laeser });
  mockLoad.mockResolvedValue(svar('Eksempel Ny'));
  await useStore.getState().loadRedaktionModel(true);
  const forside = render(<Dashboard />);
  expect(await screen.findByText('Eksempel Ny')).toBeTruthy();
  forside.unmount();
  mockSletPreview.mockResolvedValue(sletPreview);
  render(<SletBekraeftSheet personId="-2" onClose={jest.fn()} onDeleted={jest.fn()} onUafklaret={jest.fn()} />);
  expect(await screen.findByText(/Eksempel Ny/)).toBeTruthy();
});

test('fejler genhentningen ved fokus, bliver ugemt tekst i et faktakort stående, også efter »Prøv igen«', async () => {
  const log = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  const evidens = { koen: null, kanSes: true, felter: { titel: [{ felt: 'titel', faktatype: 'titel', factId: 5, konklusionAssertionId: 6,
    oplysninger: [{ assertionId: 6, vaerdi: 'Eksempeltitel', kilder: [], erKonklusion: true }], uenig: false, stedId: null, stedNavn: null }] } };
  mockEvidens.mockResolvedValue(evidens);
  render(<PersonEditor />);
  fireEvent.press((await screen.findAllByText('Eksempeltitel'))[0]);
  fireEvent.press(screen.getByText('+ Tilføj oplysning'));
  fireEvent.changeText(screen.getByPlaceholderText('Værdi'), 'Ugemt titel');
  act(() => mockFokus()); // første fokus ved åbningen
  mockEvidens.mockRejectedValue(new Error('net'));
  await act(async () => { mockFokus(); });
  expect(await screen.findByText(/Kunne ikke hente personens oplysninger/)).toBeTruthy();
  expect(screen.getByDisplayValue('Ugemt titel')).toBeTruthy();
  mockEvidens.mockResolvedValue(evidens);
  await act(async () => { fireEvent.press(screen.getAllByText('Prøv igen')[0]); });
  await waitFor(() => expect(screen.queryByText(/Kunne ikke hente personens oplysninger/)).toBeNull());
  expect(screen.getByDisplayValue('Ugemt titel')).toBeTruthy();
  log.mockRestore();
});

test.each([['personskærmen', PersonEditor], ['historikken', HistorikSkaerm]])('går svaret på et gem tabt på %s, hentes navnet også', async (_, Skaerm) => {
  render(<Skaerm />);
  await waitFor(() => expect(mockUdenSvar).toBeDefined());
  mockLoad.mockResolvedValue(svar('Eksempel Ny'));
  await act(async () => { mockUdenSvar(); });
  await waitFor(() => expect(navnIStoren()).toBe('Eksempel Ny'));
  mockLoad.mockRejectedValue(new Error('net'));
  await act(async () => { mockUdenSvar(); });
  await waitFor(() => expect(Alert.alert).toHaveBeenCalledTimes(1));
  expect((Alert.alert as jest.Mock).mock.calls[0][1]).not.toMatch(/er gemt/); // det ved appen ikke
});

test('efter en sletning hentes listerne igen', async () => {
  useStore.setState({ dryRun: false });
  mockSletPreview.mockResolvedValue(sletPreview);
  render(<PersonEditor />);
  fireEvent.press(await screen.findByText(/Slet person$/));
  fireEvent.press(await screen.findByText('Jeg bekræfter at personen skal slettes'));
  mockLoad.mockClear();
  await act(async () => { fireEvent.press(screen.getByText(/Slet \(kan fortrydes\)/)); });
  await waitFor(() => expect(mockLoad).toHaveBeenCalledTimes(1));
  useStore.setState({ dryRun: true });
});

test('fejler genhentningen, siger afsnittet, at det viste er hentet før', async () => {
  const log = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  render(<PersonEditor />);
  await screen.findByText('Eksempel Gammel');
  act(() => mockFokus());
  mockHistorier.mockRejectedValue(new Error('net'));
  await act(async () => { mockFokus(); });
  expect(await screen.findByText('Kunne ikke hente historierne. Du ser det, der blev hentet før.')).toBeTruthy();
  log.mockRestore();
});

test('mangler nogle af listerne, siges det, og et gem, der lander efter logout, siger intet', async () => {
  render(<RedaktionLayout />);
  expect(Alert.alert).not.toHaveBeenCalled();
  mockLoad.mockResolvedValue({ ...svar('Eksempel Ny'), ufuldstaendig: true });
  await act(async () => { await genindlaesRedaktion(); });
  expect(Alert.alert).toHaveBeenCalledWith('Nogle oplysninger mangler', expect.any(String), expect.any(Array));
  jest.mocked(Alert.alert).mockClear();
  mockLoad.mockClear().mockRejectedValue(new Error('net'));
  useStore.setState({ session: null, rolle: undefined });
  await act(async () => { await genindlaesRedaktion(); });
  expect(mockLoad).not.toHaveBeenCalled();
  expect(Alert.alert).not.toHaveBeenCalled();
});
