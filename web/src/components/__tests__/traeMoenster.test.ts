import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { registrerTraeMoenster } from '../traeMoenster';

type Lytter = (e: { id: string }) => void;

class FakeImage {
  static sidste: FakeImage | null = null;
  static antal = 0;
  onload: (() => void) | null = null;
  onerror: (() => void) | null = null;
  src = '';
  constructor() {
    FakeImage.sidste = this;
    FakeImage.antal += 1;
  }
}

function fakeMap(harBillede = false) {
  const lyttere = new Map<string, Lytter>();
  const addImage = vi.fn();
  const map = {
    on: vi.fn((type: string, fn: Lytter) => { lyttere.set(type, fn); }),
    off: vi.fn((type: string) => { lyttere.delete(type); }),
    hasImage: vi.fn(() => harBillede),
    addImage,
  };
  return { map, lyttere, addImage, send: (id: string) => lyttere.get('styleimagemissing')?.({ id }) };
}

describe('registrerTraeMoenster', () => {
  beforeEach(() => {
    FakeImage.sidste = null;
    FakeImage.antal = 0;
    vi.stubGlobal('Image', FakeImage);
  });
  afterEach(() => vi.unstubAllGlobals());

  it('to hændelser før onload giver præcis ét addImage', () => {
    const { map, send, addImage } = fakeMap();
    registrerTraeMoenster(map as never);
    send('traer-z11');
    send('traer-z11');
    expect(FakeImage.antal).toBe(1);
    FakeImage.sidste!.onload!();
    expect(addImage).toHaveBeenCalledTimes(1);
    expect(addImage.mock.calls[0][0]).toBe('traer-z11');
    expect(addImage.mock.calls[0][2]).toEqual({ pixelRatio: 128 / 35 });
  });

  it('to forskellige navne kan indlæses samtidig', () => {
    const { map, send, addImage } = fakeMap();
    registrerTraeMoenster(map as never);
    send('traer-z8');
    const foerste = FakeImage.sidste!;
    send('traer-z13');
    const sidste = FakeImage.sidste!;
    expect(FakeImage.antal).toBe(2);
    sidste.onload!();
    foerste.onload!();
    expect(addImage.mock.calls).toEqual([
      ['traer-z13', sidste, { pixelRatio: 128 / 59 }],
      ['traer-z8', foerste, { pixelRatio: 128 / 16 }],
    ]);
  });

  it('et andet billednavn ignoreres', () => {
    const { map, send } = fakeMap();
    registrerTraeMoenster(map as never);
    send('andet');
    expect(FakeImage.antal).toBe(0);
  });

  it('hasImage sand: intet', () => {
    const { map, send, addImage } = fakeMap(true);
    registrerTraeMoenster(map as never);
    send('traer-z11');
    expect(FakeImage.antal).toBe(0);
    expect(addImage).not.toHaveBeenCalled();
  });

  it('oprydning før onload: aldrig addImage, lytteren er fjernet', () => {
    const { map, send, addImage, lyttere } = fakeMap();
    const ryd = registrerTraeMoenster(map as never);
    send('traer-z11');
    const foerste = FakeImage.sidste!;
    send('traer-z13');
    const sidste = FakeImage.sidste!;
    const callbacks = [foerste.onload!, sidste.onload!];
    ryd();
    for (const billede of [foerste, sidste]) {
      expect(billede.onload).toBeNull();
      expect(billede.onerror).toBeNull();
    }
    for (const onload of callbacks) onload();
    expect(addImage).not.toHaveBeenCalled();
    expect(lyttere.has('styleimagemissing')).toBe(false);
  });
});
