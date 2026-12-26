// R39-13 (#860): en genindlæsning af redaktionens data må ikke fjerne skærmen og dermed tekst, der ikke er gemt; og en
// fejlet hentning skal kunne prøves igen. Personen er opdigtet.
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { Alert, Modal } from 'react-native';

const mockLoad = jest.fn();
const mockPush = jest.fn();
let mockGemt: (result?: unknown) => Promise<void>;
jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1', type: 'gods' }),
  useRouter: () => ({ push: (...a: unknown[]) => mockPush(...a), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({
  SkrivePreviewSheet: (p: { onApplied: typeof mockGemt }) => { mockGemt = p.onApplied; return null; },
}));
let mockTidslinjeFejler = false;
let mockMarkering: () => Promise<unknown> = () => new Promise(() => undefined);
jest.mock('../redaktion/HaendelseTidslinje', () => ({
  HaendelseTidslinje: () => { if (mockTidslinjeFejler) throw new Error('eksempelfejl'); return null; },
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
    fetchStoriesForPerson: venter, fetchForaeldreUkendtMarkering: () => mockMarkering(), fetchSammeSomLinks: venter,
    fetchForaeldreSlot: venter, fetchBarnFamilie: venter,
    fetchPersonFamilie: venter, fetchPersonMedia: venter, fetchPersonPrivat: venter,
    fetchNarrativeEditorState: () => Promise.resolve({ kind: 'editable', sourceId: 1, tekst: 'Gemt tekst', privat: false, side: '' }),
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import EntitetListe from '../../app/redaktion/entitet/[type]';
import Entiteter from '../../app/redaktion/(red-tabs)/entiteter';
import { OpretSheet } from '../redaktion/OpretSheet';
import { SkrivePreviewSheet } from '../redaktion/SkrivePreviewSheet';
import { genindlaesRedaktion } from '../../store/genindlaesRedaktion';
import { useStore } from '../../store/useStore';

const svar = () => ({
  db: { persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
    unions: [], parentChild: [] },
  aux: { sourcesBy: {}, godsListe: [], kildeListe: [], orgListe: [], medieListe: [], vaabenListe: [] },
});

beforeEach(async () => {
  jest.spyOn(Alert, 'alert').mockReset();
  mockPush.mockReset();
  mockTidslinjeFejler = false;
  mockMarkering = () => new Promise(() => undefined);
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

test('en fejl i ét afsnit rammer kun afsnittet; den ugemte biografi består (R39-11)', async () => {
  await skriv();
  const log = jest.spyOn(console, 'error').mockImplementation(() => undefined);
  mockTidslinjeFejler = true;
  await act(async () => { await genindlaesRedaktion(); });
  expect(screen.getByText(/»Hændelser« kunne ikke vises/)).toBeTruthy();
  expect(screen.getByDisplayValue('Ugemt tekst')).toBeTruthy();
  mockTidslinjeFejler = false;
  fireEvent.press(screen.getByText('Prøv igen'));
  expect(screen.queryByText(/kunne ikke vises/)).toBeNull();
  expect(screen.getByDisplayValue('Ugemt tekst')).toBeTruthy();
  log.mockRestore();
});

test('»Forældre ukendt«: en hentefejl siges, og der kan ikke gemmes, før den gemte markering er hentet (R39-12)', async () => {
  const log = jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  mockMarkering = () => Promise.reject(new Error('eksempelfejl'));
  await useStore.getState().loadRedaktionModel();
  render(<PersonEditor />);
  expect(await screen.findByText(/Kunne ikke hente markeringen/)).toBeTruthy();
  expect(screen.queryByText(/^(Markér|Opdatér markering)$/)).toBeNull();
  mockMarkering = () => Promise.resolve({ factId: 1, assertionId: 2, grade: 'ingen forbindelse angivet', kilde: 'Opdigtet note' });
  fireEvent.press(screen.getByText('Prøv igen'));
  expect(await screen.findByText('Opdatér markering')).toBeTruthy();
  expect(screen.getByDisplayValue('Opdigtet note')).toBeTruthy();
  log.mockRestore();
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

const proevIgen = () => ((Alert.alert as jest.Mock).mock.calls[0][2] as { text: string; onPress?: () => void }[])
  .find((k) => k.text === 'Prøv igen')!.onPress!();

test('»Prøv igen« efter logout henter ikke som gæst', async () => {
  await useStore.getState().loadRedaktionModel();
  mockLoad.mockRejectedValue(new Error('net'));
  await genindlaesRedaktion();
  await useStore.getState().doSignOut();
  mockLoad.mockClear();
  proevIgen();
  expect(mockLoad).not.toHaveBeenCalled();
});

const opretPerson = async () => {
  await useStore.getState().loadRedaktionModel();
  const luk = jest.fn();
  render(<OpretSheet visible onClose={luk} />);
  fireEvent.press(screen.getByText('Person'));
  return luk;
};

test('en ny person åbnes, når data er hentet; fejler det, åbnes den efter »Prøv igen«', async () => {
  const luk = await opretPerson();
  mockLoad.mockRejectedValue(new Error('net'));
  await act(async () => { await mockGemt(-2); });
  expect(luk).toHaveBeenCalledTimes(1);
  expect(mockPush).not.toHaveBeenCalled();
  mockLoad.mockResolvedValue(svar());
  await act(async () => { proevIgen(); });
  expect(mockPush).toHaveBeenCalledWith('/redaktion/person/-2');
  expect(luk).toHaveBeenCalledTimes(1);
});

test('overtager en nyere hentning, åbnes den nye person uden fejlbesked', async () => {
  await opretPerson();
  let foerste!: (v: unknown) => void;
  mockLoad.mockReturnValueOnce(new Promise((r) => { foerste = r; }));
  const gem = mockGemt(-2);
  await act(async () => { expect(await useStore.getState().loadRedaktionModel(true)).toBe('ok'); foerste(svar()); await gem; });
  expect(Alert.alert).not.toHaveBeenCalled();
  expect(mockPush).toHaveBeenCalledWith('/redaktion/person/-2');
});

test('findes personen ikke i de hidtidige data, kan de hentes igen', async () => {
  mockLoad.mockResolvedValue({ ...svar(), db: { persons: [], unions: [], parentChild: [] } });
  await useStore.getState().loadRedaktionModel();
  render(<PersonEditor />);
  expect(screen.getByText('Personen blev ikke fundet.')).toBeTruthy();
  mockLoad.mockResolvedValue(svar());
  await act(async () => { fireEvent.press(screen.getByText('Prøv igen')); });
  expect(await screen.findByDisplayValue('Gemt tekst')).toBeTruthy();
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

test('fik oprettelsen intet svar, siger den udfyldte formular det', async () => {
  render(<OpretSheet visible onClose={() => {}} />);
  fireEvent.press(screen.getByText('Person'));
  fireEvent.changeText(screen.getByPlaceholderText('Navn'), 'Eksempel Bo');
  fireEvent.press(screen.getByText('Gennemse & opret'));
  const ark = screen.UNSAFE_getByType(SkrivePreviewSheet).props as { onUafklaret: () => void; onClose: () => void };
  await act(async () => { ark.onUafklaret(); ark.onClose(); });
  expect(screen.getByDisplayValue('Eksempel Bo')).toBeTruthy();
  expect(screen.getByText('Vi fik intet svar. Se efter på listen, før du opretter igen.')).toBeTruthy();
});

async function opretUdenSvar() {
  const luk = jest.fn();
  const view = render(<OpretSheet visible onClose={luk} />);
  fireEvent.press(screen.getByText('Person'));
  fireEvent.changeText(screen.getByPlaceholderText('Navn'), 'Eksempel Bo');
  fireEvent.press(screen.getByText('Gennemse & opret'));
  const ark = () => screen.UNSAFE_getByType(SkrivePreviewSheet).props as
    { onUafklaret: () => void; onClose: () => void; onApplied: (r?: unknown) => Promise<void> };
  await act(async () => { ark().onUafklaret(); ark().onClose(); });
  return { view, ark, luk };
}
const lukArket = (view: ReturnType<typeof render>) => act(async () => { view.UNSAFE_getByType(Modal).props.onRequestClose(); });

test('lukkes opret-arket for at se efter på listen, står formularen der stadig bagefter', async () => {
  const { view, luk } = await opretUdenSvar();
  await lukArket(view);
  expect(luk).toHaveBeenCalled();
  view.rerender(<OpretSheet visible={false} onClose={luk} />);
  view.rerender(<OpretSheet visible onClose={luk} />);
  expect(screen.getByDisplayValue('Eksempel Bo')).toBeTruthy();
});

test('lykkes oprettelsen ved et nyt forsøg, tømmes formularen', async () => {
  const { ark } = await opretUdenSvar();
  await act(async () => { await ark().onApplied(); });
  expect(screen.queryByDisplayValue('Eksempel Bo')).toBeNull();
});
