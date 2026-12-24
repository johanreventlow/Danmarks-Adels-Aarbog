// Start (Task 6a): load() vælger klient uden at vente på nettet, og den friske hentnings vagt er bundet til
// indlæsningsgenerationen, så et identitetsskift ikke blokeres af en igangværende hentning under den gamle identitet.
import AsyncStorage from '@react-native-async-storage/async-storage';
import type { LoadedBios } from '../../data/load';

type Deferred<T> = { promise: Promise<T>; resolve: (v: T) => void };
function deferred<T>(): Deferred<T> {
  let resolve!: (v: T) => void;
  const promise = new Promise<T>((res) => { resolve = res; });
  return { promise, resolve };
}

const mockLoad = jest.fn();
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
const mockLaesKopi = jest.fn();
const mockSletKopi = jest.fn();
const mockSkrivKopi = jest.fn();
const mockLaesForsoeg = jest.fn();
jest.mock('../../data/lokalKopi/lager', () => ({
  laesKopi: (...a: unknown[]) => mockLaesKopi(...a),
  sletKopi: (...a: unknown[]) => mockSletKopi(...a),
  skrivKopi: (...a: unknown[]) => mockSkrivKopi(...a),
  laesRedaktoerForsoeg: (...a: unknown[]) => mockLaesForsoeg(...a),
  noterRedaktoerForsoeg: jest.fn().mockResolvedValue(true),
}));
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

import { SlaegtKanIkkeBruges } from '@daa/core';
import { BIOS_FRIST_MS, harRigtigeData, loadTiming, useStore } from '../useStore';

const svar = () => ({
  db: { persons: [{ id: '1', name: 'Test', born: null, died: null, years: '', title: '', bio: '', privat: false }],
        unions: [], parentChild: [] },
  aux: {},
  rootId: '1', focusId: '1', relAId: '1', relBId: '1',
  canonicalIdById: {}, mergedFrom: {},
  geo: { points: [] }, loadGeo: async () => ({ points: [] }),
  loadBios: () => Promise.resolve({ bioBy: {}, komplet: true, hentede: ['1'] }),
  genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
});
const kopi = (over: { bioBy?: Record<string, string>; skrevet?: number } = {}) => ({
  version: 1, skrevet: over.skrevet ?? 1_000, antalPersoner: 2, fuldstaendig: true,
  data: {
    db: { persons: [
      { id: '1', name: 'Kopi Et', born: null, died: null, years: '', title: '', bio: '', privat: false },
      { id: '2', name: 'Kopi To', born: null, died: null, years: '', title: '', bio: '', privat: false },
    ], unions: [], parentChild: [] },
    aux: {}, udgaveLag: {}, canonicalIdById: {}, mergedFrom: {}, rootId: '1', focusId: '1', relAId: '1', relBId: '1',
    genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
    bioBy: over.bioBy ?? { '1': 'Kopibio' }, geo: null,
  },
}) as never;
const sess = (id: string) => ({ user: { id, email: id + '@x.dk' } }) as never;
const flush = () => new Promise((r) => setTimeout(r, 0));
const st = () => useStore.getState();

beforeEach(async () => {
  mockLoad.mockReset(); mockLaesKopi.mockReset(); mockGetSession.mockReset(); mockFetchProfile.mockReset();
  mockLaesKopi.mockResolvedValue(null);
  mockSletKopi.mockReset(); mockSletKopi.mockResolvedValue(undefined);
  mockSkrivKopi.mockReset(); mockSkrivKopi.mockResolvedValue(undefined);
  mockLaesForsoeg.mockReset(); mockLaesForsoeg.mockResolvedValue(Date.now()); // redaktørforsøg: nylig → ingen ekstra hentning
  loadTiming.retryMs = 0; loadTiming.kopiVentMs = 2000;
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
    mockLoad.mockResolvedValueOnce({ ...svar(), sessionsloes: true });
    await st().load();
    expect(mockLoad).toHaveBeenCalledWith({ klient: mockGaest, includePrivat: true });
    expect(st().source).toBe('live');
    expect(st().modelIdentitet).toBeNull();
    expect(mockGetSession).not.toHaveBeenCalled();
  });

  test('gemt session → delt klient, uden at vente på getSession', async () => {
    await AsyncStorage.setItem(STORAGE_KEY, '{"access_token":"x"}');
    mockLoad.mockResolvedValueOnce(svar());
    await st().load();
    expect(mockLoad).toHaveBeenCalledWith({ klient: mockDelt, includePrivat: true });
    expect(mockGetSession).not.toHaveBeenCalled();
    expect(st().modelIdentitet).toBeUndefined();
  });

  test('fejl i AsyncStorage → behandles som ingen session', async () => {
    jest.spyOn(AsyncStorage, 'getItem').mockRejectedValueOnce(new Error('boom'));
    mockLoad.mockResolvedValueOnce(svar());
    await st().load();
    expect(mockLoad).toHaveBeenCalledWith({ klient: mockGaest, includePrivat: true });
  });

  test('kendt identitet → klient vælges synkront', () => {
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    useStore.setState({ modelIdentitet: 'u1:redaktion' });
    void st().load();
    expect(mockLoad).toHaveBeenCalledTimes(1);
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockDelt, includePrivat: true });
    // Identitetsskift ('u1:redaktion' → null) åbner for en ny indlæsning, selv om den første stadig kører
    st().haandterAuthEvent('SIGNED_OUT', null);
    expect(mockLoad).toHaveBeenCalledTimes(2);
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockGaest, includePrivat: true });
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
    expect(st()).toMatchObject({ status: 'error', source: null, model: null });
    mockLoad.mockReset();
    mockLoad.mockResolvedValueOnce(svar());
    await st().load();
    expect(mockLoad).toHaveBeenCalledTimes(1);
    expect(st().source).toBe('live');
  });
});

describe('saetAuth efter sessionsløs start', () => {
  test('ny indlæsning på delt klient, når en rigtig identitet dukker op', async () => {
    mockLoad.mockResolvedValueOnce({ ...svar(), sessionsloes: true });
    await st().load(); // sessionsløs start → modelIdentitet null
    expect(st().modelIdentitet).toBeNull();
    mockLoad.mockReset();
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    mockFetchProfile.mockResolvedValue({ rolle: 'redaktion', reventlowPersonId: null });
    mockGetSession.mockResolvedValue({ data: { session: sess('u2') } });
    st().haandterAuthEvent('SIGNED_IN', sess('u2'));
    await flush(); await flush();
    expect(st().modelIdentitet).toBe('u2:redaktion');
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockDelt, includePrivat: true });
  });
});

describe('kopien vises (Task 6b)', () => {
  test('kopi vises før frisk; source cache, biosStatus komplet', async () => {
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    mockLaesKopi.mockResolvedValue(kopi({ skrevet: 42 }));
    useStore.setState({ modelIdentitet: null });
    void st().load();
    await flush(); await flush();
    expect(st().status).toBe('ready');
    expect(st().source).toBe('cache');
    expect(st().biosStatus).toBe('komplet');
    expect(st().model?.byId['1'].bio).toBe('Kopibio');
    expect(st().kopiSkrevet).toBe(42);
    expect(st().friskFejl).toBe(false);
    expect(st().geoLoaded).toBe(false);
    expect(st().ditVenter).toBe(false);
  });

  test('frisk lander først → kopien ignoreres', async () => {
    const kopiD = deferred<unknown>();
    mockLaesKopi.mockReturnValue(kopiD.promise);
    mockLoad.mockResolvedValueOnce(svar());
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st().source).toBe('live');
    kopiD.resolve(kopi());
    await flush(); await flush();
    expect(st().source).toBe('live');
    expect(st().model?.byId['1'].name).toBe('Test');
  });

  test('frisk lander efter kopi → live, friskFejl og kopiSkrevet ryddet', async () => {
    const frisk = deferred<unknown>();
    mockLoad.mockReturnValue(frisk.promise);
    mockLaesKopi.mockResolvedValue(kopi());
    useStore.setState({ modelIdentitet: null });
    void st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
    frisk.resolve(svar());
    await flush(); await flush();
    expect(st().source).toBe('live');
    expect(st().kopiSkrevet).toBeNull();
    expect(st().friskFejl).toBe(false);
  });

  test('»Er vi i familie?« starter tomt, og læserens valg overlever, at friske data lander (#820, R38-07)', async () => {
    const frisk = deferred<unknown>();
    mockLoad.mockReturnValue(frisk.promise);
    mockLaesKopi.mockResolvedValue(kopi());
    useStore.setState({ modelIdentitet: null, relA: null, relB: null });
    void st().load();
    await flush(); await flush();
    expect(st()).toMatchObject({ source: 'cache', relA: null, relB: null });
    st().setRelA('2'); st().setRelB('9'); // 2 er foldet ind i 1 i de friske data; 9 kender modellen ikke
    frisk.resolve({ ...svar(), canonicalIdById: { 2: '1' } });
    await flush(); await flush();
    expect(st()).toMatchObject({ source: 'live', relA: '1', relB: '9' });
    useStore.setState({ relA: null, relB: null });
  });

  test('frisk fejler med kopi → kopi, friskFejl true, ikke seed', async () => {
    mockLaesKopi.mockResolvedValue(kopi());
    mockLoad.mockRejectedValue(new Error('net'));
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st().source).toBe('cache');
    expect(st().friskFejl).toBe(true);
    expect(st().error).toBe('net');
    expect(st().model?.byId['1'].name).toBe('Kopi Et');
  });

  // #622: uden de samlede kald kan kopien ikke længere kontrolleres, og en siden skjult person ville blive stående i den.
  test('databasen kan ikke svare denne udgave → kopien slettes og vises ikke, heller ikke når den læses langsomt', async () => {
    for (const langsom of [false, true]) {
      mockSletKopi.mockClear();
      const kopiD = deferred<unknown>();
      mockLaesKopi.mockReturnValue(langsom ? kopiD.promise : Promise.resolve(kopi()));
      mockLoad.mockRejectedValue(new SlaegtKanIkkeBruges('opdigtet', true));
      useStore.setState({ modelIdentitet: null, status: 'idle', source: null, model: null });
      await st().load();
      kopiD.resolve(kopi());
      await flush(); await flush();
      expect(mockLoad).toHaveBeenCalled();
      expect(mockSletKopi).toHaveBeenCalledTimes(1);
      expect(st()).toMatchObject({ status: 'error', model: null, error: 'Appen skal opdateres.' });
      expect(st().source).not.toBe('cache');
    }
  });

  test('for gammel til databasen, mens kopien allerede vises → den fjernes fra skærmen; hænger sletningen, kommer beskeden stadig', async () => {
    let afvis!: (e: unknown) => void;
    mockLoad.mockReturnValueOnce(new Promise((_, nej) => { afvis = nej; })).mockRejectedValue(new SlaegtKanIkkeBruges('opdigtet', true));
    mockLaesKopi.mockResolvedValue(kopi());
    mockSletKopi.mockReturnValueOnce(new Promise(() => {}));
    useStore.setState({ modelIdentitet: null });
    const indlaest = st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
    afvis(new SlaegtKanIkkeBruges('opdigtet', true));
    await indlaest;
    expect(st()).toMatchObject({ status: 'error', model: null, source: null, error: 'Appen skal opdateres.' });
  });

  test.each([['netudfald', new TypeError('Network request failed')], ['et tomt svar', new SlaegtKanIkkeBruges('opdigtet', false)], ['tidsudløb', { code: '57014', message: 'tidsudløb' }]])(
    '%s sletter ikke kopien', async (_navn, fejl) => {
      mockLaesKopi.mockResolvedValue(kopi());
      mockLoad.mockRejectedValue(fejl);
      useStore.setState({ modelIdentitet: null });
      await st().load();
      expect(st().source).toBe('cache');
      expect(mockSletKopi).not.toHaveBeenCalled();
    });

  test('frisk fejler hurtigt, kopi læses langsomt → kopi, ikke fejlbesked', async () => {
    const kopiD = deferred<unknown>();
    mockLaesKopi.mockReturnValue(kopiD.promise);
    mockLoad.mockRejectedValue(new Error('net'));
    useStore.setState({ modelIdentitet: null });
    const p = st().load();
    await flush(); await flush(); await flush(); // frisk er fejlet (efter genforsøget); kopien er endnu ikke læst
    expect(st().status).toBe('loading');
    kopiD.resolve(kopi());
    await p;
    expect(st().source).toBe('cache');
    expect(st().friskFejl).toBe(true);
  });

  test('frisk fejler uden kopi → fejlbesked uden model', async () => {
    mockLaesKopi.mockResolvedValue(null);
    mockLoad.mockRejectedValue(new Error('net'));
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st()).toMatchObject({ status: 'error', source: null, model: null });
    expect(st().friskFejl).toBe(false);
  });

  test('gemt session, intet net → kopi + friskFejl', async () => {
    await AsyncStorage.setItem(STORAGE_KEY, '{"access_token":"x"}');
    mockLaesKopi.mockResolvedValue(kopi());
    mockLoad.mockRejectedValue(new Error('net'));
    await st().load();
    expect(mockLoad).toHaveBeenCalledWith({ klient: mockDelt, includePrivat: true });
    expect(st().source).toBe('cache');
    expect(st().friskFejl).toBe(true);
  });

  test('gemt fokus findes i kopien, »mig« gør ikke → ditVenter false', async () => {
    await AsyncStorage.setItem('daa_trae_fokus', '2');
    await AsyncStorage.multiSet([['daa_me_id', '999'], ['daa_me_rolle', 'mig']]);
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    mockLaesKopi.mockResolvedValue(kopi());
    useStore.setState({ modelIdentitet: null });
    void st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
    expect(st().ditVenter).toBe(false);
    expect(st().focusId).toBe('2');
  });

  test('gemt fokus mangler → ditVenter true', async () => {
    await AsyncStorage.setItem('daa_trae_fokus', '999');
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    mockLaesKopi.mockResolvedValue(kopi());
    useStore.setState({ modelIdentitet: null });
    void st().load();
    await flush(); await flush();
    expect(st().ditVenter).toBe(true);
  });

  test('intet gemt → ditVenter false', async () => {
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    mockLaesKopi.mockResolvedValue(kopi());
    useStore.setState({ modelIdentitet: null });
    void st().load();
    await flush(); await flush();
    expect(st().ditVenter).toBe(false);
  });

  test('»Prøv igen« mens kopien vises: kopien bliver stående og status forbliver ready', async () => {
    mockLaesKopi.mockResolvedValue(kopi());
    mockLoad.mockRejectedValue(new Error('net'));
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st().friskFejl).toBe(true);
    const epoch = st().loadEpoch;
    mockLoad.mockReset();
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    void st().load();
    await flush(); await flush();
    expect(st().status).toBe('ready');
    expect(st().source).toBe('cache');
    expect(st().loadEpoch).toBe(epoch);
    expect(st().kopiSkrevet).toBe(1_000);
    expect(mockLoad).toHaveBeenCalledTimes(1);
  });
});

describe('sessionsløs model og identitet (M1/M3)', () => {
  test('rigtig identitet landet imens → sessionsløs model kasseres og ny load på delt klient', async () => {
    const gammel = deferred<unknown>();
    mockLoad.mockReturnValueOnce(gammel.promise).mockReturnValue(deferred<unknown>().promise);
    void st().load(); // modelIdentitet undefined, ingen gemt session → sessionsløs
    await flush();
    useStore.setState({ modelIdentitet: 'u1:redaktion' }); // hydrateAuths genvej
    gammel.resolve({ ...svar(), sessionsloes: true });
    await flush(); await flush();
    expect(st().modelIdentitet).toBe('u1:redaktion');
    expect(st().model).toBeNull();
    expect(mockLoad).toHaveBeenCalledTimes(2);
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockDelt, includePrivat: true });
  });

  test('rigtig identitet landet imens, mens en kopi vises → kopien bliver stående', async () => {
    const gammel = deferred<unknown>();
    mockLoad.mockReturnValueOnce(gammel.promise).mockReturnValue(deferred<unknown>().promise);
    mockLaesKopi.mockResolvedValue(kopi());
    void st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
    useStore.setState({ modelIdentitet: 'u1:redaktion' });
    gammel.resolve({ ...svar(), sessionsloes: true });
    await flush(); await flush();
    expect(st().source).toBe('cache');
    expect(st().model?.byId['1'].name).toBe('Kopi Et');
    expect(mockLoad).toHaveBeenCalledTimes(2);
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockDelt, includePrivat: true });
  });

  test('delt klient uden storageKey → advarsel i udvikling og ingen gemt session', async () => {
    const orig = mockDelt.auth.storageKey;
    delete (mockDelt.auth as { storageKey?: string }).storageKey;
    try {
      mockLoad.mockResolvedValueOnce({ ...svar(), sessionsloes: true });
      await st().load();
      expect(console.warn).toHaveBeenCalledWith('[useStore] den delte klient har ingen storageKey — antager ingen gemt session');
      expect(mockLoad).toHaveBeenCalledWith({ klient: mockGaest, includePrivat: true });
    } finally {
      mockDelt.auth.storageKey = orig;
    }
  });

  test('synkron fejl i laesKopi springer ikke friskGen-oprydningen over', async () => {
    mockLaesKopi.mockImplementation(() => { throw new Error('sync'); });
    mockLoad.mockResolvedValueOnce(svar());
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st().source).toBe('live');
    mockLoad.mockResolvedValueOnce(svar());
    await st().load();
    expect(mockLoad).toHaveBeenCalledTimes(2);
  });
});

describe('defekt kopi og kopilæsning (I1, M2, M3)', () => {
  const defekt = () => {
    const k = kopi() as unknown as { data: Record<string, unknown> };
    delete k.data.mergedFrom;
    return k as never;
  };

  test('defekt kopi + frisk fejler → fejlbesked, load() afsluttes, kopien slettes', async () => {
    mockLaesKopi.mockResolvedValue(defekt());
    mockLoad.mockRejectedValue(new Error('net'));
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st()).toMatchObject({ status: 'error', source: null, model: null });
    expect(mockSletKopi).toHaveBeenCalled();
  });

  test('defekt kopi + frisk lander → live som normalt, kopien slettes', async () => {
    const frisk = deferred<unknown>();
    mockLaesKopi.mockResolvedValue(defekt());
    mockLoad.mockReturnValue(frisk.promise);
    useStore.setState({ modelIdentitet: null });
    const p = st().load();
    await flush(); await flush();
    expect(st().source).toBeNull(); // kopien kunne ikke vises
    frisk.resolve(svar());
    await p;
    expect(st().source).toBe('live');
    expect(mockSletKopi).toHaveBeenCalled();
  });

  test('kopilæsning færdig efter identitetsskift → kopien anvendes ikke', async () => {
    const kopiD = deferred<unknown>();
    mockLaesKopi.mockReturnValueOnce(kopiD.promise).mockResolvedValue(null);
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    useStore.setState({ session: sess('u1'), rolle: 'redaktion', modelIdentitet: 'u1:redaktion' });
    void st().load();
    st().haandterAuthEvent('SIGNED_OUT', null); // identitetsskift → ny generation
    kopiD.resolve(kopi());
    await flush(); await flush();
    expect(st().source).toBeNull();
    expect(st().model).toBeNull();
  });

  test('kopi, der lander efter fejlbeskeden, erstatter den', async () => {
    loadTiming.kopiVentMs = 20;
    const kopiD = deferred<unknown>();
    mockLaesKopi.mockReturnValue(kopiD.promise);
    mockLoad.mockRejectedValue(new Error('net'));
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st().status).toBe('error');
    kopiD.resolve(kopi());
    await flush(); await flush(); await flush();
    expect(st()).toMatchObject({ status: 'ready', source: 'cache', friskFejl: true });
  });

  test('log ud i fejltilstand henter forfra som gæst', async () => {
    mockLaesKopi.mockResolvedValue(null);
    useStore.setState({ session: sess('u1'), rolle: 'redaktion', modelIdentitet: 'u1:redaktion' });
    mockLoad.mockRejectedValueOnce(new Error('net')).mockRejectedValueOnce(new Error('net'));
    await st().load();
    expect(st().status).toBe('error');
    mockLoad.mockResolvedValue(svar());
    st().haandterAuthEvent('SIGNED_OUT', null);
    await flush(); await flush(); await flush();
    expect(st()).toMatchObject({ status: 'ready', source: 'live', error: null });
  });

  test('kopilæsning der hænger → fejlvejen venter højst kopiVentMs, så fejlbesked', async () => {
    loadTiming.kopiVentMs = 20;
    mockLaesKopi.mockReturnValue(new Promise(() => undefined));
    mockLoad.mockRejectedValue(new Error('net'));
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st()).toMatchObject({ status: 'error', source: null, model: null });
  });
});

describe('stille overgang fra kopi til frisk (Task 7a)', () => {
  const person = (id: string, name: string) => ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false });
  const friskSvar = (over: Record<string, unknown> = {}) => ({
    ...svar(),
    db: { persons: [person('1', 'Frisk Et'), person('2', 'Frisk To')], unions: [], parentChild: [] },
    ...over,
  });
  type BioSvar = LoadedBios;
  const vis = async (frisk: Deferred<unknown>, bioBy?: Record<string, string>) => {
    mockLoad.mockReturnValue(frisk.promise);
    mockLaesKopi.mockResolvedValue(kopi({ bioBy: bioBy ?? { '1': 'K1', '2': 'K2' } }));
    useStore.setState({ modelIdentitet: null });
    void st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
  };

  test('overgang: loadEpoch uændret, fornyetEpoch +1, ét set', async () => {
    const frisk = deferred<unknown>();
    const bios = deferred<BioSvar>();
    await vis(frisk);
    const epoch = st().loadEpoch;
    const fornyet = st().fornyetEpoch;
    const fokus = st().focusId;
    let antal = 0;
    const unsub = useStore.subscribe(() => { antal++; });
    frisk.resolve(friskSvar({ loadBios: () => bios.promise }));
    await flush(); await flush();
    unsub();
    expect(antal).toBe(1);
    expect(st().source).toBe('live');
    expect(st().friskFejl).toBe(false);
    expect(st().ditVenter).toBe(false);
    expect(st().loadEpoch).toBe(epoch);
    expect(st().fornyetEpoch).toBe(fornyet + 1);
    expect(st().focusId).toBe(fokus);
    expect(st().model?.byId['1'].name).toBe('Frisk Et');
    expect(st().model?.byId['1'].bio).toBe('K1');
    expect(st().biosStatus).toBe('komplet');
  });

  test('kopiens bios består til friske; komplet erstatter alle (tom for manglende)', async () => {
    const frisk = deferred<unknown>();
    const bios = deferred<BioSvar>();
    await vis(frisk);
    frisk.resolve(friskSvar({ loadBios: () => bios.promise }));
    await flush(); await flush();
    expect(st().model?.byId['2'].bio).toBe('K2');
    const fornyet = st().fornyetEpoch;
    bios.resolve({ bioBy: { '1': 'Ny' }, komplet: true, hentede: ['1', '2'] });
    await flush(); await flush();
    expect(st().model?.byId['1'].bio).toBe('Ny');
    expect(st().model?.byId['2'].bio).toBe('');
    expect(st().biosStatus).toBe('komplet');
    expect(st().fornyetEpoch).toBe(fornyet + 1);
  });

  test('delvis rører kun de hentede', async () => {
    const frisk = deferred<unknown>();
    const bios = deferred<BioSvar>();
    await vis(frisk);
    frisk.resolve(friskSvar({ loadBios: () => bios.promise }));
    await flush(); await flush();
    const fornyet = st().fornyetEpoch;
    bios.resolve({ bioBy: { '1': 'Ny' }, komplet: false, hentede: ['1'] });
    await flush(); await flush();
    expect(st().model?.byId['1'].bio).toBe('Ny');
    expect(st().model?.byId['2'].bio).toBe('K2');
    expect(st().biosStatus).toBe('delvis');
    expect(st().fornyetEpoch).toBe(fornyet);
  });

  test('delvis rydder en bekræftet tom bio og tæller fornyetEpoch op', async () => {
    const frisk = deferred<unknown>();
    const bios = deferred<BioSvar>();
    await vis(frisk);
    frisk.resolve(friskSvar({
      canonicalIdById: { '1': '1', '11': '1', '2': '2', '22': '2' },
      loadBios: () => bios.promise,
    }));
    await flush(); await flush();
    const fornyet = st().fornyetEpoch;
    bios.resolve({ bioBy: {}, komplet: false, hentede: ['1', '11', '2'] });
    await flush(); await flush();
    expect(st().model?.byId['1'].bio).toBe('');
    expect(st().model?.byId['2'].bio).toBe('K2'); // alias 22 blev ikke hentet
    expect(st().biosStatus).toBe('delvis');
    expect(st().fornyetEpoch).toBe(fornyet + 1);
  });

  test('kopiens bios stemples kun på personer, der findes i den friske model', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    frisk.resolve(friskSvar({
      db: { persons: [person('1', 'Frisk Et')], unions: [], parentChild: [] },
      loadBios: () => new Promise(() => undefined),
    }));
    await flush(); await flush();
    expect(st().model?.persons.map((p) => p.id)).toEqual(['1']);
    expect(st().model?.byId['2']).toBeUndefined();
  });

  test('fristen sætter ikke fejl oven på kopiens bios', async () => {
    jest.useFakeTimers();
    try {
      const frisk = deferred<unknown>();
      mockLoad.mockReturnValue(frisk.promise);
      mockLaesKopi.mockResolvedValue(kopi());
      useStore.setState({ modelIdentitet: null });
      void st().load();
      await jest.advanceTimersByTimeAsync(10);
      expect(st().source).toBe('cache');
      frisk.resolve(friskSvar({ loadBios: () => new Promise(() => undefined) }));
      await jest.advanceTimersByTimeAsync(10);
      expect(st().source).toBe('live');
      await jest.advanceTimersByTimeAsync(BIOS_FRIST_MS + 1000);
      expect(st().biosStatus).toBe('komplet');
    } finally {
      jest.useRealTimers();
    }
  });

  test('bio-fejl sætter ikke fejl oven på kopiens bios', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    frisk.resolve(friskSvar({ loadBios: () => Promise.reject(new Error('bio')) }));
    await flush(); await flush();
    expect(st().biosStatus).toBe('komplet');
    expect(st().model?.byId['1'].bio).toBe('K1');
  });

  test('uden kopi: live-grenen bumper loadEpoch som før', async () => {
    const epoch = st().loadEpoch;
    const fornyet = st().fornyetEpoch;
    mockLoad.mockResolvedValueOnce(svar());
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st().loadEpoch).toBe(epoch + 1);
    expect(st().fornyetEpoch).toBe(fornyet);
  });

  test('genhentFrisk nulstiller ikke træer og er no-op under en kørende hentning', async () => {
    mockLaesKopi.mockResolvedValue(kopi());
    mockLoad.mockRejectedValue(new Error('net'));
    useStore.setState({ modelIdentitet: null });
    await st().load();
    expect(st().friskFejl).toBe(true);
    const epoch = st().loadEpoch;
    const fokus = st().focusId;
    mockLoad.mockReset();
    const frisk = deferred<unknown>();
    mockLoad.mockReturnValue(frisk.promise);
    void st().genhentFrisk();
    void st().genhentFrisk();
    await flush(); await flush();
    expect(mockLoad).toHaveBeenCalledTimes(1);
    expect(st().source).toBe('cache');
    expect(st().status).toBe('ready');
    expect(st().loadEpoch).toBe(epoch);
    expect(st().focusId).toBe(fokus);
    expect(st().model?.byId['1'].name).toBe('Kopi Et');
  });

  test('load() under kopifasen starter ikke en ny frisk hentning', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    void st().load();
    await flush();
    expect(mockLoad).toHaveBeenCalledTimes(1);
  });
});

describe('fokus, »mig« og kort ved overgangen (Task 7b)', () => {
  const person = (id: string, name: string) => ({ id, name, born: null, died: null, years: '', title: '', bio: '', privat: false });
  const friskMed = (ids: string[], over: Record<string, unknown> = {}) => ({
    ...svar(),
    db: { persons: ids.map((i) => person(i, 'Frisk ' + i)), unions: [], parentChild: [] },
    ...over,
  });
  const kopiMed = (dataOver: Record<string, unknown>) => {
    const k = kopi() as unknown as { data: Record<string, unknown> };
    return { ...k, data: { ...k.data, ...dataOver } } as never;
  };
  const vis = async (frisk: Deferred<unknown>, k: unknown = kopi()) => {
    mockLoad.mockReturnValue(frisk.promise);
    mockLaesKopi.mockResolvedValue(k);
    useStore.setState({ modelIdentitet: null });
    void st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
  };

  test('fokus på forsvundet person → stamfader, FOKUS_KEY ikke skrevet', async () => {
    await AsyncStorage.setItem('daa_trae_fokus', '2');
    const frisk = deferred<unknown>();
    await vis(frisk);
    expect(st().focusId).toBe('2');
    frisk.resolve(friskMed(['1']));
    await flush(); await flush();
    expect(st().source).toBe('live');
    expect(st().focusId).toBe('1');
    expect(st().traeer.dit.focusId).toBe('1');
    expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('2');
  });

  test('gyldigt fokus bevares uændret ved overgangen', async () => {
    await AsyncStorage.setItem('daa_trae_fokus', '2');
    const frisk = deferred<unknown>();
    await vis(frisk);
    const sporFoer = st().snapPath;
    frisk.resolve(friskMed(['1', '2']));
    await flush(); await flush();
    expect(st().focusId).toBe('2');
    expect(st().snapPath).toEqual(sporFoer);
  });

  test('ditVenter → fokus ved gemt »mig« efter overgang', async () => {
    await AsyncStorage.multiSet([['daa_me_id', '3'], ['daa_me_rolle', 'mig']]);
    const frisk = deferred<unknown>();
    await vis(frisk);
    expect(st().ditVenter).toBe(true);
    const epoch = st().loadEpoch;
    frisk.resolve(friskMed(['1', '2', '3']));
    await flush(); await flush();
    expect(st().ditVenter).toBe(false);
    expect(st().focusId).toBe('3');
    expect(st().traeer.dit.focusId).toBe('3');
    expect(st().meId).toBe('3');
    expect(st().loadEpoch).toBe(epoch);
  });

  test('ditVenter, og gemt fokus findes heller ikke i frisk → fallback, intet gemt', async () => {
    await AsyncStorage.setItem('daa_trae_fokus', '999');
    const frisk = deferred<unknown>();
    await vis(frisk);
    expect(st().ditVenter).toBe(true);
    frisk.resolve(friskMed(['1', '2']));
    await flush(); await flush();
    expect(st().ditVenter).toBe(false);
    expect(st().focusId).toBe('1');
    expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('999');
  });

  test('»mig« valgt i kopifasen overlever og gemmes', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    await st().setMe('2');
    expect(await AsyncStorage.getItem('daa_me_id')).toBeNull();
    frisk.resolve(friskMed(['1', '2']));
    await flush(); await flush();
    expect(st().source).toBe('live');
    expect(st().meId).toBe('2');
    expect(await AsyncStorage.getItem('daa_me_id')).toBe('2');
    expect(await AsyncStorage.getItem('daa_me_rolle')).toBe('mig');
  });

  test('uden »mig«-valg i kopifasen skrives intet', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    frisk.resolve(friskMed(['1', '2']));
    await flush(); await flush();
    expect(await AsyncStorage.getItem('daa_me_id')).toBeNull();
    expect(await AsyncStorage.getItem('daa_trae_fokus')).toBeNull();
  });

  test('ditVenter med slægtens træ aktivt → aktivtTrae og slægtens træ bevares; Dit starter ved »mig«', async () => {
    await AsyncStorage.multiSet([['daa_me_id', '3'], ['daa_me_rolle', 'mig']]);
    const frisk = deferred<unknown>();
    await vis(frisk);
    expect(st().ditVenter).toBe(true);
    st().aktiverTrae('slaegt');
    st().setFocus('2', 'slaegt');
    const fokus = st().focusId;
    expect(fokus).toBe('2');
    frisk.resolve(friskMed(['1', '2', '3']));
    await flush(); await flush();
    expect(st().ditVenter).toBe(false);
    expect(st().aktivtTrae).toBe('slaegt');
    expect(st().focusId).toBe(fokus);
    expect(st().traeer.slaegt.focusId).toBe('2');
    expect(st().traeer.dit.focusId).toBe('3');
  });

  test('»mig« valgt i kopifasen overlever genhentFrisk', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    await st().setMe('2');
    mockLoad.mockReset();
    mockLoad.mockRejectedValueOnce(new Error('net'));
    // frisk (deferred) afvises ikke: start en ny runde ved at lade den første fejle
    frisk.resolve(Promise.reject(new Error('net')));
    await flush(); await flush();
    expect(st().source).toBe('cache');
    expect(st().friskFejl).toBe(true);
    mockLoad.mockResolvedValue(friskMed(['1', '2']));
    await st().genhentFrisk();
    await flush(); await flush();
    expect(st().source).toBe('live');
    expect(st().meId).toBe('2');
    expect(await AsyncStorage.getItem('daa_me_id')).toBe('2');
  });

  test('»mig« valgt i kopifasen kasseres ved identitetsskift', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    await st().setMe('2');
    mockLoad.mockReset();
    mockLoad.mockResolvedValue(friskMed(['1', '2']));
    mockFetchProfile.mockResolvedValue({ rolle: 'redaktion', reventlowPersonId: null });
    mockGetSession.mockResolvedValue({ data: { session: sess('u2') } });
    st().haandterAuthEvent('SIGNED_IN', sess('u2'));
    for (let i = 0; i < 6; i++) await flush();
    expect(st().source).toBe('live');
    expect(st().meId).toBeNull();
    expect(await AsyncStorage.getItem('daa_me_id')).toBeNull();
  });

  test('ditVenter: »mig« valgt i kopifasen går forud for gemt fokus', async () => {
    await AsyncStorage.setItem('daa_trae_fokus', '999');
    const frisk = deferred<unknown>();
    await vis(frisk);
    expect(st().ditVenter).toBe(true);
    await st().setMe('2');
    frisk.resolve(friskMed(['1', '2', '999']));
    await flush(); await flush();
    expect(st().traeer.dit.focusId).toBe('2');
  });

  test('fokus på en person, der er slået sammen i frisk, bevares på den kanoniske', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    st().setFocus('2');
    expect(st().focusId).toBe('2');
    frisk.resolve(friskMed(['1', '3'], { canonicalIdById: { '2': '3' } }));
    await flush(); await flush();
    expect(st().focusId).toBe('3');
  });

  test('geo bestilt i kopifasen uden kopi-geo → frisk geo hentes ved overgangen', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    await st().loadGeo(); // kort-flade spørger, mens kopien vises
    const loadGeo = jest.fn().mockResolvedValue({ points: [], marker: 'frisk' });
    frisk.resolve(friskMed(['1', '2'], { loadGeo }));
    await flush(); await flush();
    expect(loadGeo).toHaveBeenCalledTimes(1);
    expect(st().geoLoaded).toBe(true);
  });

  test('kopi med geo, men ingen flade har bedt om det → ingen ivrig hentning', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk, kopiMed({ geo: { points: [], marker: 'kopi' } }));
    const loadGeo = jest.fn().mockResolvedValue({ points: [] });
    frisk.resolve(friskMed(['1', '2'], { loadGeo }));
    await flush(); await flush();
    expect(loadGeo).not.toHaveBeenCalled();
    expect(st().geoLoaded).toBe(false);
  });

  test('kopi-geo nulstilles ved overgang; bestilt geo hentes frisk, og friske bios lander stadig', async () => {
    const frisk = deferred<unknown>();
    const bios = deferred<LoadedBios>();
    await vis(frisk, kopiMed({ geo: { points: [], marker: 'kopi' } }));
    expect(st().geoLoaded).toBe(true);
    await st().loadGeo(); // flade spørger i kopifasen
    const loadGeo = jest.fn().mockResolvedValue({ points: [], marker: 'frisk' });
    frisk.resolve(friskMed(['1', '2'], { loadGeo, loadBios: () => bios.promise }));
    await flush(); await flush();
    expect(loadGeo).toHaveBeenCalledTimes(1);
    expect((st().geo as unknown as { marker: string }).marker).toBe('frisk');
    expect(st().geoLoaded).toBe(true);
    bios.resolve({ bioBy: { '1': 'Frisk bio' }, komplet: true, hentede: ['1', '2'] });
    await flush(); await flush();
    expect(st().model?.byId['1'].bio).toBe('Frisk bio');
  });

  test('uden vist geo nulstilles geo og hentes ikke af sig selv', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk);
    const loadGeo = jest.fn().mockResolvedValue({ points: [] });
    frisk.resolve(friskMed(['1', '2'], { loadGeo }));
    await flush(); await flush();
    expect(st().geoLoaded).toBe(false);
    expect(loadGeo).not.toHaveBeenCalled();
    await st().loadGeo(); // useGeoOnMount ved fornyetEpoch
    expect(loadGeo).toHaveBeenCalledTimes(1);
    expect(st().geoLoaded).toBe(true);
  });

  test('overgangen erstatter aux, hændelser, stories, pins og generationskoordinater', async () => {
    const frisk = deferred<unknown>();
    await vis(frisk, kopiMed({
      aux: { k: 1 }, haendelserBy: { '1': ['kopi'] }, storieBy: { '1': ['kopi'] },
      feedPins: [{ k: 1 }], genCoordsByPerson: { '1': { k: 1 } }, livsdatoBy: { '1': { k: 1 } },
    }));
    expect(st().feedPins).toHaveLength(1);
    frisk.resolve(friskMed(['1', '2'], {
      aux: { f: 1 }, haendelserBy: { '2': ['frisk'] }, storieBy: { '2': ['frisk'] },
      feedPins: [{ f: 1 }, { f: 2 }], genCoordsByPerson: { '2': { f: 1 } }, livsdatoBy: { '2': { f: 1 } },
    }));
    await flush(); await flush();
    expect(st().aux).toEqual({ f: 1 });
    expect(st().haendelserBy).toEqual({ '2': ['frisk'] });
    expect(st().storieBy).toEqual({ '2': ['frisk'] });
    expect(st().feedPins).toEqual([{ f: 1 }, { f: 2 }]);
    expect(st().genCoordsByPerson).toEqual({ '2': { f: 1 } });
    expect(st().livsdatoBy).toEqual({ '2': { f: 1 } });
  });
});

describe('skriv og kassér kopien (Task 8)', () => {
  const flag = (id: string) => ({ id, levende: false, privat: false });
  const gaest = (over: Record<string, unknown> = {}) => ({
    ...svar(), sessionsloes: true, raaPersonFlag: [flag('1')],
    degraderet: { haendelser: false, historier: false, livsdatoer: false, pins: false },
    udgaveLag: { lineage: { byPerson: {}, list: [], navn: {} }, sourcesBy: {}, linjeRaekkerBy: {}, udgaver: [], udgaveForPersonRaekke: {}, bogNrBy: {} },
    aux: { sourcesBy: {}, estatesBy: {}, officesBy: {}, mediaBy: {}, mediaById: {}, mediaByObjekt: {}, ownersByEstate: {}, estateList: [], estateById: {}, godsListe: [] },
    ...over,
  });

  test('delt klient kan aldrig skrive', async () => {
    mockLoad.mockResolvedValueOnce({ ...gaest(), sessionsloes: false });
    await st().load();
    await flush(); await flush();
    expect(mockSkrivKopi).not.toHaveBeenCalled();
  });

  test('sessionsløs indlæsning skrives', async () => {
    mockLoad.mockResolvedValueOnce(gaest());
    useStore.setState({ modelIdentitet: null });
    await st().load();
    await flush(); await flush();
    expect(mockSkrivKopi).toHaveBeenCalledTimes(1);
  });

  test('skriveren kaldes, selv om generationen er skiftet', async () => {
    const gammel = deferred<unknown>();
    mockLoad.mockReturnValueOnce(gammel.promise).mockReturnValue(deferred<unknown>().promise);
    useStore.setState({ modelIdentitet: null });
    void st().load();
    st().haandterAuthEvent('SIGNED_OUT', null); // identitetsskift → ny generation
    useStore.setState({ modelIdentitet: 'u1:redaktion' });
    gammel.resolve(gaest());
    await flush(); await flush();
    expect(st().model).toBeNull(); // resultatet blev kasseret i butikken ...
    expect(mockSkrivKopi).toHaveBeenCalledTimes(1); // ... men skriveren fik det alligevel
  });

  test('geo i kopien kun hvis en kortflade har bedt om det', async () => {
    const loadGeo = jest.fn().mockResolvedValue({ points: [], byPerson: {}, byEstate: {} });
    mockLoad.mockResolvedValueOnce(gaest({ loadGeo }));
    useStore.setState({ modelIdentitet: null });
    await st().load();
    await flush(); await flush();
    expect(mockSkrivKopi).toHaveBeenCalledTimes(1);
    expect(loadGeo).not.toHaveBeenCalled();
    expect(mockSkrivKopi.mock.calls[0][0].data.geo).toBeNull();
  });

  test('geo-bestillingen overlever at næste indlæsning også bestiller geo', async () => {
    jest.useFakeTimers();
    try {
      const biosA = deferred<LoadedBios>();
      const geoA = { points: [], byPerson: {}, byEstate: {} };
      mockLoad
        .mockResolvedValueOnce(gaest({ loadBios: () => biosA.promise, loadGeo: async () => geoA }))
        .mockResolvedValueOnce(gaest());
      useStore.setState({ modelIdentitet: null });

      await st().load();
      await st().loadGeo();
      await st().load();
      await st().loadGeo();
      expect(mockLoad).toHaveBeenCalledTimes(2);
      expect(mockSkrivKopi).not.toHaveBeenCalled();

      biosA.resolve({ bioBy: {}, komplet: true, hentede: ['1'] });
      await jest.advanceTimersByTimeAsync(0);
      expect(mockSkrivKopi).toHaveBeenCalledTimes(2);
      expect(mockSkrivKopi.mock.calls[0][0].data.geo).toEqual(geoA);
    } finally {
      jest.useRealTimers();
    }
  });

  test.each(['lykkes', 'fejler'])('redaktørkopien starter først når redaktørens bio-hentning %s', async (udfald) => {
    const afgjort = deferred<void>();
    const bios = afgjort.promise.then(() => {
      if (udfald === 'fejler') throw new Error('bio');
      return { bioBy: {}, komplet: true, hentede: ['1'] };
    });
    mockLaesForsoeg.mockResolvedValue(null);
    mockLoad.mockResolvedValueOnce(gaest({ sessionsloes: false, loadBios: () => bios })).mockResolvedValueOnce(gaest());
    useStore.setState({ modelIdentitet: 'u1:redaktion' });
    await st().load();
    await flush();
    const kaldFoerBios = mockLoad.mock.calls.slice();
    afgjort.resolve();
    await flush(); await flush(); await flush();
    expect(kaldFoerBios).toEqual([[{ klient: mockDelt, includePrivat: true }]]);
    expect(mockLoad).toHaveBeenLastCalledWith({ klient: mockGaest });
    expect(mockSkrivKopi).toHaveBeenCalledTimes(1);
  });
});

describe('overgangen bevarer læserens historik (R12)', () => {
  test('senestSet og visning overlever et kanoniseret træ', async () => {
    const person = (id: string) => ({ id, name: 'P' + id, born: null, died: null, years: '', title: '', bio: '', privat: false });
    const frisk = deferred<unknown>();
    mockLoad.mockReturnValue(frisk.promise);
    mockLaesKopi.mockResolvedValue(kopi());
    useStore.setState({ modelIdentitet: null });
    void st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
    st().setFocus('2');
    useStore.setState({ senestSet: ['2', '1'], visning: 'slaegtled' } as never);
    frisk.resolve({
      ...svar(),
      db: { persons: [person('1'), person('3')], unions: [], parentChild: [] },
      canonicalIdById: { '2': '3' },
    });
    await flush(); await flush();
    expect(st().focusId).toBe('3');
    expect(st().traeer.dit.senestSet).toEqual(['2', '1']);
    expect(st().traeer.dit.visning).toBe('slaegtled');
  });
});

describe('harRigtigeData', () => {
  test('live og cache er rigtige data; null er det ikke', () => {
    expect(harRigtigeData({ source: 'live' })).toBe(true);
    expect(harRigtigeData({ source: 'cache' })).toBe(true);
    expect(harRigtigeData({ source: null })).toBe(false);
  });
});

describe('linjevalget fra kopifasen overlever overgangen', () => {
  const nulstil = () => useStore.setState(useStore.getInitialState(), true);
  beforeEach(() => { nulstil(); useStore.setState({ modelIdentitet: null }); });
  afterEach(nulstil);

  const person = (id: string) => ({ id, name: 'Frisk ' + id, born: null, died: null, years: '', title: '', bio: '', privat: false });
  const vaelgIKopien = async () => {
    const frisk = deferred<unknown>();
    mockLoad.mockReturnValue(frisk.promise);
    mockLaesKopi.mockResolvedValue(kopi());
    void st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
    st().setSporLinje('kvinde');
    expect(await AsyncStorage.getItem('daa_spor_linje')).toBe('kvinde');
    await AsyncStorage.setItem('daa_spor_linje', 'mand'); // overgangen må ikke læse lageret igen
    return frisk;
  };
  const friskUdenTo = (over: Record<string, unknown> = {}) => ({
    ...svar(), db: { persons: [person('1'), person('3')], unions: [], parentChild: [] }, ...over,
  });

  test('fokus mangler i den friske model → stadig kvindelinje', async () => {
    await AsyncStorage.setItem('daa_trae_fokus', '2');
    const frisk = await vaelgIKopien();
    expect(st().focusId).toBe('2');
    frisk.resolve(friskUdenTo());
    await flush(); await flush();
    expect(st()).toMatchObject({ source: 'live', focusId: '1', sporLinje: 'kvinde' });
    expect(st().traeer.dit.sporLinje).toBe('kvinde');
    expect(st().traeer.slaegt.sporLinje).toBe('mand');
  });

  test('fokus kanoniseret til en anden person → stadig kvindelinje', async () => {
    await AsyncStorage.setItem('daa_trae_fokus', '2');
    const frisk = await vaelgIKopien();
    frisk.resolve(friskUdenTo({ canonicalIdById: { '2': '3' } }));
    await flush(); await flush();
    expect(st()).toMatchObject({ source: 'live', focusId: '3', sporLinje: 'kvinde' });
    expect(st().traeer.dit.sporLinje).toBe('kvinde');
  });
});

// #444 §3: storens »ufuldstændig« følger altid det friske svar og hænger aldrig ved.
describe('ufuldstændig indlæsning', () => {
  const ufuldstaendigt = () => ({ ...svar(), ufuldstaendig: true });
  async function hentUfuldstaendigt() {
    useStore.setState({ modelIdentitet: null });
    mockLoad.mockResolvedValueOnce(ufuldstaendigt());
    await st().load();
    expect(st().ufuldstaendig).toBe(true);
  }

  test('sættes af et ufuldstændigt svar og ryddes af et efterfølgende fuldstændigt', async () => {
    await hentUfuldstaendigt();
    mockLoad.mockResolvedValueOnce(svar());
    await st().load();
    expect(st().source).toBe('live');
    expect(st().ufuldstaendig).toBe(false);
  });

  test('sættes også ved overgangen fra lokal kopi; false mens kopien vises', async () => {
    const frisk = deferred<unknown>();
    mockLoad.mockReturnValue(frisk.promise);
    mockLaesKopi.mockResolvedValue(kopi());
    useStore.setState({ modelIdentitet: null, ufuldstaendig: true });
    void st().load();
    await flush(); await flush();
    expect(st().source).toBe('cache');
    expect(st().ufuldstaendig).toBe(false);
    frisk.resolve(ufuldstaendigt());
    await flush(); await flush();
    expect(st().source).toBe('live');
    expect(st().ufuldstaendig).toBe(true);
  });

  test('false efter en fejlet indlæsning', async () => {
    await hentUfuldstaendigt();
    mockLoad.mockRejectedValue(new Error('net'));
    await st().load();
    expect(st()).toMatchObject({ status: 'error', source: null, model: null });
    expect(st().ufuldstaendig).toBe(false);
  });

  test('ryddes ved logout, før den nye indlæsning er landet', async () => {
    useStore.setState({ session: sess('u1'), rolle: 'redaktion', modelIdentitet: 'u1:redaktion' });
    mockLoad.mockResolvedValueOnce(ufuldstaendigt());
    await st().load();
    expect(st().ufuldstaendig).toBe(true);
    mockLoad.mockReturnValue(deferred<unknown>().promise);
    st().haandterAuthEvent('SIGNED_OUT', null);
    expect(st().ufuldstaendig).toBe(false);
  });
});

describe('indlæsning, der trækker ud (#820, R38-14)', () => {
  beforeEach(() => { loadTiming.langsomtMs = 20; useStore.setState({ modelIdentitet: null }); });
  afterEach(() => { loadTiming.langsomtMs = 10_000; });
  const vent = () => new Promise((r) => setTimeout(r, 40));

  test('»Prøv igen« starter et forsøg mere, og et sent svar på det første bruges', async () => {
    const foerste = deferred<unknown>();
    mockLoad.mockReturnValueOnce(foerste.promise).mockReturnValue(new Promise(() => undefined));
    const p = st().load();
    expect(st().langsomt).toBe(false);
    await vent();
    expect(st().langsomt).toBe(true);
    st().proevIgen();
    expect(st().langsomt).toBe(false);
    expect(mockLoad).toHaveBeenCalledTimes(2);
    await vent();
    expect(st().langsomt).toBe(true); // stadig intet svar: beskeden kommer igen
    foerste.resolve({ ...svar(), sessionsloes: true });
    await p;
    expect(st().source).toBe('live');
  });

  test('hænger det første forsøg, lander det nye', async () => {
    mockLoad.mockReturnValueOnce(new Promise(() => undefined)).mockResolvedValueOnce({ ...svar(), sessionsloes: true });
    const p = st().load();
    await vent();
    st().proevIgen();
    await p;
    expect(st().source).toBe('live');
  });

  test('et svar fra før et identitetsskift kasseres, også efter »Prøv igen«, og uret starter forfra', async () => {
    useStore.setState({ modelIdentitet: 'u1:redaktion' });
    const gammel = deferred<unknown>();
    mockLoad.mockReturnValueOnce(gammel.promise).mockReturnValue(new Promise(() => undefined));
    void st().load();
    await vent();
    st().proevIgen();
    st().haandterAuthEvent('SIGNED_OUT', null);
    expect(st().langsomt).toBe(false);
    gammel.resolve(svar());
    await flush(); await flush();
    expect(st().source).toBeNull();
    expect(st().model).toBeNull();
  });

  test('fejler det nye forsøg, mens det første hænger, kommer beskeden straks igen', async () => {
    loadTiming.langsomtMs = 10_000;
    mockLoad.mockReturnValueOnce(new Promise(() => undefined)).mockRejectedValue(new Error('net'));
    void st().load();
    await flush();
    st().proevIgen();
    await vent();
    expect(st().langsomt).toBe(true);
    expect(st().status).toBe('loading');
  });

  test('»Prøv igen« gør intet, når data allerede vises', () => {
    useStore.setState({ status: 'ready', source: 'cache' });
    st().proevIgen();
    expect(mockLoad).not.toHaveBeenCalled();
    expect(st().status).toBe('ready');
  });
});
