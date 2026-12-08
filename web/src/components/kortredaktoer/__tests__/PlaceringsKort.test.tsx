// @vitest-environment jsdom
// PlaceringsKort (#602): klik sætter nålen, nålen er trækbar, og kortet bruger det fælles grundkort.
import { cleanup, fireEvent, render } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { LayerSpecification, MapOptions } from 'maplibre-gl';
import { PlaceringsKort } from '../PlaceringsKort';

const m = vi.hoisted(() => ({
  handlers: {} as Record<string, (e?: unknown) => void>,
  markerOpts: [] as unknown[],
  dragend: null as null | (() => void),
  easeTo: [] as unknown[],
  options: [] as MapOptions[],
  layers: [] as LayerSpecification[],
  flyTo: vi.fn(),
  resize: vi.fn(),
  fokusData: vi.fn(),
  naboData: vi.fn(),
  setStyle: vi.fn(),
  setFokusData: vi.fn(),
}));

vi.mock('maplibre-gl', () => {
  class FakeMap {
    constructor(options: MapOptions) { m.options.push(options); }
    on(ev: string, fn: (e?: unknown) => void) { m.handlers[ev] = fn; }
    off(ev: string) { delete m.handlers[ev]; }
    addControl() {}
    setStyle(...args: unknown[]) { m.layers.length = 0; m.setStyle(...args); }
    addSource(id: string, opts: { data: unknown }) {
      if (id === 'fokus') m.fokusData(opts.data);
      if (id === 'naboer') m.naboData(opts.data);
    }
    addLayer(layer: LayerSpecification) { m.layers.push(layer); }
    getSource(id: string) {
      return id === 'fokus' && m.fokusData.mock.calls.length ? { setData: m.setFokusData } : undefined;
    }
    flyTo(o: unknown) { m.flyTo(o); }
    resize() { m.resize(); }
    easeTo(o: unknown) { m.easeTo.push(o); }
    remove() {}
  }
  class FakeMarker {
    constructor(o: unknown) { m.markerOpts.push(o); }
    setLngLat() { return this; }
    addTo() { return this; }
    remove() {}
    on(ev: string, fn: () => void) { if (ev === 'dragend') m.dragend = fn; }
    getLngLat() { return { lat: 56.5, lng: 11.5 }; }
  }
  class FakeNav {}
  return { default: { Map: FakeMap, Marker: FakeMarker, NavigationControl: FakeNav } };
});

afterEach(() => {
  cleanup();
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
  vi.clearAllMocks();
  window.localStorage.removeItem('daa.kortredaktoer.stil');
  m.handlers = {};
  m.markerOpts.length = 0;
  m.easeTo.length = 0;
  m.options.length = 0;
  m.layers.length = 0;
  m.dragend = null;
});

describe('PlaceringsKort', () => {
  it('klik på kortet melder nålens position', () => {
    const onNål = vi.fn();
    render(<PlaceringsKort center={null} nål={null} naboer={[]} onNål={onNål} />);
    m.handlers.click({ lngLat: { lat: 55.5, lng: 10.5 } });
    expect(onNål).toHaveBeenCalledWith({ lat: 55.5, lon: 10.5 });
  });

  it('nålen er trækbar og melder ny position ved slip', () => {
    const onNål = vi.fn();
    render(<PlaceringsKort center={null} nål={{ lat: 55, lon: 10 }} naboer={[]} onNål={onNål} />);
    expect(m.markerOpts[0]).toMatchObject({ draggable: true });
    m.dragend?.();
    expect(onNål).toHaveBeenCalledWith({ lat: 56.5, lon: 11.5 });
  });

  it('kortet centreres kun, når midtpunktet skifter — ikke ved klik, træk eller ny nål', () => {
    const onNål = vi.fn();
    const { rerender } = render(<PlaceringsKort center={[10, 55]} nål={null} naboer={[]} onNål={onNål} />);
    m.handlers.click({ lngLat: { lat: 55.5, lng: 10.5 } });
    rerender(<PlaceringsKort center={[10, 55]} nål={{ lat: 55.5, lon: 10.5 }} naboer={[]} onNål={onNål} />);
    m.dragend?.();
    rerender(<PlaceringsKort center={[10, 55]} nål={{ lat: 56.5, lon: 11.5 }} naboer={[]} onNål={onNål} />);
    expect(m.easeTo).toHaveLength(0);
    rerender(<PlaceringsKort center={[12, 56]} nål={null} naboer={[]} onNål={onNål} />);
    expect(m.easeTo).toEqual([{ center: [12, 56], zoom: 9 }]);
  });

  it('en nål bevarer redaktørens zoom ved nyt midtpunkt; uden nål zoomes til 9', () => {
    const onNål = vi.fn();
    const { rerender } = render(<PlaceringsKort center={[10, 55]} nål={{ lat: 55, lon: 10 }} naboer={[]} onNål={onNål} />);
    rerender(<PlaceringsKort center={[12, 56]} nål={{ lat: 56, lon: 12 }} naboer={[]} onNål={onNål} />);
    expect(m.easeTo).toEqual([{ center: [12, 56] }]);
    expect((m.easeTo[0] as Record<string, unknown>).zoom).toBeUndefined();
    rerender(<PlaceringsKort center={[13, 57]} nål={null} naboer={[]} onNål={onNål} />);
    expect(m.easeTo[1]).toEqual({ center: [13, 57], zoom: 9 });
  });
});

it('kortredaktøren viser bygninger i standardstilen', () => {
  vi.stubEnv('VITE_PROTOMAPS_KEY', 'test');
  render(<PlaceringsKort center={null} nål={null} naboer={[]} onNål={vi.fn()} />);
  const stil = m.options[0].style;
  expect(typeof stil === 'object' && stil.layers.map((lag) => lag.id)).toContain('buildings');
});

it('flyver til fundet, tegner fokusringen ved style.load og lader nålen stå', () => {
  const onNål = vi.fn();
  const props = { center: null, nål: null, naboer: [], onNål };
  const { rerender } = render(<PlaceringsKort {...props} />);
  rerender(<PlaceringsKort {...props} fokus={{ lat: 55.5, lon: 11.25 }} />);
  expect(m.flyTo).toHaveBeenCalledExactlyOnceWith({ center: [11.25, 55.5], zoom: 16 });
  m.handlers['style.load']();
  expect(m.layers).toContainEqual(expect.objectContaining({ id: 'fokus', type: 'circle', source: 'fokus' }));
  expect(m.fokusData).toHaveBeenCalledWith(expect.objectContaining({
    features: [expect.objectContaining({ geometry: { type: 'Point', coordinates: [11.25, 55.5] } })],
  }));
  expect(onNål).not.toHaveBeenCalled();
  expect(m.markerOpts).toHaveLength(0);
  rerender(<PlaceringsKort {...props} fokus={null} />);
  expect(m.setFokusData).toHaveBeenCalledWith({ type: 'FeatureCollection', features: [] });
});

it('tilpasser kortet ved ændret containerstørrelse og stopper observationen ved afmontering', () => {
  let vedResize!: () => void;
  const observe = vi.fn();
  const disconnect = vi.fn();
  vi.stubGlobal('ResizeObserver', class {
    constructor(callback: () => void) { vedResize = callback; }
    observe = observe;
    disconnect = disconnect;
  });
  const { unmount, getByTestId } = render(<PlaceringsKort center={null} nål={null} naboer={[]} onNål={vi.fn()} />);
  expect(observe).toHaveBeenCalledWith(getByTestId('placerings-kort'));
  vedResize();
  expect(m.resize).toHaveBeenCalledOnce();
  unmount();
  expect(disconnect).toHaveBeenCalledOnce();
});

it('skifter grundkort og genskaber egne lag med seneste data efter hvert stilskift', () => {
  vi.stubEnv('VITE_PROTOMAPS_KEY', 'test');
  const props = { center: null, nål: { lat: 55, lon: 10 }, naboer: [], onNål: vi.fn() };
  const { getByRole, rerender } = render(<PlaceringsKort {...props} />);
  const laeser = getByRole('button', { name: 'Læserens kort' });
  const detalje = getByRole('button', { name: 'Detaljekort' });
  m.handlers['style.load']();
  fireEvent.click(laeser);
  expect(m.setStyle.mock.calls[0][0].layers).toEqual(expect.arrayContaining([
    expect.objectContaining({ id: 'skov_traer' }),
  ]));
  expect(laeser.getAttribute('aria-pressed')).toBe('true');
  expect(localStorage.getItem('daa.kortredaktoer.stil')).toBe('daa');
  rerender(<PlaceringsKort {...props} naboer={[{ lat: 56, lon: 11 }]} fokus={{ lat: 57, lon: 12 }} />);
  m.handlers['style.load']();
  expect(m.naboData).toHaveBeenLastCalledWith(expect.objectContaining({
    features: [expect.objectContaining({ geometry: { type: 'Point', coordinates: [11, 56] } })],
  }));
  expect(m.fokusData).toHaveBeenLastCalledWith(expect.objectContaining({
    features: [expect.objectContaining({ geometry: { type: 'Point', coordinates: [12, 57] } })],
  }));
  expect(m.layers.map((lag) => lag.id)).toEqual(['naboer', 'fokus']);
  expect(m.markerOpts).toHaveLength(1);
  fireEvent.click(detalje);
  expect(m.setStyle.mock.calls[1][0].layers).toEqual(expect.arrayContaining([
    expect.objectContaining({ id: 'pois' }),
  ]));
  m.handlers['style.load']();
  expect(m.layers.map((lag) => lag.id)).toEqual(['naboer', 'fokus']);
});

it('starter med læserens kort, når det er gemt', () => {
  vi.stubEnv('VITE_PROTOMAPS_KEY', 'test');
  localStorage.setItem('daa.kortredaktoer.stil', 'daa');
  const { getByRole } = render(<PlaceringsKort center={null} nål={null} naboer={[]} onNål={vi.fn()} />);
  expect(getByRole('button', { name: 'Læserens kort' }).getAttribute('aria-pressed')).toBe('true');
  const stil = m.options[0].style;
  expect(typeof stil === 'object' && stil.layers.map((lag) => lag.id)).toContain('skov_traer');
});
