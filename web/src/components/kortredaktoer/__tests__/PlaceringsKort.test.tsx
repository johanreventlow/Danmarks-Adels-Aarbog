// @vitest-environment jsdom
// PlaceringsKort (#602): klik sætter nålen, nålen er trækbar, og kortet bruger det fælles grundkort.
import { cleanup, render } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { PlaceringsKort } from '../PlaceringsKort';

const m = vi.hoisted(() => ({
  handlers: {} as Record<string, (e?: unknown) => void>,
  markerOpts: [] as unknown[],
  dragend: null as null | (() => void),
  easeTo: [] as unknown[],
}));

vi.mock('maplibre-gl', () => {
  class FakeMap {
    on(ev: string, fn: (e?: unknown) => void) { m.handlers[ev] = fn; }
    addControl() {}
    addSource() {}
    addLayer() {}
    getSource() { return undefined; }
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

afterEach(() => { cleanup(); m.markerOpts.length = 0; m.easeTo.length = 0; m.dragend = null; });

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
