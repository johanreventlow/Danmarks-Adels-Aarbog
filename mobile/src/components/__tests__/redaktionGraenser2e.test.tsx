// Etape 2e's egne ark følger reglen fra #860 (R39-11): et ark, der gemmer, tilbyder kun »Luk«, og lukningen må
// hverken efterlade et gem hængende eller kassere et udkast uden svar. Personen er opdigtet.
import { buildModel } from '@daa/core';
import { act, fireEvent, render, screen } from '@testing-library/react-native';

type ArkProps = { change: { art: string } | null; onClose: () => void; onUafklaret?: () => void };
let mockArk: ArkProps;
let mockPreviewFejler = false;
let mockHvervFejler = false;
let mockHverv: { onGem: (v: unknown) => Promise<boolean> } | undefined;
let mockNyHistorie: (post: unknown) => void;
const mockVaelger = jest.fn((_props: unknown) => null);

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: (p: ArkProps) => {
  if (p.onUafklaret) mockArk = p;
  if (mockPreviewFejler && p.change) throw new Error('eksempelfejl');
  return null;
} }));
jest.mock('../redaktion/HvervSheet', () => ({ HvervSheet: (p: typeof mockHverv) => {
  if (mockHvervFejler) throw new Error('eksempelfejl');
  mockHverv = p;
  return null;
} }));
jest.mock('../redaktion/EntitetPicker', () => ({ EntitetPicker: (p: unknown) => mockVaelger(p) }));
jest.mock('../redaktion/NarrativEditor', () => ({ NarrativEditor: () => null }));
jest.mock('../redaktion/HaendelseTidslinje', () => ({ HaendelseTidslinje: (p: { onNyHistorie: (post: unknown) => void }) => { mockNyHistorie = p.onNyHistorie; return null; } }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: jest.fn(() => new Promise(() => undefined)) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn() } },
}));
jest.mock('../../data/redaktionRead', () => {
  const venter = () => new Promise(() => undefined);
  return {
    ...jest.requireActual('../../data/redaktionRead'),
    fetchPersonEvidence: venter, fetchPersonRelationer: venter, fetchHaendelserForPerson: () => Promise.resolve([]),
    fetchStoriesForPerson: () => Promise.resolve([]), fetchForaeldreUkendtMarkering: venter, fetchSammeSomLinks: venter,
    fetchPersonFamilie: venter, fetchPersonMedia: venter, fetchPersonPrivat: venter,
    fetchForaeldreSlot: venter, fetchBarnFamilie: venter,
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import { useStore } from '../../store/useStore';

beforeEach(() => {
  mockPreviewFejler = false; mockHvervFejler = false; mockHverv = undefined;
  jest.spyOn(console, 'error').mockImplementation(() => {});
  useStore.setState({
    session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null,
    redaktionModel: buildModel({
      persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never, redaktionStatus: 'ready', redaktionAux: null, loadRedaktionModel: async () => 'ok',
  });
});

const tryk = (tekst: string) => act(async () => { fireEvent.press(screen.getByText(tekst)); });
async function aabnHverv() {
  render(<PersonEditor />);
  await act(async () => { fireEvent.press(screen.getByRole('button', { name: '+ Tilføj hverv' })); });
  const vaelger = () => mockVaelger.mock.calls.at(-1)![0] as { onValg: (v: unknown) => void; onLukket: () => void };
  await act(async () => { vaelger().onValg({ objektType: 'organisation', objektId: '900031', navn: 'Eksempelrådet' }); });
  await act(async () => { vaelger().onLukket(); });
}

test('fejler hverv-arket, kan det kun lukkes, og resten af siden står', async () => {
  mockHvervFejler = true;
  await aabnHverv();
  expect(screen.getByText(/»Hverv« kunne ikke vises/)).toBeTruthy();
  expect(screen.queryByText('Prøv igen')).toBeNull();
  await tryk('Luk');
  expect(screen.queryByText(/kunne ikke vises/)).toBeNull();
});

test('fejler forhåndsvisningen af et hverv, venter hverv-arket ikke for altid', async () => {
  await aabnHverv();
  mockPreviewFejler = true;
  const udfald = jest.fn();
  await act(async () => { void mockHverv!.onGem({ rolle: 'formand' }).then(udfald); });
  await tryk('Luk');
  expect(udfald).toHaveBeenCalledWith(false);
});

test('fejler historiearket, bevares et udkast uden svar ved »Luk«', async () => {
  render(<PersonEditor />);
  await screen.findByText('Ingen historier endnu.');
  await act(async () => { mockNyHistorie({ klausul: 'Eksempel: opdigtet', haendelseId: null, sourceId: 900001, side: '12',
    dato: { min: null, max: null, qualifier: null, raw: null } }); });
  await tryk('Gem historie');
  await act(async () => { mockArk.onUafklaret!(); mockArk.onClose(); });
  await act(async () => { useStore.setState({ redaktionAux: { sourcesBy: {},
    kildeListe: [{ id: '900001', get titel(): string { throw new Error('eksempelfejl'); }, slags: '', udgave: '' }] } as never }); });
  await tryk('Luk');
  expect(screen.getByText('Åbn udkastet')).toBeTruthy();
});
