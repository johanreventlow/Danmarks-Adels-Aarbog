// Stamtræets fokus (plan 2026-11-29-stamtrae-fokus, Task 2): startkæden, »Senest set« og lagringen. Opdigtede personer.
const mockLoad = jest.fn();
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
jest.mock('../../data/seed', () => ({ get SEED() { return mockSeed(); } }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false, sessionsloesKlient: () => null }));

import AsyncStorage from '@react-native-async-storage/async-storage';
import { selectDitFokus, selectDitTilManglerOffline, useStore } from '../useStore';

const P = (id: string) => ({ id, name: `Person ${id}`, born: null, died: null, years: '', title: '', bio: '', privat: false });
// 1 → 2 → 3 ; 1 → 4
const svar = (canon: Record<string, string> = {}) => ({
  db: { persons: ['1', '2', '3', '4'].map(P), unions: [{ id: 'u1', p1: '1', p2: null, p2_name: null, year: null }, { id: 'u2', p1: '2', p2: null, p2_name: null, year: null }],
        parentChild: [{ child: '2', parent: '1', union: 'u1' }, { child: '4', parent: '1', union: 'u1' }, { child: '3', parent: '2', union: 'u2' }] },
  aux: {}, rootId: '1', focusId: '4', relAId: '1', relBId: '1',
  canonicalIdById: canon, mergedFrom: {},
  geo: { points: [] }, loadGeo: async () => ({ points: [] }),
  loadBios: () => Promise.resolve({ bioBy: {}, komplet: true, hentede: ['1', '2', '3', '4'] }),
  genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
});
const linjeLag = (headId: string) => ({ lineage: { byPerson: {}, navn: {}, list: [
  { linje: 'slaegt:1:lineage:1:scheme:canonical', count: 1, headId, navn: 'Første linje' },
] } });
const mockSeed = () => ({
  db: {
    persons: ['s1', 's2', 's3'].map(P),
    unions: [{ id: 'su', p1: 's1', p2: null, p2_name: null, year: null }],
    parentChild: [{ child: 's2', parent: 's1', union: 'su' }, { child: 's3', parent: 's1', union: 'su' }],
  },
  udgaveLag: linjeLag('s2'),
  aux: {}, geo: { points: [] }, rootId: 's1', focusId: 's3', relAId: 's1', relBId: 's3',
});
const flush = () => new Promise((r) => setTimeout(r, 0));
const s = () => useStore.getState();

beforeEach(async () => {
  mockLoad.mockReset();
  await AsyncStorage.clear();
  useStore.setState(useStore.getInitialState(), true);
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

test('indlæsning starter Dit stamtræ på gemt fokus og slægtens træ på sin stamfader', async () => {
  await AsyncStorage.setItem('daa_trae_fokus', '4');
  await AsyncStorage.setItem('daa_senest_set', '["3"]');
  mockLoad.mockResolvedValueOnce({ ...svar(), udgaveLag: linjeLag('2') });
  await s().load();
  expect(s().aktivtTrae).toBe('dit');
  expect(s()).toMatchObject({ focusId: '4', anchorId: '4', senestSet: ['3'] });
  s().aktiverTrae('slaegt');
  expect(s()).toMatchObject({
    focusId: '2', anchorId: '2', snapPath: ['1', '2', '3'], snapDepth: 1, senestSet: [],
  });
});

test('gemt fokus ukendt i modellen → mig', async () => {
  await AsyncStorage.setItem('daa_trae_fokus', 'skjult');
  await AsyncStorage.setItem('daa_me_id', '2');
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  expect(s().focusId).toBe('2');
});

test('hydrateMe gendanner en gemt forfar og bruger mig for ældre valg uden rolle', async () => {
  await AsyncStorage.setItem('daa_me_id', '2');
  await s().hydrateMe();
  expect(s()).toMatchObject({ meId: '2', meRolle: 'mig' });
  await AsyncStorage.setItem('daa_me_rolle', 'forfar');
  await s().hydrateMe();
  expect(s()).toMatchObject({ meId: '2', meRolle: 'forfar' });
});

test.each([null, 'seed'] as const)('setMe ændrer kun valget i hukommelsen ved source=%s', async (source) => {
  await AsyncStorage.multiSet([['daa_me_id', '2'], ['daa_me_rolle', 'forfar']]);
  await s().hydrateMe();
  useStore.setState({ source });
  await s().setMe('3');
  expect(s()).toMatchObject({ meId: '3', meRolle: 'mig' });
  expect(await AsyncStorage.getItem('daa_me_id')).toBe('2');
  expect(await AsyncStorage.getItem('daa_me_rolle')).toBe('forfar');
  await s().setMe(null);
  expect(s().meId).toBeNull();
  expect(await AsyncStorage.getItem('daa_me_id')).toBe('2');
  expect(await AsyncStorage.getItem('daa_me_rolle')).toBe('forfar');
});

test('valg af forfar fra en anden side ændrer kun Dit stamtræs fokus', async () => {
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  s().aktiverTrae('slaegt');
  s().setFocus('4');
  await s().setMe('3', 'forfar');
  expect(s()).toMatchObject({ meId: '3', meRolle: 'forfar', aktivtTrae: 'slaegt', focusId: '4' });
  expect(selectDitFokus(s())).toBe('3');
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('3');
  await s().setMe(null);
  expect(await AsyncStorage.getItem('daa_me_id')).toBeNull();
  expect(await AsyncStorage.getItem('daa_me_rolle')).toBeNull();
});

test('et eksplicit forfarvalg overskriver et utilgængeligt gemt fokus, selv når træet allerede viser forfaren', async () => {
  await AsyncStorage.setItem('daa_trae_fokus', 'skjult');
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  expect(selectDitFokus(s())).toBe('1');
  await s().setMe('1', 'forfar');
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('1');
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
  mockLoad.mockResolvedValueOnce({ ...svar(), udgaveLag: linjeLag('2') });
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

  test('visning gemmes pr. træ', () => {
    s().setVisning('generationer', 'dit');
    s().aktiverTrae('slaegt');
    // Slægtens stamtræ viser kun Aarbogen (#714).
    expect(s().visning).toBe('slaegtled');
    s().aktiverTrae('dit');
    expect(s().visning).toBe('generationer');
  });

  test('Generationer bygger sporet fra fokus', () => {
    useStore.setState({ focusId: '3', snapPath: [] });
    s().setVisning('generationer');
    expect(s()).toMatchObject({ snapPath: ['1', '2', '3'], snapDepth: 2 });
  });

  test('Senest set noteres ved afgang fra Generationer, ikke ved bevægelser', () => {
    s().setFocus('3', 'dit', { noter: false });
    s().setVisning('generationer');
    s().moveSnapGen(-1);
    expect(s().focusId).toBe('2');
    s().moveSnapGen(1);
    s().moveSnapGen(-1); // Søskendeflokken med 4 ligger under 1.
    s().moveSnapSib(1, { aktivt: true });
    expect(s().focusId).toBe('4');
    expect(s().senestSet).toEqual([]);
    const noterSet = jest.fn(s().noterSet);
    useStore.setState({ noterSet });
    s().setVisning('generationer');
    expect(noterSet).not.toHaveBeenCalled();
    s().setVisning('familie');
    expect(noterSet).toHaveBeenCalledTimes(1);
    expect(s().senestSet).toEqual(['4']);
  });

  test('gaaTil i Slægtled noterer det udgående fokus', () => {
    s().setFocus('2', 'dit', { noter: false });
    s().setVisning('slaegtled');
    s().gaaTil('3');
    expect(s()).toMatchObject({ focusId: '3', visning: 'slaegtled', senestSet: ['2'] });
  });

  test('gaaTil i Familie noterer målet', () => {
    s().gaaTil('3');
    expect(s()).toMatchObject({ focusId: '3', visning: 'familie', senestSet: ['3'] });
  });

  test('setVisning på det inaktive træ rører ikke det aktive', () => {
    s().setFocus('3', 'slaegt', { noter: false });
    s().setVisning('generationer', 'slaegt');
    expect(s()).toMatchObject({ focusId: '1', visning: 'familie', senestSet: [] });
    expect(s().traeer.slaegt).toMatchObject({
      focusId: '3', visning: 'generationer', snapPath: ['1', '2', '3'], snapDepth: 2,
    });
    s().setVisning('slaegtled', 'slaegt');
    expect(s().traeer.slaegt).toMatchObject({ visning: 'slaegtled', anchorId: '3', senestSet: ['3'] });
    expect(s().senestSet).toEqual([]);
  });

  test.each([null, 'ukendt'])('ugyldigt udgående fokus (%s) noteres ikke', (focusId) => {
    useStore.setState({ focusId, visning: 'generationer' });
    const noterSet = jest.fn(s().noterSet);
    useStore.setState({ noterSet });
    s().setVisning('slaegtled');
    expect(noterSet).not.toHaveBeenCalled();
  });

  test('linjehop i Generationer noterer det udgående fokus', () => {
    s().setFocus('4', 'dit', { noter: false });
    s().setVisning('generationer');
    s().pickLinje('L', '2');
    expect(s()).toMatchObject({ focusId: '2', senestSet: ['4'] });
    s().clearLinje();
    expect(s()).toMatchObject({ focusId: '1', senestSet: ['2', '4'] });
  });

  test('pladsskift bevarer hvert træs linje, visning, fokus, kolonner, spor og historik', () => {
    s().pickLinje('Dit L', '2');
    s().setVisning('slaegtled');
    s().selectAncestor(1, '1');
    s().selectDescendant(1, '3');

    s().aktiverTrae('slaegt');
    expect(s()).toMatchObject({
      visning: 'slaegtled', activeLinje: null, focusId: '1', anchorId: '1', up: [], down: [],
      snapPath: ['1', '2', '3'], snapDepth: 0, senestSet: [],
    });
    s().pickLinje('Slægtens L', '1');
    s().setVisning('generationer');
    s().moveSnapGen(1);
    s().moveSnapSib(1, { aktivt: true });

    s().aktiverTrae('dit');
    expect(s()).toMatchObject({
      visning: 'slaegtled', activeLinje: 'Dit L', focusId: '3', anchorId: '2', up: ['1'], down: ['3'],
      snapPath: ['1', '2', '3'], snapDepth: 1, senestSet: ['2'],
    });
    s().setFocus('2');
    s().aktiverTrae('slaegt');
    expect(s()).toMatchObject({
      visning: 'generationer', activeLinje: 'Slægtens L', focusId: '4', anchorId: '1', up: [], down: [],
      snapPath: ['1', '4'], snapDepth: 1, senestSet: ['1'],
    });
    const foer = s();
    s().aktiverTrae('slaegt');
    expect(s()).toBe(foer);
  });

  test('selectDitFokus følger kun Dit stamtræ', () => {
    s().setFocus('2');
    expect(selectDitFokus(s())).toBe('2');
    s().aktiverTrae('slaegt');
    s().setFocus('4');
    expect(selectDitFokus(s())).toBe('2');
    s().aktiverTrae('dit');
    s().setFocus('3');
    s().aktiverTrae('slaegt');
    expect(selectDitFokus(s())).toBe('3');
    expect(s().focusId).toBe('4');
  });

  test('profilvisning noteres i Dit stamtræ, også når slægtens træ er aktivt', async () => {
    s().aktiverTrae('slaegt');
    const slaegtFoer = s().senestSet;
    s().noterSet('4', 'dit');
    await flush();
    expect(s().senestSet).toEqual(slaegtFoer);
    expect(s().traeer.dit.senestSet[0]).toBe('4');
    expect(JSON.parse((await AsyncStorage.getItem('daa_senest_set')) ?? '[]')[0]).toBe('4');
    s().aktiverTrae('dit');
    expect(s().senestSet[0]).toBe('4');
  });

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

  test('korttryk i Generationer noteres ikke', () => {
    s().setFocus('1');
    s().setVisning('generationer');
    s().moveSnapGen(1);
    s().moveSnapSib(1, { aktivt: true });
    expect(s().focusId).toBe('4');
    expect(s().senestSet).toEqual(['1']);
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

test('slægtens valg og pladsskift gemmer ikke fokus, heller ikke ved retur til startkædens valg', async () => {
  await AsyncStorage.setItem('daa_trae_fokus', 'skjult');
  await AsyncStorage.setItem('daa_me_id', '2');
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();

  s().aktiverTrae('slaegt');
  s().setFocus('4');
  await flush();
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('skjult');
  expect(await AsyncStorage.getItem('daa_senest_set')).toBeNull();

  s().aktiverTrae('dit');
  expect(s().focusId).toBe('2');
  await flush();
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('skjult');

  s().setFocus('3');
  await flush();
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('3');
});

test.each([
  ['ukendt mig', 's2'],
  ['s3', 's3'],
])('live → seed med mig=%s starter begge træer og gemmer ikke fokus', async (mig, ditStart) => {
  mockLoad.mockResolvedValueOnce(svar());
  await s().load();
  s().setFocus('3');
  s().aktiverTrae('slaegt');
  s().setFocus('4');
  await flush();
  await AsyncStorage.setItem('daa_me_id', mig);
  useStore.setState({ status: 'idle' });
  mockLoad.mockRejectedValue(new Error('net nede'));
  await s().load();
  await flush();
  expect(s().source).toBe('seed');
  expect(s().aktivtTrae).toBe('dit');
  expect(s()).toMatchObject({ focusId: ditStart, anchorId: ditStart, up: [], down: [] });
  expect(s().snapPath[s().snapDepth]).toBe(ditStart);
  s().aktiverTrae('slaegt');
  expect(s()).toMatchObject({ focusId: 's2', anchorId: 's2', senestSet: [] });
  expect(s().snapPath[s().snapDepth]).toBe('s2');
  s().aktiverTrae('dit');
  s().setFocus('s1');
  expect(await AsyncStorage.getItem('daa_trae_fokus')).toBe('3');
});

test('setDitStart ændrer ikke Dit stamtræs fokus', async () => {
  const basis = svar();
  mockLoad.mockResolvedValueOnce({
    ...basis,
    db: { persons: [P('101'), P('303')], unions: [], parentChild: [] },
    rootId: '101',
    focusId: '101',
  });
  await s().load();
  useStore.setState({ focusId: '101', meId: '101', aktivtTrae: 'dit' });

  s().setDitStart('303');

  expect(s().ditStartId).toBe('303');
  expect(selectDitFokus(s())).toBe('101');
});

describe('Slægtskab i Dit stamtræ', () => {
  test('linkmål overlever eksempeldata og rammer i live-modellen', async () => {
    mockLoad.mockRejectedValueOnce(new Error('offline')).mockRejectedValueOnce(new Error('stadig offline'));
    await s().load();
    expect(s().source).toBe('seed');

    s().aabnDitSammenlignFraLink('alias2');
    expect(s()).toMatchObject({ ditTilId: null, ditTilLink: 'alias2', senestSet: [] });
    expect(selectDitTilManglerOffline(s())).toBe(true);

    mockLoad.mockResolvedValueOnce(svar({ alias2: '2' }));
    await s().load();
    expect(s()).toMatchObject({ source: 'live', ditTilId: '2', ditTilLink: 'alias2' });
    expect(selectDitTilManglerOffline(s())).toBe(false);
  });

  test('seed-indlæsning validerer Til igen og beholder linkmålet', async () => {
    mockLoad.mockResolvedValueOnce(svar({ alias2: '2' }));
    await s().load();
    s().aabnDitSammenlignFraLink('alias2');

    mockLoad.mockRejectedValueOnce(new Error('offline')).mockRejectedValueOnce(new Error('stadig offline'));
    await s().load();
    expect(s()).toMatchObject({ source: 'seed', ditTilId: null, ditTilLink: 'alias2' });
    expect(selectDitTilManglerOffline(s())).toBe(true);
  });

  describe('med live-modellen', () => {
    beforeEach(async () => { mockLoad.mockResolvedValueOnce(svar({ alias2: '2' })); await s().load(); });

    test('linkhandlingen nulstiller Fra og rydder pausen i én opdatering', () => {
      s().setDitStart('3');
      s().setDitTil('4');
      s().setDitSammenlignAaben(true);
      s().pauseDitSammenlign('4', 42);
      const opdatering = jest.fn();
      const afmeld = useStore.subscribe(opdatering);
      try {
        s().aabnDitSammenlignFraLink('alias2');
      } finally {
        afmeld();
      }

      expect(opdatering).toHaveBeenCalledTimes(1);
      expect(s()).toMatchObject({
        ditStartId: null, ditTilId: '2', ditTilLink: 'alias2', ditSammenlignPause: null,
        ditSammenlignAaben: true, ditVistUdefra: false, focusId: '1', senestSet: [],
      });
    });

    test.each(['4', null])('et nyt Til eller Ryd (%s) nulstiller linkmålet', async (til) => {
      s().aabnDitSammenlignFraLink('alias2');
      s().setDitTil(til);

      expect(s()).toMatchObject({ ditTilLink: null, ditTilId: til, senestSet: [] });
      mockLoad.mockResolvedValueOnce(svar({ alias2: '2' }));
      await s().load();
      expect(s()).toMatchObject({ ditTilLink: null, ditTilId: til });
    });

    test('pause og genoptag beholder Fra, Til og vejtrinnets position', () => {
      s().setDitStart('3');
      s().setDitTil('2');
      s().setDitSammenlignAaben(true);
      s().pauseDitSammenlign('1', 42);
      s().genoptagDitSammenlign();
      expect(s()).toMatchObject({
        ditSammenlignAaben: false, ditSammenlignPause: { trinId: '1', scrollY: 42, fase: 'lukker' },
      });

      s().markerDitSammenlignProfil();
      s().genoptagDitSammenlign();
      expect(s()).toMatchObject({
        ditStartId: '3', ditTilId: '2', ditSammenlignAaben: true, senestSet: [],
        ditSammenlignPause: { trinId: '1', scrollY: 42, fase: 'profil' },
      });
    });

    test('ryd pause holder sammenligningen lukket og bevarer Fra og Til', () => {
      s().aabnDitSammenlignFraLink('alias2');
      s().setDitStart('3');
      s().pauseDitSammenlign('1', 42);
      s().markerDitSammenlignProfil();
      s().rydDitSammenlignPause();
      s().markerDitSammenlignProfil();
      s().genoptagDitSammenlign();

      expect(s()).toMatchObject({
        ditStartId: '3', ditTilId: '2', ditTilLink: 'alias2', ditSammenlignAaben: false, ditSammenlignPause: null,
      });
    });

    test('fjernet identitet rydder pausen og linkmålet, også efter ny indlæsning', async () => {
      await s().setMe('3');
      s().aabnDitSammenlignFraLink('alias2');
      s().pauseDitSammenlign('1', 42);
      s().markerDitSammenlignProfil();

      await s().setMe(null);
      const ryddet = { ditTilId: null, ditTilLink: null, ditSammenlignPause: null, ditSammenlignAaben: false };
      expect(s()).toMatchObject(ryddet);
      mockLoad.mockResolvedValueOnce(svar({ alias2: '2' }));
      await s().load();
      expect(s()).toMatchObject(ryddet);
    });

    test.each(['familie', 'generationer', 'slaegtled'] as const)(
      'visTilITraeet centrerer ved samme kanoniske fokus og noterer én gang fra %s', (visning) => {
        s().setFocus('2', 'dit', { noter: false });
        s().setVisning(visning, 'dit');
        const noterSet = jest.fn(s().noterSet);
        useStore.setState({ noterSet });
        s().aabnDitSammenlignFraLink('alias2');
        s().pauseDitSammenlign('1', 42);
        s().markerDitSammenlignProfil();
        s().genoptagDitSammenlign();
        const taeller = s().ditCentrerTaeller;

        s().visTilITraeet('alias2');

        expect(s()).toMatchObject({
          visning: 'familie', focusId: '2', ditCentrerTaeller: taeller + 1, ditTilId: '2',
          ditSammenlignAaben: false, ditSammenlignPause: null, ditVistUdefra: true, senestSet: ['2'],
        });
        expect(noterSet.mock.calls).toEqual([['2', 'dit']]);
      },
    );

    test.each(['familie', 'generationer', 'slaegtled'] as const)(
      'visTilITraeet med andet fokus noterer begge fra %s, Til øverst', (visning) => {
        s().setFocus('3', 'dit', { noter: false });
        s().setVisning(visning, 'dit');
        const noterSet = jest.fn(s().noterSet);
        useStore.setState({ noterSet });

        s().visTilITraeet('2');

        expect(s()).toMatchObject({ visning: 'familie', focusId: '2', senestSet: ['2', '3'] });
        expect(noterSet.mock.calls).toEqual([['3', 'dit'], ['2', 'dit']]);
      },
    );
  });
});


test.each(['2', null])('et valg i eksempeltræet overlever ikke tilbagevenden til live med gemt id %s', async (gemtId) => {
  if (gemtId) await AsyncStorage.multiSet([['daa_me_id', gemtId], ['daa_me_rolle', 'forfar']]);
  await s().hydrateMe();
  mockLoad.mockRejectedValueOnce(new Error('offline')).mockRejectedValueOnce(new Error('stadig offline'));
  await s().load();
  expect(s().source).toBe('seed');
  await s().setMe('s3', 'mig');
  s().setFocus('s1', 'dit');
  s().gaaHjem('dit');
  expect(s()).toMatchObject({ focusId: 's3', meId: 's3', meRolle: 'mig' });

  const livePar: [string | null, string][] = [];
  const afmeld = useStore.subscribe((state) => {
    if (state.source === 'live' && state.status === 'ready') livePar.push([state.meId, state.meRolle]);
  });
  try {
    mockLoad.mockResolvedValueOnce(svar());
    await s().load();
  } finally {
    afmeld();
  }

  expect(s()).toMatchObject({
    source: 'live', meId: gemtId, meRolle: gemtId ? 'forfar' : 'mig', focusId: gemtId ?? '1',
  });
  expect(livePar.length).toBeGreaterThan(0);
  expect(livePar.every(([id, rolle]) => id === gemtId && rolle === (gemtId ? 'forfar' : 'mig'))).toBe(true);
  expect(await AsyncStorage.getItem('daa_me_id')).toBe(gemtId);
  expect(await AsyncStorage.getItem('daa_me_rolle')).toBe(gemtId ? 'forfar' : null);
});
