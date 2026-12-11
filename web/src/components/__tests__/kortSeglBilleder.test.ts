// @vitest-environment jsdom
// registrerSeglBilleder: alle segl- og minitegnbilleder registreres med pixelRatio 2, og kendte billeder springes over.
import { afterEach, expect, it, vi } from 'vitest';
import { SEGL_ARTER, SEGL_VARIANTER, minitegnId, seglId } from '@daa/map-style/tegn';
import { registrerSeglBilleder } from '../kortSeglBilleder';

class FalskBillede {
  onload: () => void = () => {};
  onerror: () => void = () => {};
  set src(_v: string) { queueMicrotask(() => this.onload()); }
}

afterEach(() => vi.unstubAllGlobals());

it('registrerer alle segl og minitegn med pixelRatio 2', async () => {
  vi.stubGlobal('Image', FalskBillede);
  const addImage = vi.fn();
  await registrerSeglBilleder({ hasImage: () => false, addImage } as never);
  const ider = addImage.mock.calls.map((c) => c[0]);
  expect(ider).toHaveLength(SEGL_ARTER.length * SEGL_VARIANTER.length + 5);
  expect(ider).toContain(seglId('samlet', 'graa-hul'));
  expect(ider).toContain(minitegnId('gods'));
  expect(addImage.mock.calls.every((c) => c[2]?.pixelRatio === 2)).toBe(true);
});

it('springer billeder over, som kortet allerede har', async () => {
  vi.stubGlobal('Image', FalskBillede);
  const addImage = vi.fn();
  await registrerSeglBilleder({ hasImage: (id: string) => id === seglId('gods', 'fuld'), addImage } as never);
  expect(addImage.mock.calls.map((c) => c[0])).not.toContain(seglId('gods', 'fuld'));
});
