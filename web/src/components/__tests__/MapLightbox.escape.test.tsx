// @vitest-environment jsdom
// Escape i livsrejsens fuldskærmskort (rigtig GeoMap, MapLibre mocket globalt i src/test/setup.ts):
// første Escape lukker stedets boks, anden lukker lightboxen — både med fokus i boksen og med fokus på kortfladen.
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import maplibregl from 'maplibre-gl';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { GeoPoint } from '../../data/types';
import { MapLightbox } from '../MapLightbox';

vi.mock('../kortSeglBilleder', () => ({ registrerSeglBilleder: vi.fn(() => Promise.resolve()) }));

type Handler = (e?: unknown) => void;
type Proto = Record<string, (...a: unknown[]) => unknown>;
const mapProto = (maplibregl as unknown as { Map: { prototype: Proto } }).Map.prototype;

const PUNKT: GeoPoint = {
  placeId: 'p1', navn: 'Købstad', lat: 56.1, lon: 10.1, kind: 'fødsel', personId: 'per1', estateId: null, unionId: null,
  year: 1700, stedType: 'by', omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false,
};

afterEach(() => { cleanup(); vi.restoreAllMocks(); });

async function aabnLightbox() {
  const handlers: { ev: string; lag: string | string[] | null; fn: Handler }[] = [];
  const data: Record<string, unknown> = {};
  vi.spyOn(mapProto, 'on').mockImplementation(function (this: unknown, ev: unknown, a: unknown, b?: unknown) {
    if (typeof a === 'function') handlers.push({ ev: ev as string, lag: null, fn: a as Handler });
    else handlers.push({ ev: ev as string, lag: a as string | string[], fn: b as Handler });
    return this;
  });
  vi.spyOn(mapProto, 'addLayer').mockImplementation(() => {});
  vi.spyOn(mapProto, 'addSource').mockImplementation((id: unknown, spec: unknown) => { data[id as string] = spec; });
  vi.spyOn(mapProto, 'isStyleLoaded').mockReturnValue(true);
  vi.spyOn(mapProto, 'getSource').mockImplementation((id: unknown) => (
    (id as string) in data ? { setData: () => {}, getClusterExpansionZoom: () => Promise.resolve(0) } : undefined));
  vi.spyOn(mapProto, 'project').mockReturnValue({ x: 100, y: 100 });
  // Mocken får et rigtigt, fokusérbart canvas i kortfladen (som MapLibres canvas).
  const canvas = document.createElement('canvas');
  canvas.tabIndex = 0;
  vi.spyOn(mapProto, 'getCanvas').mockReturnValue(canvas);
  const onClose = vi.fn();
  render(<MapLightbox points={[PUNKT]} onClose={onClose} fokusPersonId="per1" personNavn={() => 'Anna Test'} onVaelgPerson={vi.fn()} />);
  screen.getByTestId('kort-flade').appendChild(canvas);
  handlers.filter((h) => h.ev === 'load' && h.lag === null).forEach((h) => h.fn());
  await new Promise((r) => setTimeout(r, 0));
  const klikPaaSted = () => act(() => {
    handlers.filter((h) => h.ev === 'click' && Array.isArray(h.lag) && h.lag.includes('kort-steder')).forEach((h) => h.fn({
      features: [{ layer: { id: 'kort-steder' }, source: 'kort-steder', properties: { noegle: '56.10000,10.10000' }, geometry: { type: 'Point', coordinates: [10.1, 56.1] } }],
    }));
  });
  return { onClose, klikPaaSted, canvas };
}

describe('MapLightbox med rigtig GeoMap: Escape', () => {
  it('med fokus i boksen: første Escape lukker boksen, anden lightboxen', async () => {
    const { onClose, klikPaaSted } = await aabnLightbox();
    klikPaaSted();
    expect(screen.getByRole('dialog', { name: 'Købstad' })).toBeTruthy();
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Luk' }));
    fireEvent.keyDown(document.activeElement!, { key: 'Escape' });
    expect(screen.queryByRole('dialog', { name: 'Købstad' })).toBeNull();
    expect(onClose).not.toHaveBeenCalled();
    fireEvent.keyDown(document.activeElement ?? document.body, { key: 'Escape' });
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it('med fokus på kortets canvas: første Escape lukker boksen, anden lightboxen', async () => {
    const { onClose, klikPaaSted, canvas } = await aabnLightbox();
    klikPaaSted();
    expect(screen.getByRole('dialog', { name: 'Købstad' })).toBeTruthy();
    canvas.focus();
    expect(document.activeElement).toBe(canvas);
    fireEvent.keyDown(document.activeElement!, { key: 'Escape' });
    expect(screen.queryByRole('dialog', { name: 'Købstad' })).toBeNull();
    expect(onClose).not.toHaveBeenCalled();
    expect(document.activeElement).toBe(canvas);
    fireEvent.keyDown(document.activeElement!, { key: 'Escape' });
    expect(onClose).toHaveBeenCalledTimes(1);
  });
});
