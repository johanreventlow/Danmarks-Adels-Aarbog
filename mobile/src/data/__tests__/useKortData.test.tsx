import { act, renderHook } from '@testing-library/react-native';
import { buildModel, EMPTY_GEO, KORT_LAG, type GeoPoint } from '@daa/core';
import { useStore } from '../../store/useStore';
import { buildAux } from '../buildAux';
import { stedsnoegle } from '../kort';
import { STANDARD_KORTFILTRE } from '../kortFiltre';
import { useKortData, useValgtSted } from '../useKortData';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('../../lib/auth', () => ({ signOut: async () => undefined }));
jest.mock('../load', () => ({ loadFromSupabase: () => new Promise(() => {}) }));

const punkt: GeoPoint = {
  placeId: '10', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '1',
  estateId: null, unionId: null, year: 2000, stedType: 'by', omtrentlig: false, laantFra: null,
  aar: [], aarUfuldstaendig: false,
};
const model = buildModel({
  persons: [{ id: '1', name: 'Liv Prøvesen', born: 2000, died: null, years: '', title: '', bio: '', privat: false, koen: null }],
  unions: [], parentChild: [],
});
const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] });
const geo = { ...EMPTY_GEO, points: [punkt], byPerson: { '1': [punkt] } };
const gods: GeoPoint = {
  ...punkt, placeId: '11', navn: 'Prøvegård', lat: 56, kind: 'estate', personId: null, estateId: '20', year: null,
};
const geoMedGods = { ...geo, points: [punkt, gods], byEstate: { '20': gods } };

beforeEach(() => useStore.setState(useStore.getInitialState(), true));

test('redaktørens valgte sted og levende person forsvinder ved logud', async () => {
  useStore.setState({
    status: 'ready', source: 'live', geoLoaded: true, model, aux, geo,
    session: { user: { id: 'testredaktoer' } } as ReturnType<typeof useStore.getState>['session'],
    rolle: 'redaktion', modelIdentitet: 'testredaktoer:redaktion',
  });
  const { result } = renderHook(() => {
    const data = useKortData();
    const [valgt, vaelg] = useValgtSted(data.steder);
    return { ...data, valgt, vaelg };
  });
  expect(result.current.steder).toHaveLength(1);
  expect(result.current.steder[0].antal).toBe(1);
  const { noegle } = result.current.steder[0];
  act(() => result.current.vaelg(noegle));
  expect(result.current.valgt).toBe(noegle);
  expect(result.current.indhold(noegle)?.begivenheder[0].navn).toBe('Liv Prøvesen');

  await act(async () => { await useStore.getState().doSignOut(); });
  expect(useStore.getState().geo).toBe(EMPTY_GEO);
  expect(result.current.valgt).toBeNull();
  expect(result.current.steder).toEqual([]);
  expect(result.current.indhold(noegle)).toBeNull();
});

test('fejlet indlæsning giver offline, og »Prøv igen« henter Aarbogen', () => {
  const load = jest.fn().mockResolvedValue(undefined);
  useStore.setState({ status: 'error', source: null, load });
  const { result } = renderHook(useKortData);
  expect(result.current.status).toBe('offline');
  act(() => result.current.genhent());
  expect(load).toHaveBeenCalledTimes(1);
});

test('lokal kopi kan vise steder og deres indhold', () => {
  useStore.setState({ source: 'cache', status: 'ready', friskFejl: true, geoLoaded: true, model, aux, geo });
  const { result } = renderHook(useKortData);
  expect(result.current.status).toBe('klar');
  expect(result.current.steder).toHaveLength(1);
  expect(result.current.indhold(result.current.steder[0].noegle)?.overskrift).toBe('Prøveby');
});

test('kopi uden geo giver fejl efter en fejlet frisk hentning og kan prøve den friske hentning igen', () => {
  const genhentFrisk = jest.fn().mockResolvedValue(undefined);
  const genhentGeo = jest.fn().mockResolvedValue(undefined);
  useStore.setState({ source: 'cache', status: 'ready', model, aux, genhentFrisk, genhentGeo });
  const { result } = renderHook(useKortData);
  expect(result.current.status).toBe('henter');
  act(() => useStore.setState({ friskFejl: true }));
  expect(result.current.status).toBe('fejl');
  act(() => result.current.genhent());
  expect(genhentFrisk).toHaveBeenCalledTimes(1);
  expect(genhentGeo).not.toHaveBeenCalled();
});

test('geo-fejl giver fejl selv om hentningen er afsluttet', () => {
  const genhentGeo = jest.fn().mockResolvedValue(undefined);
  useStore.setState({ source: 'live', geoFejl: true, geoLoaded: true, genhentGeo });
  const { result } = renderHook(useKortData);
  expect(result.current.status).toBe('fejl');
  act(() => result.current.genhent());
  expect(genhentGeo).toHaveBeenCalledTimes(1);
});

test('genbruger stedets indhold uden at beregne koordinatnøgler igen og nulstiller ved nye punkter', () => {
  const andetPunkt = { ...punkt, lat: 56 };
  useStore.setState({ source: 'live', geoLoaded: true, model, aux, geo: { ...geo, points: [punkt, andetPunkt] } });
  const { result } = renderHook(useKortData);
  const { noegle } = result.current.steder[0];
  const beregnKoordinat = jest.spyOn(Number.prototype, 'toFixed');
  let foerste;
  let igen;
  let antalBeregninger;
  try {
    foerste = result.current.indhold(noegle);
    igen = result.current.indhold(noegle);
    antalBeregninger = beregnKoordinat.mock.calls.length;
  } finally {
    beregnKoordinat.mockRestore();
  }
  expect(antalBeregninger).toBe(0);
  expect(foerste?.overskrift).toBe('Prøveby');
  expect(igen).toBe(foerste);

  act(() => useStore.setState({ geo: { ...geo, points: [{ ...punkt, navn: 'Ny Prøveby' }] } }));
  expect(result.current.indhold(noegle)?.overskrift).toBe('Ny Prøveby');
});

test('henter når læsermodellen er klar, og en tom succes giver klar', () => {
  const loadGeo = jest.fn().mockResolvedValue(undefined);
  useStore.setState({ source: 'live', status: 'ready', loadGeo });
  const { result } = renderHook(useKortData);
  expect(loadGeo).toHaveBeenCalledTimes(1);
  expect(result.current.status).toBe('henter');
  act(() => useStore.setState({ geoLoaded: true }));
  expect(result.current.status).toBe('klar');
});

test('lag: kun gods viser kun gods og fjerner personbegivenheder fra stedets indhold', () => {
  const punktVedGods = { ...punkt, lat: gods.lat };
  useStore.setState({
    source: 'live', geoLoaded: true, model, aux,
    geo: { ...geoMedGods, points: [...geoMedGods.points, punktVedGods] },
  });
  const { result } = renderHook(() => useKortData({ filtre: { ...STANDARD_KORTFILTRE, lag: ['gods'] } }));
  expect(result.current.steder.map(({ navn }) => navn)).toEqual(['Prøvegård']);
  expect(result.current.indhold(stedsnoegle(punkt))).toBeNull();
  expect(result.current.indhold(stedsnoegle(gods))?.begivenheder).toEqual([]);
});

test('fokus viser kun personens steder og anvender derefter filtrene', () => {
  const ejetGods = { ...gods, lat: 57, navn: 'Prøveslot', estateId: '21' };
  useStore.setState({
    source: 'live', geoLoaded: true, model,
    aux: { ...aux, ownersByEstate: { '21': [{ personId: '1', period: '', periodeRaw: '', _y: 0 }] } },
    geo: { ...geo, points: [punkt, gods, ejetGods], byEstate: { '20': gods, '21': ejetGods } },
  });
  const { result, rerender } = renderHook(({ besiddelser }: { besiddelser: boolean }) =>
    useKortData({ fokusPerson: '1', filtre: { ...STANDARD_KORTFILTRE, lag: besiddelser ? [...KORT_LAG] : ['foedsel'] } }),
  { initialProps: { besiddelser: true } });
  expect(result.current.fokus).toEqual({ personId: '1', navn: 'Liv Prøvesen' });
  expect(result.current.steder.map(({ navn }) => navn)).toEqual(['Prøveby', 'Prøveslot']);
  expect(result.current.indhold(stedsnoegle(gods))).toBeNull();

  rerender({ besiddelser: false });
  expect(result.current.steder.map(({ navn }) => navn)).toEqual(['Prøveby']);
  expect(result.current.indhold(stedsnoegle(ejetGods))).toBeNull();
});

test('fokus og personens steder forsvinder ved logud', async () => {
  useStore.setState({
    status: 'ready', source: 'live', geoLoaded: true, model, aux, geo,
    session: { user: { id: 'testredaktoer' } } as ReturnType<typeof useStore.getState>['session'],
    rolle: 'redaktion', modelIdentitet: 'testredaktoer:redaktion',
  });
  const { result } = renderHook(() => useKortData({ fokusPerson: '1' }));
  expect(result.current.fokus).toEqual({ personId: '1', navn: 'Liv Prøvesen' });
  expect(result.current.steder).toHaveLength(1);

  await act(async () => { await useStore.getState().doSignOut(); });
  expect(useStore.getState().geo).toBe(EMPTY_GEO);
  expect(result.current.fokus).toBeNull();
  expect(result.current.steder).toEqual([]);
  expect(result.current.indhold(stedsnoegle(punkt))).toBeNull();

  const modelUdenPersonen = buildModel({ persons: [], unions: [], parentChild: [] });
  act(() => useStore.setState({ source: 'live', model: modelUdenPersonen, geo: EMPTY_GEO }));
  expect(result.current.fokus).toBeNull();
  expect(result.current.steder).toEqual([]);
});

test('et valg ryddes når filtret fjerner stedet og vender ikke tilbage med stedet', () => {
  useStore.setState({ source: 'live', geoLoaded: true, model, aux, geo: geoMedGods });
  const { result, rerender } = renderHook(({ filtreret }: { filtreret: boolean }) => {
    const { steder } = useKortData({ filtre: { ...STANDARD_KORTFILTRE, lag: filtreret ? ['gods'] : [...KORT_LAG] } });
    return { steder, valg: useValgtSted(steder) };
  }, { initialProps: { filtreret: false } });
  act(() => result.current.valg[1](result.current.steder[0].noegle));
  expect(result.current.valg[0]).toBe(result.current.steder[0].noegle);
  rerender({ filtreret: true });
  expect(result.current.steder.map(({ navn }) => navn)).toEqual(['Prøvegård']);
  expect(result.current.valg[0]).toBeNull();
  rerender({ filtreret: false });
  expect(result.current.valg[0]).toBeNull();
});

test('kortets steder og periodens etiketter er stabile ved gengivelse med samme år', () => {
  useStore.setState({ source: 'live', geoLoaded: true, model, aux, geo });
  const { result, rerender } = renderHook(() => useKortData({
    filtre: { ...STANDARD_KORTFILTRE, periode: { fra: 1700, til: 1750 } },
  }));
  const steder = result.current.steder;
  expect(steder[0].daempet).toBe(true);
  expect(result.current.indhold(steder[0].noegle)?.begivenheder[0].begivenheder[0].etiket).toBe('uden årstal');
  rerender(undefined);
  expect(result.current.steder).toBe(steder);
});

test('personfokus bevarer den daterede dåb når en dublet uden år står først', () => {
  const udateret = { ...punkt, kind: 'dåb', year: null } as const;
  const dateret = { ...udateret, aar: [{ fra: 1710, til: 1710, omtrentlig: false, relationId: null }] };
  useStore.setState({
    source: 'live', geoLoaded: true, model, aux,
    geo: { ...geo, points: [udateret, dateret], byPerson: { '1': [udateret, dateret] } },
  });
  const { result } = renderHook(() => useKortData({
    fokusPerson: '1', filtre: { ...STANDARD_KORTFILTRE, periode: { fra: 1700, til: 1750 }, visUdenAar: false },
  }));
  expect(result.current.steder).toMatchObject([{ daempet: false }]);
});

test('lagtal er uændret, når lag ændres, og med fokus er tal slået fra', () => {
  useStore.setState({ source: 'live', geoLoaded: true, model, aux, geo: geoMedGods });
  const { result, rerender } = renderHook(({ lag }: { lag: typeof KORT_LAG[number][] }) =>
    useKortData({ filtre: { ...STANDARD_KORTFILTRE, lag } }), { initialProps: { lag: [...KORT_LAG] } });
  const foer = result.current.lagtal;
  expect(foer).toMatchObject({ foedsel: 1, gods: 1 });
  rerender({ lag: ['gods'] });
  expect(result.current.lagtal).toEqual(foer);
  expect(result.current.steder.map(({ navn }) => navn)).toEqual(['Prøvegård']);
});

test('fokus giver steder uden tal', () => {
  useStore.setState({ source: 'live', geoLoaded: true, model, aux, geo });
  const { result } = renderHook(() => useKortData({ fokusPerson: '1' }));
  expect(result.current.steder[0].egenskaber.visTal).toBe(false);
  const { result: alle } = renderHook(() => useKortData());
  expect(alle.current.steder[0].egenskaber.visTal).toBe(true);
});

test('antalUdenAar tæller én udateret person på to grå steder som 1', () => {
  const udateret = { ...punkt, year: null };
  const andetSted = { ...udateret, lat: 56 };
  useStore.setState({
    source: 'live', geoLoaded: true, model, aux, geo: { ...geo, points: [udateret, andetSted], byPerson: { '1': [udateret, andetSted] } },
  });
  const { result } = renderHook(() => useKortData());
  expect(result.current.antalUdenAar({ fra: 1700, til: 1750 })).toBe(1);
});

test('tomMedAlleLag er sand, når perioden alene tømmer kortet, og falsk, når lagene gør det', () => {
  useStore.setState({ source: 'live', geoLoaded: true, model, aux, geo: geoMedGods });
  const periode = { fra: 1700, til: 1750 };
  const { result: perioden } = renderHook(() => useKortData({
    filtre: { ...STANDARD_KORTFILTRE, periode, visUdenAar: false, lag: ['gods'] },
  }));
  // Perioden tømmer kortet (punkterne er uden årstal og skjult), også med alle lag.
  expect(perioden.current.steder).toEqual([]);
  expect(perioden.current.tomMedAlleLag).toBe(true);

  const { result: lagene } = renderHook(() => useKortData({ filtre: { ...STANDARD_KORTFILTRE, lag: ['vielse'] } }));
  expect(lagene.current.steder).toEqual([]);
  expect(lagene.current.tomMedAlleLag).toBe(false);
});
