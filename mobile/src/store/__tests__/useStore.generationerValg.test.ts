// Storen husker forældrevalg pr. træ (#715, Task 4). Opdigtede personer.
const mockLoad = jest.fn();
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
jest.mock('../../data/seed', () => ({ get SEED() { return mockSeed(); } }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false, sessionsloesKlient: () => null }));

import AsyncStorage from '@react-native-async-storage/async-storage';
import { buildModel, type Db } from '@daa/core';
import { buildSnapPath } from '../../data/selectors';
import { taelVisningskanter } from '../../data/foraeldreSider';
import type { AppPerson, Model } from '../../data/types';
import { useStore } from '../useStore';

const mk = (id: string, name: string, born: number, koen: 'mand' | 'kvinde' | null = null): AppPerson =>
  ({ id, name, born, died: null, years: `* ${born}`, title: '', bio: '', privat: false, koen } as AppPerson);

// Olav → Karl ; Karl + Else → Ida, Jens ; Ida → Per → Tove, Tina, Tor, Tage.
const db = (): Db => ({
  persons: [mk('olav', 'Olav Holm', 1640, 'mand'), mk('karl', 'Karl Holm', 1670, 'mand'), mk('else', 'Else Brun', 1672, 'kvinde'),
    mk('ida', 'Ida Lindeborg', 1700, 'kvinde'), mk('jens', 'Jens Holm', 1702, 'mand'), mk('per', 'Per Lindeborg', 1730, 'mand'),
    mk('tove', 'Tove Lindeborg', 1760, 'kvinde'), mk('tina', 'Tina Lindeborg', 1761, 'kvinde'),
    mk('tor', 'Tor Lindeborg', 1762, 'mand'), mk('tage', 'Tage Lindeborg', 1763, 'mand')],
  unions: [
    { id: 'uo', p1: 'olav', p2: null, p2_name: null, year: null },
    { id: 'uk', p1: 'karl', p2: 'else', p2_name: null, year: null },
    { id: 'ui', p1: 'ida', p2: null, p2_name: null, year: null },
    { id: 'up', p1: 'per', p2: null, p2_name: null, year: null },
  ],
  parentChild: [
    { child: 'karl', parent: 'olav', union: 'uo' },
    { child: 'ida', parent: 'karl', union: 'uk' }, { child: 'ida', parent: 'else', union: 'uk' },
    { child: 'jens', parent: 'karl', union: 'uk' }, { child: 'jens', parent: 'else', union: 'uk' },
    { child: 'per', parent: 'ida', union: 'ui' },
    ...['tove', 'tina', 'tor', 'tage'].map((child) => ({ child, parent: 'per', union: 'up' })),
  ],
});
const byg = (): Model => ({ ...buildModel(db()), canonicalIdById: {}, parentsUnknownByPerson: {} } as Model);

const svar = (udgaveLag: Record<string, unknown> = {}) => ({
  db: db(), udgaveLag, aux: {}, rootId: 'olav', focusId: 'ida', relAId: 'olav', relBId: 'ida',
  canonicalIdById: {}, mergedFrom: {},
  geo: { points: [] }, loadGeo: async () => ({ points: [] }),
  loadBios: () => Promise.resolve({
    bioBy: {}, komplet: true, hentede: ['olav', 'karl', 'else', 'ida', 'jens', 'per', 'tove', 'tina', 'tor', 'tage'],
  }),
  genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
});
const mockSeed = () => ({
  db: db(), udgaveLag: {}, aux: {}, geo: { points: [] }, rootId: 'olav', focusId: 'ida', relAId: 'olav', relBId: 'ida',
});

const s = () => useStore.getState();
const tomt = () => ({ focusId: null, visning: 'familie' as const, activeLinje: null, anchorId: null, up: [], down: [],
  snapPath: [], snapDepth: 0, senestSet: [], foraeldreValg: {}, sporLinje: 'mand' as const });

// Dit stamtræ i Generationer med fokus på Ida under Karl (far).
function start(valg: Record<string, string> = { ida: 'karl' }, fid = 'ida') {
  const model = byg();
  const snap = buildSnapPath(model, fid, 'olav', 'mand', valg);
  useStore.setState({
    model, rootId: 'olav', status: 'ready', aktivtTrae: 'dit', visning: 'generationer',
    focusId: fid, anchorId: fid, snapPath: snap.path, snapDepth: snap.depth, foraeldreValg: valg, sporLinje: 'mand',
    senestSet: ['olav'], query: 'ida', traeer: { dit: tomt(), slaegt: tomt() },
  });
}

beforeEach(async () => {
  mockLoad.mockReset();
  await AsyncStorage.clear();
  useStore.setState(useStore.getInitialState(), true);
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});
afterEach(() => jest.restoreAllMocks());

describe('vaelgForaelder', () => {
  test('skifter kolonnen og bevarer fokus, søgefelt og senest set', () => {
    start();
    s().vaelgForaelder('ida', 'else');
    expect(s().snapPath).toEqual(['else', 'ida', 'per', 'tove']);
    expect(s().snapDepth).toBe(1);
    expect(s().foraeldreValg).toEqual({ ida: 'else' });
    expect(s().focusId).toBe('ida');
    expect(s().senestSet).toEqual(['olav']);
    expect(s().query).toBe('ida');
  });
  test('et andet barn og en ikke-naboside gør intet', () => {
    start();
    const foer = s();
    s().vaelgForaelder('per', 'else');
    s().vaelgForaelder('ida', 'tove');
    s().vaelgForaelder('ida', 'karl');
    expect(s().snapPath).toBe(foer.snapPath);
    expect(s().foraeldreValg).toBe(foer.foraeldreValg);
  });
  test('udfoerHandling bruger samme overgang og melder om den lykkedes', () => {
    start();
    expect(s().udfoerHandling({ type: 'skift', barn: 'ida', foraelder: 'else' })).toBe(true);
    expect(s().udfoerHandling({ type: 'skift', barn: 'ida', foraelder: 'else' })).toBe(false);
    expect(s().snapPath[s().snapDepth - 1]).toBe('else');
  });
});

describe('valget følger Familie og Generationer', () => {
  test('A under mor → søskende → Familie → Generationer: søskende står under mor', () => {
    start();
    s().vaelgForaelder('ida', 'else');
    s().moveSnapSib(1);
    expect(s().focusId).toBe('jens');
    s().setVisning('familie');
    s().setVisning('generationer');
    expect(s().snapPath[s().snapDepth]).toBe('jens');
    expect(s().snapPath[s().snapDepth - 1]).toBe('else');
  });
  test('fokus ændret i Familie → stien bygges med valget', () => {
    start();
    s().vaelgForaelder('ida', 'else');
    s().setVisning('familie');
    s().setFocus('ida', 'dit', { noter: false });
    s().setVisning('generationer');
    expect(s().snapPath).toEqual(['else', 'ida', 'per', 'tove']);
  });
  test('aktiverTrae frem og tilbage bevarer hvert træs valg', () => {
    start({ ida: 'else' });
    useStore.setState({ traeer: { dit: tomt(), slaegt: { ...tomt(), foraeldreValg: { per: 'ida' } } } });
    s().aktiverTrae('slaegt');
    expect(s().foraeldreValg).toEqual({ per: 'ida' });
    s().aktiverTrae('dit');
    expect(s().foraeldreValg).toEqual({ ida: 'else' });
    expect(s().traeer.slaegt.foraeldreValg).toEqual({ per: 'ida' });
  });
});

describe('eksplicitte indgange nulstiller valgene', () => {
  test('gaaTil tømmer valgene og bygger stien uden dem', () => {
    start({ ida: 'else' });
    s().gaaTil('ida', 'dit');
    expect(s().foraeldreValg).toEqual({});
    expect(s().snapPath[s().snapDepth - 1]).toBe('karl');
  });
  test('identitetsvalg tømmer valgene', async () => {
    start({ ida: 'else' });
    await s().setMe('ida');
    expect(s().foraeldreValg).toEqual({});
  });
  test('setFocus uden nulstilValg bruger træets valg; med tømmer dem, også i det inaktive træ', () => {
    start({ ida: 'else' });
    useStore.setState({ traeer: { dit: tomt(), slaegt: { ...tomt(), foraeldreValg: { ida: 'else' } } } });
    s().setFocus('ida', 'dit');
    expect(s().foraeldreValg).toEqual({ ida: 'else' });
    s().setFocus('ida', 'slaegt', { nulstilValg: true });
    expect(s().traeer.slaegt.foraeldreValg).toEqual({});
    expect(s().foraeldreValg).toEqual({ ida: 'else' });
  });
});

describe('indlæsning', () => {
  test('live starter tomt', async () => {
    useStore.setState({ foraeldreValg: { ida: 'else' }, traeer: { dit: { ...tomt(), foraeldreValg: { ida: 'else' } }, slaegt: tomt() } });
    mockLoad.mockResolvedValueOnce(svar());
    await s().load();
    expect(s().source).toBe('live');
    expect(s().foraeldreValg).toEqual({});
    expect(s().traeer.dit.foraeldreValg).toEqual({});
    expect(s().traeer.slaegt.foraeldreValg).toEqual({});
  });
  test('seed starter tomt', async () => {
    mockLoad.mockRejectedValue(new Error('offline'));
    useStore.setState({ foraeldreValg: { ida: 'else' } });
    await s().load();
    expect(s().source).toBe('seed');
    expect(s().foraeldreValg).toEqual({});
  });
  test('diagnoselinjen tæller børn med visningskant', async () => {
    const log = jest.spyOn(console, 'log').mockImplementation(() => undefined);
    const m = buildModel(db());
    m.indexes.childrenByUnion.olav = { ...(m.indexes.childrenByUnion.olav ?? {}), uo: ['karl', 'ida'] }; // ida vises under Olav
    (globalThis as { __LOG_VISNINGSKANTER__?: boolean }).__LOG_VISNINGSKANTER__ = true;
    mockLoad.mockResolvedValueOnce(svar({ indexes: m.indexes }));
    await s().load();
    delete (globalThis as { __LOG_VISNINGSKANTER__?: boolean }).__LOG_VISNINGSKANTER__;
    const linjer = log.mock.calls.map((c) => String(c[0])).filter((t) => t.includes('visningskant'));
    expect(linjer).toHaveLength(1);
    expect(linjer[0]).toMatch(/\b1\b/);
    expect(taelVisningskanter(byg())).toBe(0);
  });
  test('taelVisningskanter tæller børn, ikke kanter', () => {
    const m = byg();
    m.indexes.childrenByUnion.olav = { uo: ['karl', 'ida'] };
    m.indexes.childrenByUnion.else = { ...(m.indexes.childrenByUnion.else ?? {}), x: ['per'] };
    m.indexes.childrenByUnion.karl = { ...(m.indexes.childrenByUnion.karl ?? {}), y: ['per'] };
    expect(taelVisningskanter(m)).toBe(2); // ida og per, hver kun én gang
  });
});

describe('moveSnapGen og moveSnapSib som før', () => {
  test('moveSnapGen virker uden model', () => {
    useStore.setState({ model: null, snapPath: ['a', 'b', 'c'], snapDepth: 0, focusId: 'a' });
    s().moveSnapGen(2);
    expect(s().snapDepth).toBe(2);
    expect(s().focusId).toBe('c');
    s().moveSnapGen(5);
    expect(s().snapDepth).toBe(2);
  });
  test('moveSnapGen(2) med model; ud over kanten stopper ved kanten', () => {
    start({ ida: 'karl' }, 'olav');
    expect(s().snapDepth).toBe(0);
    s().moveSnapGen(2);
    expect(s().snapDepth).toBe(2);
    expect(s().focusId).toBe('ida');
    s().moveSnapGen(-9);
    expect(s().snapDepth).toBe(0);
    expect(s().focusId).toBe('olav');
  });
  test('moveSnapSib(3, { aktivt: true }) tre pladser væk; ud over kanten stopper ved kanten', () => {
    start({}, 'tove');
    s().moveSnapSib(3, { aktivt: true });
    expect(s().focusId).toBe('tage');
    expect(s().snapPath[s().snapDepth]).toBe('tage');
    s().moveSnapSib(-9);
    expect(s().focusId).toBe('tove');
  });
  test('moveSnapSib ud over kanten er et no-op', () => {
    start({}, 'tove');
    const foer = s().snapPath;
    s().moveSnapSib(-1);
    expect(s().snapPath).toBe(foer);
  });
});
