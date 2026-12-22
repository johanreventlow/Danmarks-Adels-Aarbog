// load(): ét genforsøg, før appen viser en fejlbesked (prod 25/11: en enkelt 57014 efterlod læseren på
// 5 eksempelpersoner, til appen blev genstartet). Biografierne stemples ind bagefter (loadBios).
const mockLoad = jest.fn();
jest.mock('../../data/load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoad(...a) }));
jest.mock('../../data/lokalKopi/lager', () => ({ laesKopi: () => Promise.resolve(null) }));
jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false, sessionsloesKlient: () => null }));

import { EMPTY_GEO, type Geo, type GeoPoint } from '@daa/core';
import type { LoadedBios } from '../../data/load';
import { useStore } from '../useStore';

const svar = (bios: Promise<LoadedBios> = Promise.resolve({ bioBy: {}, komplet: true, hentede: ['1'] })) => ({
  db: { persons: [{ id: '1', name: 'Live', born: null, died: null, years: '', title: '', bio: '', privat: false }],
        unions: [], parentChild: [] },
  aux: {},
  rootId: '1', focusId: '1', relAId: '1', relBId: '1',
  canonicalIdById: {}, mergedFrom: {},
  geo: { points: [] }, loadGeo: async () => ({ points: [] }),
  loadBios: () => bios,
  genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
});
const flush = () => new Promise((r) => setTimeout(r, 0));
const punkt: GeoPoint = {
  placeId: '10', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '1',
  estateId: null, unionId: null, year: null, stedType: 'by', omtrentlig: false, laantFra: null,
  aar: [], aarUfuldstaendig: false,
};
const geoSvar: Geo = { ...EMPTY_GEO, points: [punkt], byPerson: { '1': [punkt] } };

beforeEach(() => {
  mockLoad.mockReset();
  useStore.setState({ status: 'idle', source: null, error: null, model: null, biosStatus: 'idle' });
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});
afterEach(() => jest.restoreAllMocks());

test('én fejl → prøver igen og lander live', async () => {
  mockLoad.mockRejectedValueOnce({ code: '57014', message: 'canceling statement due to statement timeout' });
  mockLoad.mockResolvedValueOnce(svar());
  await useStore.getState().load();
  expect(mockLoad).toHaveBeenCalledTimes(2);
  expect(useStore.getState().source).toBe('live');
  expect(useStore.getState().model?.persons[0].name).toBe('Live');
});

// Redaktionen ser alt i læseren (decisions 2026-11-13); RLS afgør, om private rækker overhovedet kommer med.
test('læsermodellen beder om private personer, også i genforsøget', async () => {
  mockLoad.mockRejectedValueOnce({ code: '57014', message: 'canceling statement due to statement timeout' });
  mockLoad.mockResolvedValueOnce(svar());
  await useStore.getState().load();
  expect(mockLoad).toHaveBeenCalledTimes(2);
  expect(mockLoad).toHaveBeenNthCalledWith(1, expect.objectContaining({ includePrivat: true }));
  expect(mockLoad).toHaveBeenNthCalledWith(2, expect.objectContaining({ includePrivat: true }));
});

test('to fejl → fejltilstand uden model og med læsbar fejltekst (ikke [object Object])', async () => {
  mockLoad.mockRejectedValue({ code: '57014', message: 'canceling statement due to statement timeout' });
  await useStore.getState().load();
  expect(mockLoad).toHaveBeenCalledTimes(2);
  expect(useStore.getState()).toMatchObject({ status: 'error', source: null, model: null });
  expect(useStore.getState().error).toBe('57014 canceling statement due to statement timeout');
});

test('biografierne stemples ind bagefter; biosStatus følger komplet', async () => {
  let loes!: (v: LoadedBios) => void;
  const bios = new Promise<LoadedBios>((r) => { loes = r; });
  mockLoad.mockResolvedValueOnce(svar(bios));
  await useStore.getState().load();
  expect(useStore.getState().biosStatus).toBe('loading');
  expect(useStore.getState().model?.byId['1'].bio).toBe('');
  loes({ bioBy: { '1': 'En tekst' }, komplet: false, hentede: ['1'] });
  await flush();
  expect(useStore.getState().biosStatus).toBe('delvis');
  expect(useStore.getState().model?.byId['1'].bio).toBe('En tekst');
});

test('bio-fejl → biosStatus fejl, modellen bliver live', async () => {
  mockLoad.mockResolvedValueOnce(svar(Promise.reject(new Error('PUBLIC_BIO_SOURCE_VERSIONS_UNAVAILABLE'))));
  await useStore.getState().load();
  await flush();
  expect(useStore.getState().source).toBe('live');
  expect(useStore.getState().biosStatus).toBe('fejl');
});

test('loadEpoch tælles op ved hver indlæsning med data, men ikke ved fejl eller når biografierne stemples ind', async () => {
  const start = useStore.getState().loadEpoch;
  mockLoad.mockRejectedValue({ code: '57014', message: 'timeout' });
  await useStore.getState().load();
  expect(useStore.getState().status).toBe('error');
  expect(useStore.getState().loadEpoch).toBe(start);
  mockLoad.mockReset();
  let loes!: (v: LoadedBios) => void;
  mockLoad.mockResolvedValueOnce(svar(new Promise((r) => { loes = r; })));
  await useStore.getState().load();
  expect(useStore.getState().loadEpoch).toBe(start + 1);
  loes({ bioBy: { '1': 'Tekst' }, komplet: true, hentede: ['1'] });
  await flush();
  expect(useStore.getState().biosStatus).toBe('komplet');
  expect(useStore.getState().loadEpoch).toBe(start + 1);
});

test('en hængende bio-hentning slipper forsiden efter fristen; lander den senere, stemples den alligevel', async () => {
  jest.useFakeTimers();
  try {
    let loes!: (v: LoadedBios) => void;
    mockLoad.mockResolvedValueOnce(svar(new Promise((r) => { loes = r; })));
    await useStore.getState().load();
    expect(useStore.getState().biosStatus).toBe('loading');
    jest.advanceTimersByTime(45_000);
    expect(useStore.getState().biosStatus).toBe('fejl');
    loes({ bioBy: { '1': 'Sen tekst' }, komplet: true, hentede: ['1'] });
    await Promise.resolve(); await Promise.resolve();
    expect(useStore.getState().model?.byId['1'].bio).toBe('Sen tekst');
    expect(useStore.getState().biosStatus).toBe('komplet');
  } finally {
    jest.useRealTimers();
  }
});

test('geo-fejl kan prøves igen, og dobbelttryk starter kun ét genforsøg', async () => {
  let loes!: (geo: Geo) => void;
  const loadGeo = jest.fn().mockRejectedValueOnce(new Error('geo-timeout'))
    .mockReturnValueOnce(new Promise<Geo>((r) => { loes = r; }));
  mockLoad.mockResolvedValueOnce({ ...svar(), loadGeo });
  await useStore.getState().load();
  await useStore.getState().loadGeo();
  expect(useStore.getState()).toMatchObject({ geoFejl: true, geoLoaded: true, geoLoading: false });

  const genforsog = useStore.getState().genhentGeo();
  expect(useStore.getState()).toMatchObject({ geoFejl: false, geoLoaded: false, geoLoading: true });
  await useStore.getState().genhentGeo();
  expect(loadGeo).toHaveBeenCalledTimes(2);
  loes(geoSvar);
  await genforsog;
  expect(useStore.getState()).toMatchObject({ geo: geoSvar, geoFejl: false, geoLoaded: true, geoLoading: false });
});

test.each([true, false])('en forældet geo-hentning rører ikke den nye generations fejlstatus (gammel fejl: %s)', async (gammelFejl) => {
  let afslut!: () => void;
  const afventer = new Promise<Geo>((resolve, reject) => {
    afslut = () => gammelFejl ? reject(new Error('gammel fejl')) : resolve(geoSvar);
  });
  mockLoad.mockResolvedValueOnce({ ...svar(), loadGeo: () => afventer });
  await useStore.getState().load();
  const gammelHentning = useStore.getState().loadGeo();

  const loadGeo = gammelFejl ? jest.fn().mockResolvedValue(EMPTY_GEO) : jest.fn().mockRejectedValue(new Error('ny fejl'));
  mockLoad.mockResolvedValueOnce({ ...svar(), geo: EMPTY_GEO, loadGeo });
  await useStore.getState().load();
  expect(useStore.getState().geoFejl).toBe(false);
  await useStore.getState().loadGeo();
  expect(useStore.getState().geoFejl).toBe(!gammelFejl);

  afslut();
  await gammelHentning;
  expect(useStore.getState()).toMatchObject({ geo: EMPTY_GEO, geoFejl: !gammelFejl, geoLoaded: true, geoLoading: false });
});
