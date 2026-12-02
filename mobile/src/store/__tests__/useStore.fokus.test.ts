// Stamtræets fokus (plan 2026-11-29-stamtrae-fokus, Task 2): startkæden, »Senest set« og lagringen. Opdigtede personer.
const mockLoad = jest.fn();
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));

import AsyncStorage from '@react-native-async-storage/async-storage';
import { useStore } from '../useStore';

const P = (id: string) => ({ id, name: `Person ${id}`, born: null, died: null, years: '', title: '', bio: '', privat: false });
// 1 → 2 → 3 ; 1 → 4
const svar = (canon: Record<string, string> = {}) => ({
  db: { persons: ['1', '2', '3', '4'].map(P), unions: [{ id: 'u1', p1: '1', p2: null, p2_name: null, year: null }, { id: 'u2', p1: '2', p2: null, p2_name: null, year: null }],
        parentChild: [{ child: '2', parent: '1', union: 'u1' }, { child: '4', parent: '1', union: 'u1' }, { child: '3', parent: '2', union: 'u2' }] },
  aux: {}, rootId: '1', focusId: '4', relAId: '1', relBId: '1',
  canonicalIdById: canon, mergedFrom: {},
  geo: { points: [] }, loadGeo: async () => ({ points: [] }),
  loadBios: () => Promise.resolve({ bioBy: {}, komplet: true }),
  genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
});
const flush = () => new Promise((r) => setTimeout(r, 0));
const s = () => useStore.getState();

beforeEach(async () => {
  mockLoad.mockReset();
  await AsyncStorage.clear();
  useStore.setState({ status: 'idle', source: null, error: null, model: null, meId: null, senestSet: [] });
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});
afterEach(() => jest.restoreAllMocks());

test('gemt stamtræ-fokus: fokus, anker og spor starter på personen', async () => {
  await AsyncStorage.setItem('daa_trae_fokus', '3');
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  expect(s().focusId).toBe('3');
  expect(s().anchorId).toBe('3');
  expect(s().snapPath[s().snapDepth]).toBe('3');
});

test('gemt fokus ukendt i modellen → mig', async () => {
  await AsyncStorage.setItem('daa_trae_fokus', 'skjult');
  await AsyncStorage.setItem('daa_me_id', '2');
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  expect(s().focusId).toBe('2');
});

test('startkædens nødløsning overskriver ikke det gemte fokus (#532)', async () => {
  // Fx en levende person, der er skjult efter log-ud: træet starter på mig, men personen huskes til næste login.
  useStore.setState({ focusId: null }); // ellers arves fokus fra forrige test, og indlæsningen ændrer intet
  await AsyncStorage.setItem('daa_trae_fokus', 'skjult');
  await AsyncStorage.setItem('daa_me_id', '2');
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  await flush();
  expect(s().focusId).toBe('2');
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('skjult');
  // Et aktivt valg bagefter gemmes som før.
  s().setFocus('4');
  await flush();
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('4');
});

test('intet gemt → slægtens stamfader (rootId), ikke gættet', async () => {
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  expect(s().focusId).toBe('1');
});

test('intet gemt, med linjer → den første linjes stamfader (ikke en tilfældig person uden forældre)', async () => {
  mockLoad.mockResolvedValueOnce({ ...svar(), udgaveLag: { lineage: { byPerson: {}, navn: {}, list: [
    { linje: 'slaegt:1:lineage:1:scheme:canonical', count: 1, headId: '2', navn: 'Første linje' },
  ] } } });
  await s().load();
  expect(s().focusId).toBe('2');
  s().pickLinje('x', '3');
  s().clearLinje();
  expect(s().focusId).toBe('2');
});

test('gemt alias-id → kanonisk fokus', async () => {
  await AsyncStorage.setItem('daa_trae_fokus', 'alias3');
  mockLoad.mockResolvedValueOnce(svar({ alias3: '3' }));
  await s().load();
  expect(s().focusId).toBe('3');
});

test('ugyldig JSON i »Senest set« → tom liste', async () => {
  await AsyncStorage.setItem('daa_senest_set', '{');
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  expect(s().senestSet).toEqual([]);
});

describe('efter indlæsning', () => {
  beforeEach(async () => { mockLoad.mockResolvedValueOnce(svar()); await s().load(); });

  test('setFocus noteres i »Senest set« og gemmes', async () => {
    s().setFocus('4');
    await flush();
    expect(s().senestSet[0]).toBe('4');
    expect(JSON.parse((await AsyncStorage.getItem('daa_senest_set')) ?? '[]')).toContain('4');
    expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('4');
  });

  test('stryg i Spor noteres ikke, men stamtræ-fokus gemmes', async () => {
    s().setFocus('1'); // spor: 1 → 2 → 3
    const foer = s().senestSet;
    s().moveSnapGen(1);
    await flush();
    expect(s().focusId).toBe('2');
    expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('2');
    s().moveSnapSib(1);
    expect(s().focusId).toBe('4');
    s().moveSnapSib(-1);
    expect(s().focusId).toBe('2');
    s().moveSnapGen(-1);
    expect(s().focusId).toBe('1');
    expect(s().senestSet).toEqual(foer);
  });

  test('korttryk i Spor (aktivt) noteres', () => {
    s().setFocus('1');
    s().moveSnapGen(1);
    s().moveSnapSib(1, { aktivt: true });
    expect(s().senestSet[0]).toBe('4');
  });

  test('linjechip og »Hele slægten« noteres', () => {
    s().pickLinje('L', '2');
    expect(s().senestSet[0]).toBe('2');
    s().clearLinje();
    expect(s().senestSet[0]).toBe('1');
  });

  test('noterSet ignorerer personer uden for modellen', () => {
    const foer = s().senestSet;
    s().noterSet('skjult');
    expect(s().senestSet).toEqual(foer);
  });
});

test('live → seed gemmer ikke eksempeldataenes fokus', async () => {
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  s().setFocus('3');
  await flush();
  useStore.setState({ status: 'idle' });
  mockLoad.mockRejectedValue(new Error('net nede'));
  await s().load();
  await flush();
  expect(s().source).toBe('seed');
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('3');
});
