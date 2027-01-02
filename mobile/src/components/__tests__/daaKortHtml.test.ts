import { kortStedEgenskaber, type KortLag } from '@daa/core';
import { validateStyleMin } from '@maplibre/maplibre-gl-style-spec';
import { KLYNGE_MAX_ZOOM } from '@daa/map-style';
import { Colors } from '../../theme/tokens';
import type { KortSted } from '../../data/kort';
import { geoMapHtml, KORT_FORKLARING, KORT_FORKLARING_SKYGGE, KORT_ORIGIN, seglRegistreringJs, traeRegistreringJs } from '../geoMapHtml';
import { daaKortHtml } from '../kort/daaKortHtml';
import { DANMARK_BBOX, KLYNGE_LOFT_ZOOM } from '../kort/daaKortProtokol';

type Feature = { geometry: { type: string; coordinates: number[] }; properties: Record<string, unknown> };
type Lag = { id: string; type: string; layout?: Record<string, unknown>; paint?: Record<string, unknown> };
type Kald = (...args: never[]) => unknown;

// Konsistent sted: egenskaberne kommer fra kernen ligesom i appen.
function lavSted(
  noegle: string, lat: number, lon: number, navn: string, lag: KortLag[], antal: number,
  omtrentlig: KortSted['omtrentlig'], daempet = false,
): KortSted {
  const samlet = { noegle, lat, lon, navn, ogsaa: [], lag, antal, antalPr: { personer: antal, vielser: 0, godser: 0 }, omtrentlig, punkter: [], originaler: [] };
  return {
    noegle, lat, lon, navn, slags: lag.includes('gods') ? 'gods' : 'sted', antal, personer: antal, vielser: 0, godser: 0,
    daempet, omtrentlig, egenskaber: kortStedEgenskaber(samlet, daempet, true),
  };
}
const gods = lavSted('a', 55.5, 10.5, 'Prøveborg', ['gods', 'foedsel'], 3, 'nogle');
const sted = lavSted('b', 55.6, 10.6, 'Prøveby', ['vielse'], 1, 'alle');
const tilBesked = (steder: KortSted[], v: number, ekstra: object = {}) => ({
  t: 'steder', v, visTal: true, forklaring: false,
  steder: steder.map(({ egenskaber, lat, lon }) => ({ ...egenskaber, lat, lon })), ...ekstra,
});
const egenskaberMed = (s: KortSted) => ({ ...s.egenskaber, lat: s.lat, lon: s.lon });
const punkt = (noegle: string, coordinates: number[]): Feature => ({
  geometry: { type: 'Point', coordinates }, properties: { noegle },
});
const klynge: Feature = {
  geometry: { type: 'Point', coordinates: [10.5, 55.5] }, properties: { cluster_id: 7, point_count: 2 },
};

function koerHtml() {
  const script = daaKortHtml('k').match(/<script>([\s\S]*?)<\/script>/)![1];
  const handlers: Record<string, Kald[]> = {};
  const forklaring = { style: {} as Record<string, string> };
  const vindueslyttere: Record<string, Kald> = {};
  const dokumentlyttere: Record<string, Kald> = {};
  const stederKilde = {
    setData: jest.fn(), getClusterExpansionZoom: jest.fn(),
    getClusterLeaves: jest.fn().mockResolvedValue([punkt('a', [10.5, 55.5]), punkt('b', [10.6, 55.6])]),
  };
  const daempetKilde = { setData: jest.fn() };
  const billeder = new Set<string>();
  const placeringKilde = { setData: jest.fn() };
  const skyggeKilde = { setData: jest.fn() };
  const landsdelsKilde = { setData: jest.fn() };
  const mellemKilde = { setData: jest.fn(), getClusterExpansionZoom: jest.fn() };
  const map = {
    on: (evt: string, handler: Kald) => { (handlers[evt] ??= []).push(handler); },
    hasImage: jest.fn((id: string) => billeder.has(id)),
    addImage: jest.fn((id: string) => { billeder.add(id); }),
    setLayoutProperty: jest.fn(),
    getLayer: jest.fn().mockReturnValue({}),
    addSource: jest.fn(),
    addLayer: jest.fn<void, [Lag]>(),
    getSource: (id: string) => id === 'kort-steder' ? stederKilde : id === 'kort-graa' ? daempetKilde : id === 'kort-skygger' ? skyggeKilde
      : id === 'kort-landsdele' ? landsdelsKilde : id === 'kort-mellem' ? mellemKilde : placeringKilde,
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
    setLayerZoomRange: jest.fn(),
    cameraForBounds: jest.fn().mockReturnValue({ center: [10.4, 55.3], zoom: 6 }),
    setPadding: jest.fn(),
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
    getElementById: (id: string) => id === 'forklaring' ? forklaring : null,
    addEventListener: (evt: string, handler: Kald) => { dokumentlyttere[evt] = handler; },
  };
  // Image kalder kun onload, når testen beder om det: kortet må ikke vente på billederne for at melde klar.
  const indlaest: Billede[] = [];
  class Billede { onload?: () => void; onerror?: () => void; src = ''; constructor() { indlaest.push(this); } }
  new Function('maplibregl', 'window', 'document', 'Image', script)({
    Map: opret, MercatorCoordinate: { fromLngLat: ([lon, lat]: number[]) => ({ x: lon / 360, y: lat / 360 }) },
  }, vindue, dokument, Billede);
  const kald = (evt: string, ...args: object[]) => {
    for (const handler of handlers[evt] ?? []) (handler as (...a: object[]) => unknown)(...args);
  };
  return {
    map, opret, postMessage, stederKilde, placeringKilde, daempetKilde, skyggeKilde, landsdelsKilde, mellemKilde, forklaring, indlaest,
    load: () => kald('load'),
    manglerBillede: (id: string) => kald('styleimagemissing', { id }),
    flyt: (e: object = {}) => kald('moveend', e),
    traek: (e: object) => kald('move', e),
    tryk: () => (handlers.click[0] as (e: object) => unknown)({ point: { x: 50, y: 80 } }),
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
  expect(html).toContain(seglRegistreringJs());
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
  expect(h.map.addSource).toHaveBeenCalledWith('kort-steder', expect.objectContaining({
    data: { type: 'FeatureCollection', features: [] }, cluster: true, clusterMaxZoom: KLYNGE_MAX_ZOOM,
  }));
  expect(h.beskeder()[0]).toEqual({ t: 'klar' });
  expect(h.map.fitBounds).not.toHaveBeenCalled();
});

it('erstatter GeoJSON på begge platforme og ignorerer lavere versioner', () => {
  const h = koerHtml();
  h.load();
  h.modtag(tilBesked([gods, sted], 1));
  h.modtag(tilBesked([], 3), 'android');
  h.modtag(tilBesked([gods], 2));

  expect(h.stederKilde.setData).toHaveBeenCalledTimes(2);
  expect(h.stederKilde.setData).toHaveBeenNthCalledWith(1, {
    type: 'FeatureCollection', features: [
      { type: 'Feature', geometry: { type: 'Point', coordinates: [10.5, 55.5] }, properties: egenskaberMed(gods) },
      { type: 'Feature', geometry: { type: 'Point', coordinates: [10.6, 55.6] }, properties: egenskaberMed(sted) },
    ],
  });
  expect(h.stederKilde.setData).toHaveBeenLastCalledWith({ type: 'FeatureCollection', features: [] });
  expect(h.map.fitBounds).not.toHaveBeenCalled();
});

it('tegner segl, klynger, små tegn og navne som lag på web', () => {
  const h = koerHtml();
  h.load();
  expect(h.map.addSource).toHaveBeenCalledWith('kort-graa', expect.objectContaining({ cluster: false }));
  const lag = Object.fromEntries(h.map.addLayer.mock.calls.map(([l]) => [l.id, l]));
  for (const id of ['kort-steder', 'kort-graa', 'kort-klynger', 'kort-minitegn-foedsel', 'kort-minitegn-gods', 'kort-stednavn', 'kort-stednavn-graa']) {
    expect(lag[id]).toBeDefined();
  }
  expect(lag['steder-daempede']).toBeUndefined();
  expect(lag['kort-steder'].layout?.['icon-image']).toEqual(['concat', 'segl-', ['get', 'art'], '-', ['get', 'variant']]);
  expect(lag['kort-klynger'].layout?.['icon-image']).toBe('segl-samlet-fuld');
  expect(lag['kort-klynger'].layout?.['text-field']).toEqual(['to-string', ['get', 'point_count']]);
  expect(lag['kort-minitegn-foedsel'].layout?.['icon-offset']).toEqual([-26, -26]);
  expect(lag['kort-minitegn-foedsel']).toMatchObject({ source: 'kort-steder' });
  // Et tal på kortet er antal steder, så et enkelt sted bærer aldrig tal.
  for (const id of ['kort-steder', 'kort-graa']) expect(lag[id].layout?.['text-field']).toBeUndefined();
  expect(lag['kort-stednavn'].layout?.['text-offset']).toEqual(
    ['case', ['==', ['get', 'art'], 'samlet'], ['literal', [0, -2.6]], ['literal', [0, -1.6]]],
  );

  h.modtag({ t: 'valgt', noegle: 'a' });
  const valgt = ['case', ['==', ['get', 'noegle'], 'a'], 1.25, 1];
  expect(h.map.setLayoutProperty).toHaveBeenCalledWith('kort-steder', 'icon-size', valgt);
  expect(h.map.setLayoutProperty).toHaveBeenCalledWith('kort-graa', 'icon-size', valgt);
  expect(h.map.setFilter).toHaveBeenCalledWith('kort-stednavn', ['==', ['get', 'noegle'], 'a']);
  expect(h.map.setFilter).toHaveBeenCalledWith('kort-stednavn-graa', ['==', ['get', 'noegle'], 'a']);
});

it('indlæser et segl første gang stilen beder om det og ignorerer ukendte id\'er', () => {
  const h = koerHtml();
  h.load();
  h.manglerBillede('ukendt');
  expect(h.indlaest).toHaveLength(0);
  h.manglerBillede('segl-samlet-graa-hul');
  h.manglerBillede('segl-samlet-graa-hul');
  expect(h.indlaest).toHaveLength(1);
  expect(h.indlaest[0].src).toContain('data:image/svg+xml');
  h.indlaest[0].onload?.();
  expect(h.map.addImage).toHaveBeenCalledWith('segl-samlet-graa-hul', h.indlaest[0], { pixelRatio: 2 });
  h.manglerBillede('minitegn-doed');
  expect(h.indlaest).toHaveLength(2);
});

it('melder klar ved load, også når billederne aldrig bliver indlæst', () => {
  const h = koerHtml();
  h.load();
  h.manglerBillede('segl-gods-fuld');
  expect(h.beskeder()[0]).toEqual({ t: 'klar' });
  expect(h.map.addImage).not.toHaveBeenCalled();
});

it('lader forklaringen følge arkets højde og skjuler den, når arket dækker hele kortet', () => {
  const h = koerHtml();
  h.load();
  h.modtag(tilBesked([gods], 1, { forklaring: true }));
  h.modtag({ t: 'padding', bund: 200 });
  expect(h.forklaring.style.bottom).toBe('206px');
  expect(h.forklaring.style.display).toBe('block');

  h.modtag({ t: 'padding', bund: 700 });
  expect(h.forklaring.style.display).toBe('none');

  h.modtag({ t: 'padding', bund: 100 });
  expect(h.forklaring.style.bottom).toBe('106px');
  expect(h.forklaring.style.display).toBe('block');
});

it('viser forklaringen kun når beskeden siger det, og følger visTal i klyngernes tekst', () => {
  const h = koerHtml();
  expect(daaKortHtml('k')).toContain(`<div id="forklaring">${KORT_FORKLARING}</div>`);
  h.load();
  h.modtag(tilBesked([gods], 1, { forklaring: true }));
  expect(h.forklaring.style.display).toBe('block');
  h.modtag(tilBesked([gods], 2));
  expect(h.forklaring.style.display).toBe('none');

  expect(h.map.setLayoutProperty).toHaveBeenLastCalledWith('kort-klynger', 'text-field', ['to-string', ['get', 'point_count']]);
  h.modtag(tilBesked([gods], 3, { visTal: false }));
  expect(h.map.setLayoutProperty).toHaveBeenLastCalledWith('kort-klynger', 'text-field', '');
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

it('rammer også de små tegn og sender stedets nøgle', async () => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockReturnValue([
    { ...punkt('a', [10.5, 55.5]), layer: { id: 'kort-minitegn-foedsel' } },
  ]);
  await h.tryk();
  const { layers } = h.map.queryRenderedFeatures.mock.calls[0][1] as { layers: string[] };
  expect(layers).toEqual(expect.arrayContaining([
    'kort-steder', 'kort-klynger', 'kort-graa', 'kort-minitegn-foedsel', 'kort-minitegn-gods',
  ]));
  expect(h.beskeder().at(-1)).toEqual({ t: 'stedTryk', noegle: 'a' });
});

it.each([KLYNGE_MAX_ZOOM, KLYNGE_MAX_ZOOM + 1, KLYNGE_MAX_ZOOM + 2])('behandler klyngens udfoldning ved zoom %s', async (zoom) => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockReturnValue([klynge]);
  h.stederKilde.getClusterExpansionZoom.mockResolvedValue(zoom);
  await h.tryk();

  // Klyngernes sidste udfoldning følger klyngeindekset, ikke indflyvningens loft (15).
  expect(KLYNGE_LOFT_ZOOM).toBe(15);
  if (zoom <= KLYNGE_MAX_ZOOM + 1) {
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
  h.stederKilde.getClusterExpansionZoom.mockResolvedValue(KLYNGE_MAX_ZOOM + 1);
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
  h.modtag(tilBesked([], 1));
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

it('lægger grå steder i den uklyngede kilde under klynger og steder', () => {
  const h = koerHtml();
  h.load();
  const lag = h.map.addLayer.mock.calls.map(([l]) => l);
  const graa = lag.findIndex(({ id }) => id === 'kort-graa');
  expect(graa).toBeGreaterThanOrEqual(0);
  expect(graa).toBeLessThan(lag.findIndex(({ id }) => id === 'kort-klynger'));
  expect(graa).toBeLessThan(lag.findIndex(({ id }) => id === 'kort-steder'));
  expect(lag.at(-1)?.id).toBe('egen-placering');

  const graaSted = lavSted('b', 55.6, 10.6, 'Prøveby', ['vielse'], 1, 'alle', true);
  h.modtag(tilBesked([gods, graaSted], 2));
  h.modtag(tilBesked([], 1));
  expect(h.stederKilde.setData).toHaveBeenCalledTimes(1);
  expect(h.stederKilde.setData.mock.calls[0][0].features.map((f: Feature) => f.properties.noegle)).toEqual(['a']);
  expect(h.daempetKilde.setData).toHaveBeenCalledTimes(1);
  const [graaFeature] = h.daempetKilde.setData.mock.calls[0][0].features;
  expect(graaFeature.properties).toMatchObject({ noegle: 'b', variant: 'graa-hul' });

  h.modtag(tilBesked([gods, sted], 3));
  expect(h.daempetKilde.setData).toHaveBeenLastCalledWith({ type: 'FeatureCollection', features: [] });
});

it('et synligt sted vinder trykket over et nærmere gråt sted under det', async () => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockImplementation(() => [
    { ...punkt('daempet', [10.5, 55.5]), layer: { id: 'kort-graa' } },
    { ...punkt('synligt', [10.6, 55.6]), layer: { id: 'kort-steder' } },
  ]);
  await h.tryk();
  expect(h.beskeder().at(-1)).toEqual({ t: 'stedTryk', noegle: 'synligt' });
});

it('sender almindeligt stedTryk fra laget med grå steder', async () => {
  const h = koerHtml();
  h.load();
  h.map.queryRenderedFeatures.mockImplementation((_felt, { layers }) =>
    layers.includes('kort-graa') ? [punkt('b', [10.6, 55.6])] : []);
  await h.tryk();
  expect(h.beskeder().at(-1)).toEqual({ t: 'stedTryk', noegle: 'b' });
  expect(h.stederKilde.getClusterExpansionZoom).not.toHaveBeenCalled();
});

it('tilføjer kilden og laget kort-skygger før noejagtighed, uden for trykkets lag', async () => {
  const h = koerHtml();
  h.load();
  expect(h.map.addSource).toHaveBeenCalledWith('kort-skygger', expect.objectContaining({ type: 'geojson', cluster: false }));
  const ider = h.map.addLayer.mock.calls.map(([l]) => l.id);
  expect(ider).toContain('kort-skygger');
  expect(ider.indexOf('kort-skygger')).toBeLessThan(ider.indexOf('noejagtighed'));
  h.map.queryRenderedFeatures.mockReturnValue([punkt('a', [10.5, 55.5])]);
  await h.tryk();
  const { layers } = h.map.queryRenderedFeatures.mock.calls[0][1] as { layers: string[] };
  expect(layers).not.toContain('kort-skygger');
});

it('sætter skyggekilden og skifter forklaringsteksten efter skyggeForklaring', () => {
  const h = koerHtml();
  h.load();
  h.modtag(tilBesked([gods], 1, { skygger: [{ lat: 55.5, lon: 10.5 }], skyggeForklaring: true }));
  expect(h.skyggeKilde.setData).toHaveBeenLastCalledWith({
    type: 'FeatureCollection', features: [
      { type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: [10.5, 55.5] } },
    ],
  });
  expect(h.forklaring).toMatchObject({ textContent: KORT_FORKLARING_SKYGGE });
  h.modtag(tilBesked([gods], 2, { skyggeForklaring: false }));
  expect(h.skyggeKilde.setData).toHaveBeenLastCalledWith({ type: 'FeatureCollection', features: [] });
  expect(h.forklaring).toMatchObject({ textContent: KORT_FORKLARING });
});

describe('det rolige overblik over alle slægter', () => {
  const landsdele = [{ id: 'fyn', navn: 'Fyn', lat: 55.28, lon: 10.4, antal: 2 }];
  const altLag = ['kort-graa', 'kort-klynger', 'kort-steder', 'kort-minitegn-gods'];

  it('tal pr. landsdel, så kun godserne, og alle steder tæt på', () => {
    const h = koerHtml();
    h.load();
    h.modtag(tilBesked([gods, sted], 1, { overblik: { kunGodser: true, landsdele } }));
    expect(h.landsdelsKilde.setData).toHaveBeenLastCalledWith({ type: 'FeatureCollection', features: [
      { type: 'Feature', properties: { id: 'fyn', navn: 'Fyn', antal: 2 }, geometry: { type: 'Point', coordinates: [10.4, 55.28] } },
    ] });
    expect(h.mellemKilde.setData.mock.lastCall[0].features.map((f: Feature) => f.properties.noegle)).toEqual(['a']);
    expect(h.stederKilde.setData.mock.lastCall[0].features).toHaveLength(2);
    for (const lag of altLag) expect(h.map.setLayerZoomRange).toHaveBeenCalledWith(lag, 9, 24);
    // Skyggen har sin egen grænse; ellers flyder de små skygger sammen til en rød plet langt ude.
    expect(h.map.setLayerZoomRange.mock.calls.map(([lag]: [string]) => lag)).not.toContain('kort-skygger');
  });

  it('med alle slags er begge steder med på mellemafstand', () => {
    const h = koerHtml();
    h.load();
    h.modtag(tilBesked([gods, sted], 1, { overblik: { kunGodser: false, landsdele } }));
    expect(h.mellemKilde.setData.mock.lastCall[0].features).toHaveLength(2);
  });

  it('uden overblik vises alle steder på enhver afstand', () => {
    const h = koerHtml();
    h.load();
    h.modtag(tilBesked([gods, sted], 1, { overblik: null }));
    expect(h.landsdelsKilde.setData.mock.lastCall[0].features).toEqual([]);
    expect(h.mellemKilde.setData.mock.lastCall[0].features).toEqual([]);
    for (const lag of altLag) expect(h.map.setLayerZoomRange).toHaveBeenLastCalledWith(expect.any(String), 0, 24);
  });

  it('et tryk på et landsdelstal meldes til appen, og kortet flytter mindst så tæt på, at godserne vises', () => {
    const h = koerHtml();
    h.load();
    h.map.queryRenderedFeatures.mockReturnValue([{
      layer: { id: 'kort-landsdele' }, geometry: { type: 'Point', coordinates: [10.4, 55.28] }, properties: { id: 'fyn', antal: 2 },
    }]);
    h.tryk();
    expect(h.beskeder()).toContainEqual({ t: 'landsdelTryk', id: 'fyn' });
    h.modtag({ t: 'visUdsnit', bbox: [9.7, 55, 10.9, 55.6], bund: 100, minZoom: 6.6 });
    expect(h.map.easeTo).toHaveBeenLastCalledWith(expect.objectContaining({ center: [10.4, 55.3], zoom: 6.6 }));
    expect(h.map.fitBounds).not.toHaveBeenCalled();
  });

  it('et tryk på en af de store klynger zoomer ind på den', async () => {
    const h = koerHtml();
    h.load();
    h.mellemKilde.getClusterExpansionZoom.mockResolvedValue(8);
    h.map.queryRenderedFeatures.mockReturnValue([{ ...klynge, layer: { id: 'kort-mellem-klynger' } }]);
    await h.tryk();
    expect(h.map.easeTo).toHaveBeenLastCalledWith(expect.objectContaining({ zoom: 8 }));
    expect(h.stederKilde.getClusterExpansionZoom).not.toHaveBeenCalled();
  });
});

it('alle lag er gyldige: et ugyldigt lag oprettes ikke, og så finder trykkene intet', () => {
  const h = koerHtml();
  h.load();
  const layers = h.map.addLayer.mock.calls.map(([l]) => l);
  const sources = Object.fromEntries(h.map.addSource.mock.calls.map(([id, kilde]: [string, object]) => [id, kilde]));
  const fejl = validateStyleMin({ version: 8, glyphs: 'https://x.test/{fontstack}/{range}.pbf', sources, layers } as never);
  expect(fejl.map(({ message }) => message)).toEqual([]);
});
