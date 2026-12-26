// R39-14 (#860): kontakten »Privat« viser altid det, der er gemt i databasen — ikke det, redaktøren trykkede på og
// fortrød. Ellers kan en person se skjult ud, mens læserne stadig ser den. Personen er opdigtet.
import { buildModel } from '@daa/core';
import { act, fireEvent, render, screen } from '@testing-library/react-native';

type ArkProps = { change: { art: string; payload?: unknown } | null; onClose: () => void;
  onApplied: (r?: unknown) => unknown; onError?: (m: string) => void };
let mockArk: ArkProps;
let mockFokus: (() => void) | undefined;
const mockGemt = jest.fn<Promise<boolean>, [string]>();

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '-1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: (fn: () => void) => {
    mockFokus = fn;
    jest.requireActual('react').useEffect(() => fn(), [fn]);
  },
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: (p: ArkProps) => { mockArk = p; return null; } }));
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
    fetchPersonEvidence: venter, fetchPersonRelationer: venter, fetchHaendelserForPerson: venter,
    fetchStoriesForPerson: venter, fetchForaeldreUkendtMarkering: venter, fetchSammeSomLinks: venter,
    fetchForaeldreSlot: venter, fetchBarnFamilie: venter,
    fetchPersonFamilie: venter, fetchPersonMedia: venter,
    fetchPersonPrivat: (id: string) => mockGemt(id),
  };
});

import PersonEditor from '../../app/redaktion/person/[id]';
import { useStore } from '../../store/useStore';

beforeEach(() => {
  mockGemt.mockReset().mockResolvedValue(false);
  useStore.setState({
    session: { user: { id: 'u1', email: 'u1@example.dk' } } as never, rolle: 'redaktion', model: null,
    redaktionModel: buildModel({
      persons: [{ id: '-1', name: 'Eksempel Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never, redaktionStatus: 'ready',
  });
});

const kontakt = () => screen.findByLabelText('Privat');
const vist = async () => (await kontakt()).props.value;

test('fortrydes ændringen i bekræftelsen, står kontakten på det gemte', async () => {
  render(<PersonEditor />);
  fireEvent(await kontakt(), 'valueChange', true);
  expect(mockArk.change).toMatchObject({ art: 'setPrivat', payload: { privat: true } });
  expect(await vist()).toBe(false);
  act(() => mockArk.onClose());
  expect(mockArk.change).toBeNull();
  expect(await vist()).toBe(false);
});

// Svaret holdes tilbage, så det ses, hvad skærmen viser imens: aldrig den gamle værdi.
const holdSvar = () => {
  let svar!: (v: boolean) => void;
  mockGemt.mockImplementation(() => new Promise((r) => { svar = r; }));
  return (v: boolean) => act(async () => { svar(v); });
};

test('efter et gem vises »Henter…«, til databasen har svaret med den nye værdi', async () => {
  render(<PersonEditor />);
  fireEvent(await kontakt(), 'valueChange', true);
  expect(mockGemt).toHaveBeenCalledTimes(1);
  const svar = holdSvar();
  await act(async () => { await mockArk.onApplied(); });
  expect(mockArk.change).toBeNull();
  expect(screen.queryByLabelText('Privat')).toBeNull();
  await svar(true);
  expect(await vist()).toBe(true);
});

test('fejler et gem, spørges databasen igen: svaret kan være tabt, efter at ændringen blev gemt', async () => {
  render(<PersonEditor />);
  fireEvent(await kontakt(), 'valueChange', true);
  const svar = holdSvar();
  await act(async () => { mockArk.onError?.('Network request failed'); });
  act(() => mockArk.onClose());
  expect(screen.queryByLabelText('Privat')).toBeNull();
  await svar(true);
  expect(await vist()).toBe(true);
});

test('vendes der tilbage til skærmen, fx fra Historik, hentes den gemte værdi igen', async () => {
  mockGemt.mockResolvedValue(true);
  render(<PersonEditor />);
  expect(await vist()).toBe(true);
  const svar = holdSvar();
  await act(async () => { mockFokus?.(); });
  expect(screen.queryByLabelText('Privat')).toBeNull();
  await svar(false);
  expect(await vist()).toBe(false);
});

test('kan værdien ikke hentes, vises en fejl i stedet for en kontakt', async () => {
  mockGemt.mockRejectedValue(new Error('Eksempelfejl'));
  render(<PersonEditor />);
  expect(await screen.findByText(/om personen er privat/)).toBeTruthy();
  expect(screen.queryByLabelText('Privat')).toBeNull();
  mockGemt.mockResolvedValue(true);
  fireEvent.press(screen.getByText('Prøv igen'));
  expect(await vist()).toBe(true);
});
