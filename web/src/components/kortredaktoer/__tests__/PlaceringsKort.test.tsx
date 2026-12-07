// @vitest-environment jsdom
// PlaceringsKort (#602): klik sætter nålen, nålen er trækbar, og kortet bruger det fælles grundkort.
import { cleanup, render } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { PlaceringsKort } from '../PlaceringsKort';

const m = vi.hoisted(() => ({
  handlers: {} as Record<string, (e?: unknown) => void>,
  markerOpts: [] as unknown[],
  dragend: null as null | (() => void),
}));

vi.mock('maplibre-gl', () => {
  class FakeMap {
    on(ev: string, fn: (e?: unknown) => void) { m.handlers[ev] = fn; }
    addControl() {}
    addSource() {}
    addLayer() {}
    getSource() { return undefined; }
    easeTo() {}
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

afterEach(() => { cleanup(); m.markerOpts.length = 0; m.dragend = null; });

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
});
