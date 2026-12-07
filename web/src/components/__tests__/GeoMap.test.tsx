// @vitest-environment jsdom
// Kort spor 2: usikre punkter tegnes hule, punkterne har ingen kildelinje, og hover viser stedets tekst.
// maplibre-gl er mocket globalt (src/test/setup.ts); her lyttes der på mock-klassernes prototyper.
import { cleanup, render, screen } from '@testing-library/react';
import maplibregl from 'maplibre-gl';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { GeoPoint } from '../../data/types';
import { T } from '../../theme';
import { GeoMap } from '../GeoMap';

// Opdigtede steder (repoet er offentligt).
const LAANT: GeoPoint = {
  placeId: 'p1', navn: 'Huset', lat: 55.6, lon: 12.6, kind: 'fødsel', personId: 'per1', estateId: null, unionId: null,
  year: null, stedType: 'bygning', omtrentlig: true, laantFra: 'Bydel',
  aar: [], aarUfuldstaendig: false,
};
const SIKKER: GeoPoint = { ...LAANT, placeId: 'p2', navn: 'Købstad', stedType: 'by', omtrentlig: false, laantFra: null };

type Handler = (e?: unknown) => void;
type Proto = Record<string, (...a: unknown[]) => unknown>;
const mapProto = (maplibregl as unknown as { Map: { prototype: Proto } }).Map.prototype;
const popupProto = (maplibregl as unknown as { Popup: { prototype: Proto } }).Popup.prototype;

function monter(points: GeoPoint[], mode: 'mini' | 'explorer' = 'explorer', daempede?: GeoPoint[]) {
  const handlers: { ev: string; lag: string | string[] | null; fn: Handler }[] = [];
  const lag: { id: string; paint?: Record<string, unknown> }[] = [];
  const kilder: { id: string; spec: Record<string, unknown> }[] = [];
  const setData = vi.fn();
  vi.spyOn(mapProto, 'on').mockImplementation(function (this: unknown, ev: unknown, a: unknown, b?: unknown) {
    if (typeof a === 'function') handlers.push({ ev: ev as string, lag: null, fn: a as Handler });
    else handlers.push({ ev: ev as string, lag: a as string | string[], fn: b as Handler });
    return this;
  });
  vi.spyOn(mapProto, 'addLayer').mockImplementation((l: unknown) => { lag.push(l as (typeof lag)[number]); });
  vi.spyOn(mapProto, 'addSource').mockImplementation((id: unknown, spec: unknown) => {
    kilder.push({ id: id as string, spec: spec as Record<string, unknown> });
  });
  vi.spyOn(mapProto, 'isStyleLoaded').mockReturnValue(true);
  vi.spyOn(mapProto, 'getSource').mockReturnValue({ setData, getClusterExpansionZoom: () => Promise.resolve(0) });
  const setText = vi.spyOn(popupProto, 'setText');
  const fjern = vi.spyOn(popupProto, 'remove');
  const onPointPress = vi.fn();
  render(<GeoMap points={points} mode={mode} daempede={daempede} onPointPress={onPointPress}
    periode={daempede ? { fra: 1700, til: 1750 } : null} />);
  handlers.filter((h) => h.ev === 'load' && h.lag === null).forEach((h) => h.fn());
  const udloes = (ev: string, layer: string, e?: unknown) =>
    handlers.filter((h) => h.ev === ev && (h.lag === layer || (Array.isArray(h.lag) && h.lag.includes(layer)))).forEach((h) => h.fn(e));
  return { lag, kilder, setData, setText, fjern, udloes, onPointPress };
}

afterEach(() => { cleanup(); vi.restoreAllMocks(); });

describe('GeoMap (kort spor 2)', () => {
  it('usikre punkter er hule: fyld og kant afhænger af omtrentlig', () => {
    const { lag } = monter([LAANT]);
    const punkt = lag.find((l) => l.id === 'unclustered-point');
    expect(punkt?.paint?.['circle-color']).toEqual(['case', ['get', 'omtrentlig'], 'rgba(0,0,0,0)', T.bordeaux]);
    expect(punkt?.paint?.['circle-stroke-color']).toEqual(['case', ['get', 'omtrentlig'], T.bordeaux, T.surfaceRaised]);
  });

  it('punkternes egenskaber bærer omtrentlig som boolean', () => {
    const { setData } = monter([LAANT, SIKKER]);
    const data = setData.mock.calls[0]?.[0] as { features: { properties: Record<string, unknown> }[] };
    expect(data.features.map((f) => f.properties.omtrentlig)).toEqual([true, false]);
  });

  it('punkterne har ingen kildelinje (Wikidata nævnes ikke, PE 4/12)', () => {
    const { kilder } = monter([LAANT]);
    expect(kilder.find((k) => k.id === 'geo-points')?.spec.attribution).toBeUndefined();
  });

  it('en fast forklaring af hule punkter vises kun med mindst ét omtrentligt punkt (ikke i minikortet)', () => {
    monter([LAANT, SIKKER]);
    expect(screen.getByTestId('kort-forklaring').textContent).toBe('Hult punkt = omtrentlig placering');
    cleanup();
    monter([SIKKER]);
    expect(screen.queryByTestId('kort-forklaring')).toBeNull();
    cleanup();
    monter([LAANT], 'mini');
    expect(screen.queryByTestId('kort-forklaring')).toBeNull();
  });

  it('popup-teksten og -positionen følger musen fra punkt til punkt (mousemove)', () => {
    const { setText, udloes } = monter([LAANT, SIKKER]);
    const hent = (p: GeoPoint, c: [number, number]) =>
      ({ features: [{ properties: { pointJson: JSON.stringify(p) }, geometry: { type: 'Point', coordinates: c } }] });
    udloes('mousemove', 'unclustered-point', hent(LAANT, [12.6, 55.6]));
    udloes('mousemove', 'unclustered-point', hent(SIKKER, [10.1, 56.1]));
    expect(setText).toHaveBeenNthCalledWith(1, 'Huset (bygning) · placeret ved Bydel');
    expect(setText).toHaveBeenNthCalledWith(2, expect.stringContaining('Købstad'));
  });

  it('hover over et lånt punkt viser stedet, typen og långiveren — og fjernes igen', () => {
    const { setText, fjern, udloes } = monter([LAANT]);
    udloes('mousemove', 'unclustered-point', {
      features: [{ properties: { pointJson: JSON.stringify(LAANT) }, geometry: { type: 'Point', coordinates: [12.6, 55.6] } }],
    });
    expect(setText).toHaveBeenCalledWith('Huset (bygning) · placeret ved Bydel');
    udloes('mouseleave', 'unclustered-point');
    expect(fjern).toHaveBeenCalled();
  });
});

it('tegner dæmpede punkter under klyngerne og giver dem hover og klik', () => {
  const { lag, kilder, udloes, setText, onPointPress } = monter([SIKKER], 'explorer', [LAANT]);
  expect(kilder.find((k) => k.id === 'daempede')?.spec).toMatchObject({ type: 'geojson', cluster: false });
  expect(lag.slice(0, 2).map((l) => l.id)).toEqual(['daempede-punkt', 'clusters']);
  const e = { features: [{ properties: { pointJson: JSON.stringify(LAANT) }, geometry: { type: 'Point', coordinates: [12.6, 55.6] } }] };
  udloes('mousemove', 'daempede-punkt', e);
  expect(setText).toHaveBeenCalledWith('Huset (bygning) · placeret ved Bydel · uden årstal');
  udloes('click', 'daempede-punkt', e);
  expect(onPointPress).toHaveBeenCalledExactlyOnceWith(LAANT);
});
