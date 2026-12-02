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
    send('traer');
    send('traer');
    expect(FakeImage.antal).toBe(1);
    FakeImage.sidste!.onload!();
    expect(addImage).toHaveBeenCalledTimes(1);
    expect(addImage.mock.calls[0][0]).toBe('traer');
    expect(addImage.mock.calls[0][2]).toEqual({ pixelRatio: 2 });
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
    send('traer');
    FakeImage.sidste?.onload?.();
    expect(addImage).not.toHaveBeenCalled();
  });

  it('oprydning før onload: aldrig addImage, lytteren er fjernet', () => {
    const { map, send, addImage, lyttere } = fakeMap();
    const ryd = registrerTraeMoenster(map as never);
    send('traer');
    const onload = FakeImage.sidste!.onload!;
    ryd();
    onload(); // selv en onload, der alligevel kaldes, må ikke give addImage
    expect(addImage).not.toHaveBeenCalled();
    expect(lyttere.has('styleimagemissing')).toBe(false);
  });
});
