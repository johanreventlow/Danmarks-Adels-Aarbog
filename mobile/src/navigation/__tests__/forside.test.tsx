import { buildModel } from '@daa/core';
import type { FeedCard } from '@daa/feed';
import { act, fireEvent, render, screen } from '@testing-library/react-native';
import { AppState, FlatList } from 'react-native';
import HomeScreen from '../../app/(tabs)/index';
import { buildAux } from '../../data/buildAux';
import * as feedSession from '../../lib/feedSession';
import { useStore } from '../../store/useStore';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('expo-router', () => {
  const router = { push: jest.fn() };
  return { useRouter: () => router };
});
jest.mock('../../components/Rise', () => ({ Rise: ({ children }: { children: React.ReactNode }) => children }));
jest.mock('../../components/SlaegtArk', () => ({ useAabnSlaegtArk: () => jest.fn() }));
jest.mock('../../components/TabTopBar', () => ({ TabTopBar: () => null }));

let mockBogmaerkerKlar = true;
jest.mock('../BogmaerkerProvider', () => {
  const bogmaerker = { has: () => false, toggle: jest.fn(), canSave: false, hydrationVersion: 0, ids: new Set<string>() };
  return { useFaellesBogmaerker: () => ({ ...bogmaerker, ready: mockBogmaerkerKlar }) };
});

const bio = 'I prøvehistorien byggede familien et urværk til et opdigtet fyrtårn. '
  + 'På værkstedet brugte familien tandhjul af træ og skrev om arbejdet i en notesbog. '
  + 'Bogen beskriver tre forskellige modeller og deres afprøvning ved den fiktive fjord.';
const modelMed = (ids: string[]) => buildModel({
  persons: ids.map((id) => ({
    id, name: `Fabel Prøvesen ${id}`, born: 1811, died: 1884, years: '', title: '', bio, privat: false,
  })),
  unions: [], parentChild: [],
});
const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] });
const liste = () => screen.UNSAFE_getByType(FlatList);
const kortId = () => (liste().props.data as readonly FeedCard[]).map((kort) => kort.id);
const vedListeSlut = () => fireEvent(liste(), 'endReached', { distanceFromEnd: 0 });
const udfoerNaesteFrame = () => act(async () => { jest.advanceTimersByTime(20); });

beforeEach(() => {
  jest.useFakeTimers();
  mockBogmaerkerKlar = true;
  useStore.setState(useStore.getInitialState(), true);
});

afterEach(() => jest.useRealTimers());

test('forsiden fjerner tilbagekaldte kort og genåbner strømmen ved skift fra den lokale kopi', async () => {
  useStore.setState({
    status: 'ready', source: 'cache', biosStatus: 'komplet', loadEpoch: 1, fornyetEpoch: 0,
    model: modelMed(['beholdt', 'tilbagekaldt']), aux,
  });
  render(<HomeScreen />);
  await act(async () => {});

  expect(kortId()).toEqual(expect.arrayContaining(['portrait:beholdt', 'portrait:tilbagekaldt']));
  expect(screen.getByRole('button', { name: 'Fabel Prøvesen tilbagekaldt' })).toBeOnTheScreen();
  expect(screen.getByText('Du har set dagens blade')).toBeOnTheScreen();

  // Hold genoptagelsen tilbage, mens bogmærkerne mangler et klart snapshot.
  const friskePersoner = Array.from({ length: 25 }, (_, i) => `frisk-${i + 1}`);
  mockBogmaerkerKlar = false;
  await act(async () => useStore.setState({ source: 'live', model: modelMed(['beholdt', ...friskePersoner]), fornyetEpoch: 1 }));

  expect(kortId()).toEqual(['portrait:beholdt']);
  expect(screen.queryByRole('button', { name: 'Fabel Prøvesen tilbagekaldt' })).toBeNull();
  expect(screen.queryByText('Du har set dagens blade')).toBeNull();
  expect(screen.getByText('Rul for flere blade')).toBeOnTheScreen();
  vedListeSlut();
  await udfoerNaesteFrame();
  expect(kortId()).toEqual(['portrait:beholdt']);

  mockBogmaerkerKlar = true;
  await act(async () => useStore.setState({ biosStatus: 'delvis' }));
  const genoptaget = kortId();
  expect(genoptaget).toHaveLength(12);
  expect(genoptaget[0]).toBe('portrait:beholdt');
  vedListeSlut();
  await udfoerNaesteFrame();
  const efterNaesteSide = kortId();
  expect(efterNaesteSide.slice(0, 12)).toEqual(genoptaget);
  expect(efterNaesteSide).toHaveLength(24);
  expect(new Set(efterNaesteSide).size).toBe(24);

  // Ved næste epokeskift har den gamle strøm stadig kort at uddele.
  vedListeSlut();
  expect(screen.getByText('Henter flere blade …')).toBeOnTheScreen();
  mockBogmaerkerKlar = false;
  await act(async () => useStore.setState({ fornyetEpoch: 2, biosStatus: 'komplet' }));
  await udfoerNaesteFrame();
  expect(kortId()).toEqual(efterNaesteSide);

  vedListeSlut();
  expect(screen.getByText('Rul for flere blade')).toBeOnTheScreen();
  await udfoerNaesteFrame();
  expect(kortId()).toEqual(efterNaesteSide);
});

test('ny dag: forsiden skifter dato, når appen kommer frem igen, men ikke samme dag (#820, lav 6)', async () => {
  const lyt = jest.spyOn(AppState, 'addEventListener');
  const nytSeed = jest.spyOn(feedSession, 'newSeed');
  jest.setSystemTime(new Date(2031, 4, 6, 22));
  useStore.setState({ status: 'ready', source: 'live', biosStatus: 'komplet', loadEpoch: 1, fornyetEpoch: 0, model: modelMed(['a']), aux });
  render(<HomeScreen />);
  await act(async () => {});
  const frem = () => act(async () => { lyt.mock.calls.filter(([navn]) => navn === 'change').at(-1)![1]('active'); });
  nytSeed.mockClear();
  await frem();
  expect(nytSeed).not.toHaveBeenCalled();
  jest.setSystemTime(new Date(2031, 4, 7, 7));
  const rul = (y: number) => act(async () => { fireEvent.scroll(liste(), { nativeEvent: { contentOffset: { x: 0, y } } }); });
  await rul(900);
  await frem();
  expect(nytSeed).not.toHaveBeenCalled(); // midt i læsningen skiftes kortene ikke ud
  await rul(0);
  expect(nytSeed).toHaveBeenCalledTimes(1);
  expect(nytSeed).toHaveBeenCalledWith('2031-05-07');
  lyt.mockRestore();
  nytSeed.mockRestore();
});
