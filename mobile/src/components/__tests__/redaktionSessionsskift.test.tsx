// #763: personredaktøren og ændringshistorikken holder hentede data i skærmens egen tilstand. Logges der ud, eller
// skifter brugeren, skal de væk straks, og den nye brugers svar skal hentes forfra.
import { buildModel } from '@daa/core';
import { act, render, screen } from '@testing-library/react-native';

jest.mock('expo-router', () => ({
  useLocalSearchParams: () => ({ id: '1' }),
  useRouter: () => ({ push: jest.fn(), back: jest.fn(), navigate: jest.fn() }),
  useFocusEffect: jest.fn(),
}));
jest.mock('../TopBar', () => ({ TopBar: () => null }));
jest.mock('../redaktion/SkrivePreviewSheet', () => ({ SkrivePreviewSheet: () => null }));
jest.mock('../redaktion/LoginSheet', () => ({ LoginSheet: () => null }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../data/load', () => ({ loadFromSupabase: jest.fn(() => new Promise(() => undefined)) }));
jest.mock('../../lib/supabase', () => ({
  sessionsloesKlient: () => null,
  supabase: { auth: { getSession: () => new Promise(() => undefined), onAuthStateChange: jest.fn() } },
}));
const mockHistorik = jest.fn();
const mockKonflikter = jest.fn();
const mockEvidens = jest.fn();
jest.mock('../../data/redaktionRead', () => ({
  ...jest.requireActual('../../data/redaktionRead'),
  fetchHistorik: () => mockHistorik(),
  fetchDoedeLinks: () => Promise.resolve([]),
  fetchKonflikter: () => mockKonflikter(),
  fetchPersonEvidence: () => mockEvidens(),
}));

import HistorikSkaerm from '../../app/redaktion/historik/[id]';
import PersonEditor from '../../app/redaktion/person/[id]';
import Dashboard from '../../app/redaktion/(red-tabs)/index';
import { useStore } from '../../store/useStore';

const sess = (id: string) => ({ user: { id, email: `${id}@example.dk` } }) as never;
const post = { id: '5', resume: 'Skjult ændring', hvem: 'Prøve', hvornaar: '1. januar', reverteret: false, erFortryd: false, renset: false };

beforeEach(() => {
  mockHistorik.mockReset().mockResolvedValue([post]);
  mockEvidens.mockReset().mockReturnValue(new Promise(() => undefined));
  mockKonflikter.mockReset().mockResolvedValue([]);
  useStore.setState({
    session: sess('u1'), rolle: 'redaktion', model: null,
    redaktionModel: buildModel({
      persons: [{ id: '1', name: 'Skjulte Anna', born: null, died: null, years: '', title: '', bio: '', privat: false }],
      unions: [], parentChild: [],
    }) as never, redaktionStatus: 'ready',
  });
});

test('historik: en renset ændring (#783) har ingen fortryd-knap', async () => {
  mockHistorik.mockResolvedValue([post, { ...post, id: '6', resume: 'Renset ændring', renset: true }]);
  await render(<HistorikSkaerm />);
  await screen.findByText('Renset ændring');
  expect(screen.getByText('Kan ikke fortrydes: en tekst er fjernet')).toBeTruthy();
  expect(screen.getAllByText('Fortryd')).toHaveLength(1);
});

test('historik: logout fjerner posterne straks', async () => {
  await render(<HistorikSkaerm />);
  expect(await screen.findByText('Skjult ændring')).toBeTruthy();
  await act(async () => { useStore.getState().haandterAuthEvent('SIGNED_OUT', null); });
  expect(screen.queryByText('Skjult ændring')).toBeNull();
  expect(screen.getByText('Log ind for at redigere.')).toBeTruthy();
});

test('historik: en anden bruger får sit eget svar, ikke den forriges', async () => {
  await render(<HistorikSkaerm />);
  await screen.findByText('Skjult ændring');
  mockHistorik.mockReturnValue(new Promise(() => undefined));
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'medlem' }); });
  expect(screen.queryByText('Skjult ændring')).toBeNull();
  expect(mockHistorik).toHaveBeenCalledTimes(2);
});

test('historik: tokenfornyelse for samme bruger henter intet igen', async () => {
  await render(<HistorikSkaerm />);
  await screen.findByText('Skjult ændring');
  await act(async () => { useStore.getState().haandterAuthEvent('TOKEN_REFRESHED', sess('u1')); });
  expect(screen.getByText('Skjult ændring')).toBeTruthy();
  expect(mockHistorik).toHaveBeenCalledTimes(1);
});

test('personredaktøren lukkes ved logout', async () => {
  await render(<PersonEditor />);
  expect((await screen.findAllByText(/Skjulte Anna/)).length).toBeGreaterThan(0);
  await act(async () => { useStore.getState().haandterAuthEvent('SIGNED_OUT', null); });
  expect(screen.queryByText(/Skjulte Anna/)).toBeNull();
  expect(screen.getByText('Log ind for at redigere.')).toBeTruthy();
});

test('oversigten viser ikke den forrige brugers konflikter til den næste', async () => {
  mockKonflikter.mockResolvedValue([{ personId: '1', factId: 9, felt: 'prøvefelt' }]);
  await render(<Dashboard />);
  expect(await screen.findByText(/prøvefelt/)).toBeTruthy();
  mockKonflikter.mockReturnValue(new Promise(() => undefined));
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'medlem' }); });
  expect(screen.queryByText(/prøvefelt/)).toBeNull();
});

test('personredaktøren henter forfra for en anden bruger på samme person', async () => {
  await render(<PersonEditor />);
  expect(mockEvidens).toHaveBeenCalledTimes(1);
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'medlem' }); });
  expect(mockEvidens).toHaveBeenCalledTimes(2);
});

test('oversigten: den forrige brugers sene svar fylder ikke den nyes kø', async () => {
  let sen!: (k: unknown) => void;
  mockKonflikter.mockReturnValueOnce(new Promise((r) => { sen = r; }));
  await render(<Dashboard />);
  await act(async () => { useStore.setState({ session: sess('u2'), rolle: 'medlem' }); });
  await act(async () => { sen([{ personId: '1', factId: 9, felt: 'prøvefelt' }]); });
  expect(mockKonflikter).toHaveBeenCalledTimes(2);
  expect(screen.queryByText(/prøvefelt/)).toBeNull();
});
