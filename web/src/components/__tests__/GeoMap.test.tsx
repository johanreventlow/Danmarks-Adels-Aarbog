// @vitest-environment jsdom
// Kort spor 2: usikre punkter tegnes hule, kildelinjen nævner Wikidata, og hover viser stedets tekst.
// maplibre-gl er mocket globalt (src/test/setup.ts); her lyttes der på mock-klassernes prototyper.
import { render } from '@testing-library/react';
import maplibregl from 'maplibre-gl';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { GeoPoint } from '../../data/types';
import { GeoMap } from '../GeoMap';

// Opdigtede steder (repoet er offentligt).
const LAANT: GeoPoint = {
  placeId: 'p1', navn: 'Huset', lat: 55.6, lon: 12.6, kind: 'fødsel', personId: 'per1', estateId: null, unionId: null,
  year: null, stedType: 'bygning', omtrentlig: true, laantFra: 'Bydel',
};
const SIKKER: GeoPoint = { ...LAANT, placeId: 'p2', navn: 'Købstad', stedType: 'by', omtrentlig: false, laantFra: null };

type Handler = (e?: unknown) => void;
type Proto = Record<string, (...a: unknown[]) => unknown>;
const mapProto = (maplibregl as unknown as { Map: { prototype: Proto } }).Map.prototype;
const popupProto = (maplibregl as unknown as { Popup: { prototype: Proto } }).Popup.prototype;

function monter(points: GeoPoint[]) {
  const handlers: { ev: string; lag: string | null; fn: Handler }[] = [];
  const lag: { id: string; paint?: Record<string, unknown> }[] = [];
  const kilder: { id: string; spec: Record<string, unknown> }[] = [];
  const setData = vi.fn();
  vi.spyOn(mapProto, 'on').mockImplementation(function (this: unknown, ev: unknown, a: unknown, b?: unknown) {
    if (typeof a === 'function') handlers.push({ ev: ev as string, lag: null, fn: a as Handler });
    else handlers.push({ ev: ev as string, lag: a as string, fn: b as Handler });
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
  render(<GeoMap points={points} mode="explorer" />);
  handlers.filter((h) => h.ev === 'load' && h.lag === null).forEach((h) => h.fn());
  const udloes = (ev: string, layer: string, e?: unknown) =>
    handlers.filter((h) => h.ev === ev && h.lag === layer).forEach((h) => h.fn(e));
  return { lag, kilder, setData, setText, fjern, udloes };
}

afterEach(() => { vi.restoreAllMocks(); });

describe('GeoMap (kort spor 2)', () => {
  it('usikre punkter er hule: fyld og kant afhænger af omtrentlig', () => {
    const { lag } = monter([LAANT]);
    const punkt = lag.find((l) => l.id === 'unclustered-point');
    expect(punkt?.paint?.['circle-color']).toEqual(['case', ['get', 'omtrentlig'], 'rgba(0,0,0,0)', expect.any(String)]);
    expect(punkt?.paint?.['circle-stroke-color']).toEqual(['case', ['get', 'omtrentlig'], expect.any(String), expect.any(String)]);
  });

  it('punkternes egenskaber bærer omtrentlig som boolean', () => {
    const { setData } = monter([LAANT, SIKKER]);
    const data = setData.mock.calls.at(-1)?.[0] as { features: { properties: Record<string, unknown> }[] };
    expect(data.features.map((f) => f.properties.omtrentlig)).toEqual([true, false]);
  });

  it('kildelinjen nævner Wikidata', () => {
    const { kilder } = monter([LAANT]);
    expect(kilder.find((k) => k.id === 'geo-points')?.spec.attribution).toBe('Koordinater: Wikidata');
  });

  it('hover over et lånt punkt viser stedet, typen og långiveren — og fjernes igen', () => {
    const { setText, fjern, udloes } = monter([LAANT]);
    udloes('mouseenter', 'unclustered-point', {
      features: [{ properties: { pointJson: JSON.stringify(LAANT) }, geometry: { type: 'Point', coordinates: [12.6, 55.6] } }],
    });
    expect(setText).toHaveBeenCalledWith('Huset (bygning) · placeret ved Bydel');
    udloes('mouseleave', 'unclustered-point');
    expect(fjern).toHaveBeenCalled();
  });
});
