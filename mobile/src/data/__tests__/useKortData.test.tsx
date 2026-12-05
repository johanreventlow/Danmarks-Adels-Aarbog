import { act, renderHook } from '@testing-library/react-native';
import { buildModel, EMPTY_GEO, type GeoPoint } from '@daa/core';
import { useStore } from '../../store/useStore';
import { buildAux } from '../buildAux';
import { useKortData, useValgtSted } from '../useKortData';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('../../lib/auth', () => ({ signOut: async () => undefined }));
jest.mock('../load', () => ({ loadFromSupabase: () => new Promise(() => {}) }));

const punkt: GeoPoint = {
  placeId: '10', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '1',
  estateId: null, unionId: null, year: 2000, stedType: 'by', omtrentlig: false, laantFra: null,
};
const model = buildModel({
  persons: [{ id: '1', name: 'Liv Prøvesen', born: 2000, died: null, years: '', title: '', bio: '', privat: false, koen: null }],
  unions: [], parentChild: [],
});
const aux = buildAux({ sources: [], relations: [], estates: [], orgs: [], media: [] });
const geo = { ...EMPTY_GEO, points: [punkt], byPerson: { '1': [punkt] } };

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

test('eksempeldata giver offline', () => {
  useStore.setState({ source: 'seed' });
  const { result } = renderHook(useKortData);
  expect(result.current.status).toBe('offline');
});

test('geo-fejl giver fejl selv om hentningen er afsluttet', () => {
  useStore.setState({ source: 'live', geoFejl: true, geoLoaded: true });
  const { result } = renderHook(useKortData);
  expect(result.current.status).toBe('fejl');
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

test('et valg ryddes når filtret fjerner stedet og vender ikke tilbage med stedet', () => {
  useStore.setState({ source: 'live', geoLoaded: true, model, aux, geo });
  const { result, rerender } = renderHook(({ filtreret }: { filtreret: boolean }) => {
    const { steder } = useKortData();
    return { steder, valg: useValgtSted(filtreret ? [] : steder) };
  }, { initialProps: { filtreret: false } });
  act(() => result.current.valg[1](result.current.steder[0].noegle));
  expect(result.current.valg[0]).toBe(result.current.steder[0].noegle);
  rerender({ filtreret: true });
  expect(result.current.valg[0]).toBeNull();
  rerender({ filtreret: false });
  expect(result.current.valg[0]).toBeNull();
});
