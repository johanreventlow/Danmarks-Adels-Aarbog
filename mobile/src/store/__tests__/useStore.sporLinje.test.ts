// Storen ejer, skifter og husker valget mellem mands- og kvindelinje i Slægt. Opdigtede personer og datoer.
const mockLoad = jest.fn();
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
jest.mock('../../data/seed', () => ({ get SEED() { return mockSeed(); } }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false, sessionsloesKlient: () => null }));

import AsyncStorage from '@react-native-async-storage/async-storage';
import { buildModel, type Db } from '@daa/core';
import { buildSnapPath } from '../../data/selectors';
import type { AppPerson, Model } from '../../data/types';
import { loadTiming, useStore } from '../useStore';

const mk = (id: string, name: string, born: number, koen: 'mand' | 'kvinde'): AppPerson =>
  ({ id, name, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen } as AppPerson);

// Olav → Karl ; Karl + Else → Ida, Jens ; Ida → Per.
const db = (): Db => ({
  persons: [mk('olav', 'Olav Holm', 1640, 'mand'), mk('karl', 'Karl Holm', 1670, 'mand'), mk('else', 'Else Brun', 1672, 'kvinde'),
    mk('ida', 'Ida Lindeborg', 1700, 'kvinde'), mk('jens', 'Jens Holm', 1702, 'mand'), mk('per', 'Per Lindeborg', 1730, 'mand')],
  unions: [
    { id: 'uo', p1: 'olav', p2: null, p2_name: null, year: null },
    { id: 'uk', p1: 'karl', p2: 'else', p2_name: null, year: null },
    { id: 'ui', p1: 'ida', p2: null, p2_name: null, year: null },
  ],
  parentChild: [
    { child: 'karl', parent: 'olav', union: 'uo' },
    { child: 'ida', parent: 'karl', union: 'uk' }, { child: 'ida', parent: 'else', union: 'uk' },
    { child: 'jens', parent: 'karl', union: 'uk' }, { child: 'jens', parent: 'else', union: 'uk' },
    { child: 'per', parent: 'ida', union: 'ui' },
  ],
});
const byg = (): Model => ({ ...buildModel(db()), canonicalIdById: {}, parentsUnknownByPerson: {} } as Model);

const svar = () => ({
  db: db(), udgaveLag: {}, aux: {}, rootId: 'olav', focusId: 'ida', relAId: 'olav', relBId: 'ida',
  canonicalIdById: {}, mergedFrom: {},
  geo: { points: [] }, loadGeo: async () => ({ points: [] }),
  loadBios: () => Promise.resolve({ bioBy: {}, komplet: true, hentede: ['olav', 'karl', 'else', 'ida', 'jens', 'per'] }),
  genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
});
const mockSeed = () => ({
  db: db(), udgaveLag: {}, aux: {}, geo: { points: [] }, rootId: 'olav', focusId: 'ida', relAId: 'olav', relBId: 'ida',
});

const s = () => useStore.getState();
const tomt = () => ({ focusId: null, visning: 'familie' as const, activeLinje: null, anchorId: null, up: [], down: [],
  snapPath: [], snapDepth: 0, senestSet: [], foraeldreValg: {}, sporLinje: 'mand' as const });

// Dit stamtræ i Generationer i mandslinjen.
function start(valg: Record<string, string> = {}, fid = 'ida') {
  const snap = buildSnapPath(byg(), fid, 'olav', 'mand', valg);
  useStore.setState({
    model: byg(), rootId: 'olav', status: 'ready', aktivtTrae: 'dit', visning: 'generationer',
    focusId: fid, anchorId: fid, snapPath: snap.path, snapDepth: snap.depth, foraeldreValg: valg, sporLinje: 'mand',
    senestSet: ['olav'], traeer: { dit: tomt(), slaegt: tomt() },
  });
}
const gemt = (linje: string) => AsyncStorage.setItem('daa_spor_linje', linje);
// AsyncStorage-mockens metoder er allerede jest.fn, så restoreAllMocks genskaber dem ikke: gem og sæt selv tilbage.
const laesLager = jest.mocked(AsyncStorage.getItem).getMockImplementation()!;
const retryFoer = loadTiming.retryMs;

beforeEach(async () => {
  mockLoad.mockReset();
  await AsyncStorage.clear();
  useStore.setState(useStore.getInitialState(), true);
  loadTiming.retryMs = 0;
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});
afterEach(() => {
  loadTiming.retryMs = retryFoer;
  jest.mocked(AsyncStorage.getItem).mockImplementation(laesLager);
  jest.restoreAllMocks();
});

describe('setSporLinje', () => {
  test('skift beholder fokus, tømmer swipes og bygger sporet om', () => {
    start({ ida: 'karl' });
    s().setSporLinje('kvinde');
    expect(s()).toMatchObject({ focusId: 'ida', sporLinje: 'kvinde', foraeldreValg: {}, senestSet: ['olav'] });
    expect(s().snapPath.slice(0, 2)).toEqual(['else', 'ida']);
    expect(s().snapPath[s().snapDepth]).toBe('ida');
  });
  test('tryk på den valgte linje rører ikke swipes', () => {
    start({ ida: 'else' });
    const sti = s().snapPath;
    s().setSporLinje('mand');
    expect(s().snapPath).toBe(sti);
    expect(s().foraeldreValg).toEqual({ ida: 'else' });
  });
  test('frem og tilbage giver den rene mandslinje', () => {
    start({ ida: 'else' });
    s().setSporLinje('kvinde');
    s().setSporLinje('mand');
    expect(s().snapPath.slice(0, 3)).toEqual(['olav', 'karl', 'ida']);
    expect(s().foraeldreValg).toEqual({});
  });
  test('uden registrerede forældre begynder sporet ved personen', () => {
    start({}, 'olav');
    s().setSporLinje('kvinde');
    expect(s()).toMatchObject({ focusId: 'olav', sporLinje: 'kvinde', snapDepth: 0 });
    expect(s().snapPath[0]).toBe('olav');
  });
  test('gemmes straks uanset datakilde', async () => {
    for (const source of ['live', 'cache', 'seed'] as const) {
      await AsyncStorage.clear();
      useStore.setState({ sporLinje: 'mand', source });
      s().setSporLinje('kvinde');
      expect(await AsyncStorage.getItem('daa_spor_linje')).toBe('kvinde');
    }
  });
  test('afvist skrivning: valget gælder stadig, og afvisningen fanges', async () => {
    start();
    const skriv = jest.spyOn(AsyncStorage, 'setItem').mockRejectedValueOnce(new Error('fuldt lager'));
    const ubehandlede: unknown[] = [];
    const fang = (e: unknown) => { ubehandlede.push(e); };
    process.on('unhandledRejection', fang);
    try {
      s().setSporLinje('kvinde');
      await new Promise((r) => setTimeout(r, 10));
    } finally {
      process.off('unhandledRejection', fang);
    }
    expect(skriv).toHaveBeenCalledWith('daa_spor_linje', 'kvinde');
    expect(s().sporLinje).toBe('kvinde');
    expect(ubehandlede).toEqual([]);
  });
  test('uden model sættes kun linje og tomme valg', () => {
    useStore.setState({ focusId: 'ida', snapPath: ['ida'], foraeldreValg: { ida: 'else' } });
    const sti = s().snapPath;
    s().setSporLinje('kvinde');
    expect(s()).toMatchObject({ sporLinje: 'kvinde', foraeldreValg: {} });
    expect(s().snapPath).toBe(sti);
  });
  test('med slægtens træ aktivt skifter kun Dit stamtræ', () => {
    start({ ida: 'else' });
    s().aktiverTrae('slaegt'); // Dit lægges i sin plads
    useStore.setState({ focusId: 'per', foraeldreValg: { per: 'ida' } });
    s().setSporLinje('kvinde');
    expect(s()).toMatchObject({ sporLinje: 'mand', focusId: 'per', foraeldreValg: { per: 'ida' } });
    expect(s().traeer.dit).toMatchObject({ sporLinje: 'kvinde', focusId: 'ida', foraeldreValg: {} });
    expect(s().traeer.dit.snapPath.slice(0, 2)).toEqual(['else', 'ida']);
  });
});

describe('linjen i de øvrige overgange', () => {
  test('aktiverTrae frem og tilbage: Dit er stadig kvinde, slægtens træ mand', () => {
    start();
    s().setSporLinje('kvinde');
    s().aktiverTrae('slaegt');
    expect(s().sporLinje).toBe('mand');
    s().aktiverTrae('dit');
    expect(s().sporLinje).toBe('kvinde');
    expect(s().traeer.slaegt.sporLinje).toBe('mand');
  });
  test('gaaTil tømmer swipes, linjen består', () => {
    start();
    s().setSporLinje('kvinde');
    useStore.setState({ foraeldreValg: { ida: 'karl' } });
    s().gaaTil('per', 'dit');
    expect(s()).toMatchObject({ focusId: 'per', sporLinje: 'kvinde', foraeldreValg: {} });
    expect(s().snapPath).toEqual(['else', 'ida', 'per']);
  });
  test('setVisning(generationer) bygger stien gennem mor', () => {
    start();
    useStore.setState({ sporLinje: 'kvinde', visning: 'familie', snapPath: [], snapDepth: 0 });
    s().setVisning('generationer');
    expect(s().snapPath).toEqual(['else', 'ida', 'per']);
    expect(s().snapDepth).toBe(1);
  });
  test('setFocus(id, dit) bruger Dits linje, mens slægtens træ er aktivt', () => {
    start();
    useStore.setState({ sporLinje: 'kvinde' });
    s().aktiverTrae('slaegt');
    s().setFocus('per', 'dit');
    expect(s().traeer.dit.snapPath).toEqual(['else', 'ida', 'per']);
    expect(s().sporLinje).toBe('mand');
  });
});

describe('det gemte valg ved indlæsning', () => {
  test('gemt kvinde: stien fra det gemte fokus går gennem mor', async () => {
    await gemt('kvinde');
    await AsyncStorage.setItem('daa_trae_fokus', 'per');
    mockLoad.mockResolvedValueOnce(svar());
    await s().load();
    expect(s()).toMatchObject({ source: 'live', focusId: 'per', sporLinje: 'kvinde' });
    expect(s().snapPath).toEqual(['else', 'ida', 'per']);
    expect(s().traeer.dit.sporLinje).toBe('kvinde');
    expect(s().traeer.slaegt.sporLinje).toBe('mand');
  });
  test('eksempeldata bruger også det gemte valg', async () => {
    await gemt('kvinde');
    mockLoad.mockRejectedValue(new Error('offline'));
    await s().load();
    expect(s()).toMatchObject({ source: 'seed', sporLinje: 'kvinde' });
  });
  test.each([['ukendt værdi', 'x'], ['manglende værdi', null]])('%s giver mandslinje', async (_navn, vaerdi) => {
    if (vaerdi) await gemt(vaerdi);
    mockLoad.mockResolvedValueOnce(svar());
    await s().load();
    expect(s()).toMatchObject({ status: 'ready', source: 'live', sporLinje: 'mand' });
  });
  test('afvist læsning giver mandslinje uden at koste fokus og »Senest set«', async () => {
    await gemt('kvinde');
    await AsyncStorage.setItem('daa_trae_fokus', 'per');
    await AsyncStorage.setItem('daa_senest_set', JSON.stringify(['jens']));
    // Kun linjens nøgle fejler; fokus og »Senest set« læses normalt.
    jest.mocked(AsyncStorage.getItem).mockImplementation((key, ...rest) =>
      key === 'daa_spor_linje' ? Promise.reject(new Error('lager')) : laesLager(key, ...rest));
    mockLoad.mockResolvedValueOnce(svar());
    await s().load();
    expect(s()).toMatchObject({ status: 'ready', source: 'live', sporLinje: 'mand', focusId: 'per', senestSet: ['jens'] });
  });
  test('et valg truffet, mens load() venter på nettet, vinder', async () => {
    await gemt('mand');
    await AsyncStorage.setItem('daa_trae_fokus', 'per');
    let land!: (v: unknown) => void;
    mockLoad.mockReturnValueOnce(new Promise((r) => { land = r; }));
    const p = s().load();
    s().setSporLinje('kvinde');
    land(svar());
    await p;
    expect(s()).toMatchObject({ source: 'live', sporLinje: 'kvinde' });
    expect(s().snapPath).toEqual(['else', 'ida', 'per']);
  });
  test.each([['live', false], ['eksempeldata', true]])('ny load() efter et valg beholder det (første indlæsning: %s)', async (_navn, offline) => {
    if (offline) mockLoad.mockRejectedValueOnce(new Error('offline')).mockRejectedValueOnce(new Error('offline'));
    else mockLoad.mockResolvedValueOnce(svar());
    await s().load();
    s().setSporLinje('kvinde');
    await gemt('mand');
    mockLoad.mockResolvedValueOnce(svar());
    await s().load();
    expect(s()).toMatchObject({ source: 'live', sporLinje: 'kvinde' });
    expect(s().traeer.dit.sporLinje).toBe('kvinde');
  });
});
