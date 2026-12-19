// Start (Task 6a): load() vælger klient uden at vente på nettet, og den friske hentnings vagt er bundet til
// indlæsningsgenerationen, så et identitetsskift ikke blokeres af en igangværende hentning under den gamle identitet.
import AsyncStorage from '@react-native-async-storage/async-storage';

type Deferred<T> = { promise: Promise<T>; resolve: (v: T) => void };
function deferred<T>(): Deferred<T> {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((res) => { resolve = res; });
  return { promise, resolve };
}

const mockLoad = jest.fn();
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
const mockLaesKopi = jest.fn();
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: (...a: unknown[]) => mockLaesKopi(...a) }));
const mockFetchProfile = jest.fn();
jest.mock('../../lib/auth', () => ({
  signOut: jest.fn(),
  signIn: jest.fn(),
  fetchProfile: (...a: unknown[]) => mockFetchProfile(...a),
}));
const mockGetSession = jest.fn();
const STORAGE_KEY = 'sb-test-auth-token';
const mockDelt = {
  auth: { storageKey: STORAGE_KEY, getSession: () => mockGetSession() },
};
const mockGaest = { auth: { storageKey: 'daa-gaest' } };
jest.mock('../../lib/supabase', () => ({
  get supabase() { return mockDelt; },
  sessionsloesKlient: () => mockGaest,
}));

import { harRigtigeData, useStore } from '../useStore';

const svar = () => ({
  db: { persons: [{ id: '1', name: 'Test', born: null, died: null, years: '', title: '', bio: '', privat: false }],
        unions: [], parentChild: [] },
  aux: {},
  rootId: '1', focusId: '1', relAId: '1', relBId: '1',
  canonicalIdById: {}, mergedFrom: {},
  geo: { points: [] }, loadGeo: async () => ({ points: [] }),
  loadBios: () => Promise.resolve({ bioBy: {}, komplet: true }),
  genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
});
const sess = (id: string) => ({ user: { id, email: id + '@x.dk' } }) as never;
const flush = () => new Promise((r) => setTimeout(r, 0));
const st = () => useStore.getState();

beforeEach(async () => {
  mockLoad.mockReset(); mockLaesKopi.mockReset(); mockGetSession.mockReset(); mockFetchProfile.mockReset();
  mockLaesKopi.mockResolvedValue(null);
  mockGetSession.mockReturnValue(new Promise(() => undefined)); // hænger: load må aldrig vente på den
  await AsyncStorage.clear();
  useStore.setState({
    status: 'idle', source: null, error: null, model: null, biosStatus: 'idle',
    session: null, rolle: 'medlem', reventlowPersonId: null, rolleFejl: null, modelIdentitet: undefined,
  });
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});
afterEach(() => jest.restoreAllMocks());

describe('klientvalg ved start', () => {
  test('ingen gemt session → sessionsløs klient og modelIdentitet null', async () => {
    mockLoad.mockResolvedValueOnce(svar());
    await st().load();
    expect(mockLoad).toHaveBeenCalledWith({ klient: mockGaest });
    expect(st().source).toBe('live');
    expect(st().modelIdentitet).toBeNull();
    expect(mockGetSession).not.toHaveBeenCalled();
  });

  test('gemt session → delt klient, uden at vente på getSession', async () => {
    await AsyncStorage.setItem(STORAGE_KEY, '{"access_token":"x"}');
    mockLoad.mockResolvedValueOnce(svar());
    await st().load();
    expect(mockLoad).toHaveBeenCalledWith({ klient: mockDelt });
    expect(mockGetSession).not.toHaveBeenCalled();
    expect(st().modelIdentitet).toBeUndefined();
  });

  test('fejl i AsyncStorage → behandles som ingen session', async () => {
    jest.spyOn(AsyncStorage, 'getItem').mockRejectedValueOnce(new Error('boom'));
    mockLoad.mockResolvedValueOnce(svar());
    await st().load();
    expect(mockLoad).toHaveBeenCalledWith({ klient: mockGaest });
  });

  test('kendt identitet → klient vælges synkront', () => {
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    useStore.setState({ modelIdentitet: 'u1:redaktion' });
    void st().load();
    expect(mockLoad).toHaveBeenCalledTimes(1);
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockDelt });
    // Identitetsskift ('u1:redaktion' → null) åbner for en ny indlæsning, selv om den første stadig kører
    st().haandterAuthEvent('SIGNED_OUT', null);
    expect(mockLoad).toHaveBeenCalledTimes(2);
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockGaest });
  });

  test('lokal kopi læses synkront ved start, uafhængigt af klientvalget', () => {
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    useStore.setState({ modelIdentitet: null });
    void st().load();
    expect(mockLaesKopi).toHaveBeenCalledTimes(1);
  });

  test('dobbeltkald under samme identitet deles', () => {
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    useStore.setState({ modelIdentitet: null });
    void st().load();
    void st().load();
    expect(mockLoad).toHaveBeenCalledTimes(1);
  });
});

describe('generationsbundet vagt', () => {
  test('identitetsskift mens frisk hentning kører → ny load() blokeres ikke', async () => {
    const gammel = deferred<unknown>();
    mockLoad.mockReturnValueOnce(gammel.promise).mockReturnValue(deferred<unknown>().promise);
    useStore.setState({ session: sess('u1'), rolle: 'redaktion', modelIdentitet: 'u1:redaktion' });
    void st().load();
    expect(mockLoad).toHaveBeenCalledTimes(1);
    st().haandterAuthEvent('SIGNED_OUT', null); // identitetsskift → ny load()
    expect(mockLoad).toHaveBeenCalledTimes(2);
    // Den gamle hentning lander nu: forældet, må ikke skrive eller rydde den nyes vagt
    gammel.resolve(svar());
    await flush();
    expect(st().model).toBeNull();
    void st().load(); // den nye hentning kører stadig → deles
    expect(mockLoad).toHaveBeenCalledTimes(2);
  });

  test('vagten ryddes, når den friske hentning er færdig (også ved fejl)', async () => {
    useStore.setState({ modelIdentitet: null });
    mockLoad.mockRejectedValue(new Error('net'));
    await st().load();
    expect(st().source).toBe('seed');
    mockLoad.mockReset();
    mockLoad.mockResolvedValueOnce(svar());
    useStore.setState({ status: 'idle' });
    await st().load();
    expect(mockLoad).toHaveBeenCalledTimes(1);
    expect(st().source).toBe('live');
  });
});

describe('saetAuth efter sessionsløs start', () => {
  test('ny indlæsning på delt klient, når en rigtig identitet dukker op', async () => {
    mockLoad.mockResolvedValueOnce(svar());
    await st().load(); // sessionsløs start → modelIdentitet null
    expect(st().modelIdentitet).toBeNull();
    mockLoad.mockReset();
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    mockFetchProfile.mockResolvedValue({ rolle: 'redaktion', reventlowPersonId: null });
    mockGetSession.mockResolvedValue({ data: { session: sess('u2') } });
    st().haandterAuthEvent('SIGNED_IN', sess('u2'));
    await flush(); await flush();
    expect(st().modelIdentitet).toBe('u2:redaktion');
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockDelt });
  });
});

describe('harRigtigeData', () => {
  test('live og cache er rigtige data; seed og null er det ikke', () => {
    expect(harRigtigeData({ source: 'live' })).toBe(true);
    expect(harRigtigeData({ source: 'cache' })).toBe(true);
    expect(harRigtigeData({ source: 'seed' })).toBe(false);
    expect(harRigtigeData({ source: null })).toBe(false);
  });
});
