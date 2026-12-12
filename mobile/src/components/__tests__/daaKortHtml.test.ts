import { Colors } from '../../theme/tokens';
import type { KortSted } from '../../data/kort';
import { geoMapHtml, KORT_ORIGIN, traeRegistreringJs } from '../geoMapHtml';
import { daaKortHtml } from '../kort/daaKortHtml';
import { DANMARK_BBOX, KLYNGE_LOFT_ZOOM } from '../kort/daaKortProtokol';

type Feature = { geometry: { type: string; coordinates: number[] }; properties: Record<string, unknown> };
type Lag = { id: string; type: string; layout?: Record<string, unknown>; paint?: Record<string, unknown> };
type Kald = (...args: never[]) => unknown;

const gods: KortSted = {
  noegle: 'a', lat: 55.5, lon: 10.5, navn: 'Prøveborg', slags: 'gods', antal: 3, omtrentlig: 'nogle', daempet: false,
  personer: 0, godser: 0, egenskaber: {} as KortSted['egenskaber'],
};
const sted: KortSted = {
  noegle: 'b', lat: 55.6, lon: 10.6, navn: 'Prøveby', slags: 'sted', antal: 1, omtrentlig: 'alle', daempet: false,
  personer: 0, godser: 0, egenskaber: {} as KortSted['egenskaber'],
};
const punkt = (noegle: string, coordinates: number[]): Feature => ({
  geometry: { type: 'Point', coordinates }, properties: { noegle },
});
const klynge: Feature = {
  geometry: { type: 'Point', coordinates: [10.5, 55.5] }, properties: { cluster_id: 7, point_count: 2 },
};

function koerHtml() {
  const script = daaKortHtml('k').match(/<script>([\s\S]*?)<\/script>/)![1];
  const handlers: Record<string, Kald> = {};
  const vindueslyttere: Record<string, Kald> = {};
  const dokumentlyttere: Record<string, Kald> = {};
  const stederKilde = {
    setData: jest.fn(), getClusterExpansionZoom: jest.fn(),
    getClusterLeaves: jest.fn().mockResolvedValue([punkt('a', [10.5, 55.5]), punkt('b', [10.6, 55.6])]),
  };
  const daempetKilde = { setData: jest.fn() };
  const placeringKilde = { setData: jest.fn() };
  const map = {
    on: (evt: string, handler: Kald) => { handlers[evt] = handler; },
    addSource: jest.fn(),
    addLayer: jest.fn<void, [Lag]>(),
    getSource: (id: string) => id === 'steder' ? stederKilde : id === 'steder-daempede' ? daempetKilde : placeringKilde,
    isSourceLoaded: jest.fn().mockReturnValue(true),
    getBounds: () => ({ toArray: () => [[8, 54], [15, 58]] }),
    getCenter: jest.fn().mockReturnValue({ lng: 11, lat: 56 }),
    getZoom: () => 6,
    getCanvas: () => ({ clientHeight: 700 }),
    getPadding: jest.fn().mockReturnValue({ bottom: 0 }),
    isMoving: jest.fn().mockReturnValue(false),
    project: () => ({ x: 50, y: 80 }),
    queryRenderedFeatures: jest.fn().mockReturnValue([]),
    setPaintProperty: jest.fn(),
    setFilter: jest.fn(),
    fitBounds: jest.fn(),
    flyTo: jest.fn(),
    easeTo: jest.fn(),
    jumpTo: jest.fn(),
  };
  const opret = jest.fn().mockReturnValue(map);
  const postMessage = jest.fn();
  const vindue = {
    ReactNativeWebView: { postMessage },
    addEventListener: (evt: string, handler: Kald) => { vindueslyttere[evt] = handler; },
  };
  const dokument = {
    addEventListener: (evt: string, handler: Kald) => { dokumentlyttere[evt] = handler; },
  };
  new Function('maplibregl', 'window', 'document', script)({
    Map: opret, MercatorCoordinate: { fromLngLat: ([lon, lat]: number[]) => ({ x: lon / 360, y: lat / 360 }) },
  }, vindue, dokument);
  return {
    map, opret, postMessage, stederKilde, placeringKilde, daempetKilde,
    load: () => handlers.load(),
    flyt: (e: object = {}) => (handlers.moveend as (e: object) => unknown)(e),
    traek: (e: object) => (handlers.move as ((e: object) => unknown) | undefined)?.(e),
    tryk: () => (handlers.click as (e: object) => unknown)({ point: { x: 50, y: 80 } }),
    modtag: (besked: object, platform: 'ios' | 'android' = 'ios') => {
      const lyttere = platform === 'ios' ? vindueslyttere : dokumentlyttere;
      return (lyttere.message as (e: object) => unknown)({ data: JSON.stringify(besked) });
    },
    beskeder: () => postMessage.mock.calls.map(([data]) => JSON.parse(data)),
  };
}

beforeEach(() => { jest.useFakeTimers(); });
afterEach(() => { jest.useRealTimers(); });

it('deler MapLibre med SRI, glyph-origin og træregistrering med GeoMap', () => {
  const html = daaKortHtml('k');
  const sri = geoMapHtml([], 'mini', 'k').match(/<(?:script src|link href)[^>]+integrity=[^>]+>/g);
  expect(sri).toHaveLength(2);
  for (const tag of sri!) expect(html).toContain(tag);
  expect(html).toContain(traeRegistreringJs());
  expect(html).toContain(KORT_ORIGIN + '/kortfiler/glyphs-v1/{fontstack}/{range}.pbf');
  expect(html).toContain('api.protomaps.com/tiles/v4.json?key=k');
  expect(daaKortHtml('k</script><script>eksempel')).not.toContain('</script><script>eksempel');
});

it('starter i Danmark med tomme steder og kvitterer først efter load', () => {
  const h = koerHtml();
  expect(DANMARK_BBOX).toEqual([8, 54.5, 15.2, 57.8]);
  expect(h.opret).toHaveBeenCalledWith(expect.objectContaining({ bounds: [8, 54.5, 15.2, 57.8] }));
  expect(h.beskeder()).toEqual([]);
  h.load();
  expect(h.map.addSource).toHaveBeenCalledWith('steder', expect.objectContaining({
    data: { type: 'FeatureCollection', features: [] }, cluster: true, clusterMaxZoom: 14,
  }));
  expect(h.beskeder()[0]).toEqual({ t: 'klar' });
  expect(h.map.fitBounds).not.toHaveBeenCalled();
});

it('erstatter GeoJSON på begge platforme og ignorerer lavere versioner', () => {
  const h = koerHtml();
  h.load();
  h.modtag({ t: 'steder', v: 1, steder: [gods, sted] });
  h.modtag({ t: 'steder', v: 3, steder: [] }, 'android');
  h.modtag({ t: 'steder', v: 2, steder: [gods] });

  expect(h.stederKilde.setData).toHaveBeenCalledTimes(2);
  expect(h.stederKilde.setData).toHaveBeenNthCalledWith(1, {
    type: 'FeatureCollection', features: [
      { type: 'Feature', geometry: { type: 'Point', coordinates: [10.5, 55.5] }, properties: expect.objectContaining(gods) },
      { type: 'Feature', geometry: { type: 'Point', coordinates: [10.6, 55.6] }, properties: expect.objectContaining(sted) },
    ],
  });
  expect(h.stederKilde.setData).toHaveBeenLastCalledWith({ type: 'FeatureCollection', features: [] });
  expect(h.map.fitBounds).not.toHaveBeenCalled();
});

it('tegner gods og sted i hver sin farve, kun helt omtrentlige som ring og antal og navn særskilt', () => {
  const h = koerHtml();
  h.load();
  const lag = Object.fromEntries(h.map.addLayer.mock.calls.map(([l]) => [l.id, l]));
  const farve = ['case', ['==', ['get', 'slags'], 'gods'], Colors.bordeaux, Colors.ink];
  expect(lag.sted.paint?.['circle-color']).toEqual(['case', ['==', ['get', 'omtrentlig'], 'alle'], 'transparent', farve]);
  expect(lag.sted.paint?.['circle-stroke-color']).toEqual(farve);
  expect(lag.klynge.paint?.['circle-color']).toBe(Colors.bordeaux);
  expect(lag.klyngetal.layout?.['text-field']).toBe('{point_count_abbreviated}');
  expect(lag.stedantal.layout).toMatchObject({ 'text-field': '{antal}', 'text-anchor': 'left', 'text-size': 11 });
  expect(lag.stednavn).toMatchObject({ type: 'symbol', layout: { 'text-field': '{navn}' } });

  h.modtag({ t: 'valgt', noegle: 'a' });
  expect(h.map.setPaintProperty).toHaveBeenCalledWith('sted', 'circle-radius', [
    'case', ['==', ['get', 'noegle'], 'a'], 9.1, 7,
  ]);
  expect(h.map.setFilter).toHaveBeenCalledWith('stednavn', ['==', ['get', 'noegle'], 'a']);
});

it('tegner egen placering i guld og blæk øverst, så den ikke ligner et sted', () => {
  const h = koerHtml();
  h.load();
  const ider = h.map.addLayer.mock.calls.map(([l]) => l.id);
  expect(ider.slice(-2)).toEqual(['egen-placering-glorie', 'egen-placering']);
  const lag = Object.fromEntries(h.map.addLayer.mock.calls.map(([l]) => [l.id, l]));
  expect(lag['egen-placering'].paint).toMatchObject({
    'circle-color': Colors.ink, 'circle-stroke-color': Colors.gold, 'circle-stroke-width': 3,
  });
  expect(lag['egen-placering-glorie'].paint).toMatchObject({ 'circle-color': Colors.gold });
  expect(lag.noejagtighed.paint).toMatchObject({ 'fill-color': Colors.gold });
  for (const id of ['egen-placering', 'egen-placering-glorie', 'noejagtighed']) {
    expect(JSON.stringify(lag[id].paint)).not.toContain(Colors.bordeaux);
  }
});

it('rammer et sted i 44 px-feltet omkring fingeren', async () => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockReturnValue([punkt('a', [10.5, 55.5])]);
  await h.tryk();
  expect(h.map.queryRenderedFeatures).toHaveBeenCalledWith([[28, 58], [72, 102]], expect.anything());
  expect(h.beskeder().at(-1)).toEqual({ t: 'stedTryk', noegle: 'a' });
});

it.each([14, 15, 16])('behandler klyngens udfoldning ved zoom %s', async (zoom) => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockReturnValue([klynge]);
  h.stederKilde.getClusterExpansionZoom.mockResolvedValue(zoom);
  await h.tryk();

  expect(KLYNGE_LOFT_ZOOM).toBe(15);
  if (zoom <= 15) {
    expect(h.map.easeTo).toHaveBeenCalledWith({ center: [10.5, 55.5], zoom, duration: expect.any(Number) });
    expect(h.map.easeTo.mock.calls[0][0].duration).toBeLessThanOrEqual(800);
    expect(h.beskeder().some((b) => b.t === 'klyngeTryk')).toBe(false);
  } else {
    expect(h.stederKilde.getClusterLeaves).toHaveBeenCalledWith(7, 2, 0);
    expect(h.beskeder().at(-1)).toEqual({ t: 'klyngeTryk', noegler: ['a', 'b'] });
    expect(h.map.easeTo).not.toHaveBeenCalled();
  }
});

it('sender klyngens nøgler hvis bladene stadig overlapper ved det sidste klyngeniveau', async () => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockReturnValue([klynge]);
  h.stederKilde.getClusterExpansionZoom.mockResolvedValue(15);
  h.stederKilde.getClusterLeaves.mockResolvedValue([punkt('a', [10.5, 55.5]), punkt('b', [10.5001, 55.5])]);
  await h.tryk();
  expect(h.beskeder().at(-1)).toEqual({ t: 'klyngeTryk', noegler: ['a', 'b'] });
  expect(h.map.easeTo).not.toHaveBeenCalled();
});

it('ignorerer et klyngesvar fra før et nyt sæt steder', async () => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockReturnValue([klynge]);
  h.stederKilde.getClusterExpansionZoom.mockResolvedValue(16);
  const tryk = h.tryk();
  h.modtag({ t: 'steder', v: 1, steder: [] });
  await tryk;
  expect(h.beskeder().some((b) => b.t === 'klyngeTryk')).toBe(false);
  expect(h.map.easeTo).not.toHaveBeenCalled();
});

it('melder første brugerbevægelse straks og neddrosler efterfølgende udsnit til 250 ms', () => {
  const h = koerHtml();
  h.load();
  h.flyt();
  h.map.getCenter.mockReturnValue({ lng: 12, lat: 56 });
  h.flyt();
  jest.advanceTimersByTime(249);
  const udsnit = { t: 'udsnit', bbox: [8, 54, 15, 58], center: [11, 56], zoom: 6, bruger: false };
  expect(h.beskeder().filter((b) => b.t === 'udsnit')).toEqual([udsnit]);
  jest.advanceTimersByTime(1);
  expect(h.beskeder().filter((b) => b.t === 'udsnit')).toEqual([udsnit, { ...udsnit, center: [12, 56] }]);
  h.traek({ originalEvent: {} });
  expect(h.beskeder().at(-1)).toMatchObject({ t: 'udsnit', bruger: true });
  h.traek({ originalEvent: {} });
  expect(h.beskeder()).toHaveLength(4);
  h.flyt({ originalEvent: {} });
  jest.advanceTimersByTime(250);
  expect(h.beskeder().at(-1)).toMatchObject({ t: 'udsnit', bruger: true });
});

it('animerer padding roligt og bruger seneste værdi efter en igangværende bevægelse', () => {
  const h = koerHtml();
  h.load();
  h.modtag({ t: 'padding', bund: 100 });
  expect(h.map.easeTo).toHaveBeenLastCalledWith({ padding: { bottom: 100 }, duration: 200 });
  h.map.isMoving.mockReturnValue(true);
  h.modtag({ t: 'padding', bund: 160 });
  h.modtag({ t: 'padding', bund: 200 });
  expect(h.map.easeTo).toHaveBeenCalledTimes(1);
  expect(h.map.jumpTo).not.toHaveBeenCalled();

  h.map.isMoving.mockReturnValue(false);
  h.flyt();
  jest.advanceTimersByTime(0);
  expect(h.map.easeTo).toHaveBeenCalledTimes(2);
  expect(h.map.easeTo).toHaveBeenLastCalledWith({ padding: { bottom: 200 }, duration: 200 });

  // En flyvning kan afbryde også selve padding-animationen.
  h.map.getPadding.mockReturnValue({ bottom: 150 });
  h.modtag({ t: 'flyvTil', lon: 11, lat: 55 });
  h.flyt();
  jest.advanceTimersByTime(0);
  expect(h.map.easeTo).toHaveBeenCalledTimes(3);
  expect(h.map.easeTo).toHaveBeenLastCalledWith({ padding: { bottom: 200 }, duration: 200 });
  h.map.getPadding.mockReturnValue({ bottom: 200 });
  h.flyt();
  jest.advanceTimersByTime(0);
  expect(h.map.easeTo).toHaveBeenCalledTimes(3);
});

it('anvender faste overgange på kamerakommandoer og gendanner kameraet direkte', () => {
  const h = koerHtml();
  h.load();
  h.modtag({ t: 'padding', bund: 160 });
  h.modtag({ t: 'gendan', center: [11, 56], zoom: 8 });
  h.modtag({ t: 'flyvTil', lon: 11, lat: 56, zoom: 11 });
  h.modtag({ t: 'visUdsnit', bbox: [8, 54.5, 15.2, 57.8] });
  expect(h.map.jumpTo).toHaveBeenCalledWith({ center: [11, 56], zoom: 8, padding: { bottom: 160 } });
  expect(h.map.flyTo).toHaveBeenCalledWith({ center: [11, 56], zoom: 11, duration: expect.any(Number) });
  expect(h.map.fitBounds).toHaveBeenCalledWith([8, 54.5, 15.2, 57.8], expect.objectContaining({ duration: expect.any(Number) }));
  for (const opts of [h.map.flyTo.mock.calls[0][0], h.map.fitBounds.mock.calls[0][1]]) {
    expect(opts.duration).toBeLessThanOrEqual(800);
  }
});

it('opdaterer og rydder egen placering med nøjagtighed som et areal', () => {
  const h = koerHtml();
  h.load();
  h.modtag({ t: 'placering', her: { lat: 55.5, lon: 10.5, noejagtighedM: 120 } });
  expect(h.placeringKilde.setData).toHaveBeenLastCalledWith({
    type: 'FeatureCollection', features: [
      expect.objectContaining({ geometry: { type: 'Point', coordinates: [10.5, 55.5] } }),
      expect.objectContaining({ geometry: { type: 'Polygon', coordinates: [expect.any(Array)] } }),
    ],
  });
  h.modtag({ t: 'placering', her: null });
  expect(h.placeringKilde.setData).toHaveBeenLastCalledWith({ type: 'FeatureCollection', features: [] });
});

it('tegner dæmpede steder i en uklynget kilde under klynger og steder', () => {
  const h = koerHtml();
  h.load();
  expect(h.map.addSource).toHaveBeenCalledWith('steder-daempede', {
    type: 'geojson', data: { type: 'FeatureCollection', features: [] }, cluster: false,
  });
  const lag = h.map.addLayer.mock.calls.map(([l]) => l);
  const daempet = lag.findIndex(({ id }) => id === 'sted-daempet');
  expect(daempet).toBeGreaterThanOrEqual(0);
  expect(daempet).toBeLessThan(lag.findIndex(({ id }) => id === 'klynge'));
  expect(daempet).toBeLessThan(lag.findIndex(({ id }) => id === 'sted'));
  expect(lag.at(-1)?.id).toBe('egen-placering');
  expect(lag[daempet].paint).toMatchObject({ 'circle-opacity': 0.45, 'circle-stroke-color': Colors.inkMuted });

  h.modtag({ t: 'steder', v: 2, steder: [gods, { ...sted, daempet: true }] });
  h.modtag({ t: 'steder', v: 1, steder: [] });
  expect(h.stederKilde.setData).toHaveBeenCalledTimes(1);
  expect(h.stederKilde.setData.mock.calls[0][0].features.map((f: Feature) => f.properties.noegle)).toEqual(['a']);
  expect(h.daempetKilde.setData).toHaveBeenCalledTimes(1);
  expect(h.daempetKilde.setData.mock.calls[0][0].features.map((f: Feature) => f.properties.noegle)).toEqual(['b']);

  h.modtag({ t: 'steder', v: 3, steder: [gods, sted] });
  expect(h.daempetKilde.setData).toHaveBeenLastCalledWith({ type: 'FeatureCollection', features: [] });
});

it('et synligt sted vinder trykket over et nærmere dæmpet sted under det', async () => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockImplementation(() => [
    { ...punkt('daempet', [10.5, 55.5]), layer: { id: 'sted-daempet' } },
    { ...punkt('synligt', [10.6, 55.6]), layer: { id: 'sted' } },
  ]);
  await h.tryk();
  expect(h.beskeder().at(-1)).toEqual({ t: 'stedTryk', noegle: 'synligt' });
});

it('sender almindeligt stedTryk fra laget med dæmpede steder', async () => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockImplementation((_felt, { layers }) =>
    layers.includes('sted-daempet') ? [punkt('b', [10.6, 55.6])] : []);
  await h.tryk();
  expect(h.beskeder().at(-1)).toEqual({ t: 'stedTryk', noegle: 'b' });
  expect(h.stederKilde.getClusterExpansionZoom).not.toHaveBeenCalled();
});
