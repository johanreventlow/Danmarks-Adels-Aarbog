import { afterEach, describe, expect, it, vi } from 'vitest';
import { washGrainMask } from './methods/line-renderer';
import { getMethod } from './registry';
import { mergeSettings, parseSettings, serializeSettings } from './settings-io';
import type { SourceImage } from './types';

const source: SourceImage = {
  key: 'lavering', url: '/lavering.png', image: document.createElement('img'), width: 256, height: 128,
  dispose() {},
};

// jsdom har ingen rasterisering. Erstat kun canvas-I/O og kør metodernes faktiske renderkode.
function flatSource(tone: number, alpha = 255) {
  let result: ImageData | undefined;
  vi.stubGlobal('createImageBitmap', undefined);
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockImplementation(function (this: HTMLCanvasElement) {
    return {
      canvas: this,
      drawImage() {},
      getImageData(_x: number, _y: number, width: number, height: number) {
        const data = new Uint8ClampedArray(width * height * 4).fill(tone);
        for (let i = 3; i < data.length; i += 4) data[i] = alpha;
        return { data, width, height };
      },
      putImageData(pixels: ImageData) { result = pixels; },
    } as unknown as CanvasRenderingContext2D;
  });
  return () => result!;
}

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

const plain = mergeSettings({ forceCpu: true, global: { ink: 'ink', blend: 'normal' } });

function mean(data: Uint8ClampedArray, channel: number) {
  let sum = 0;
  for (let i = channel; i < data.length; i += 4) sum += data[i];
  return sum / (data.length / 4);
}

describe.each(['hatch', 'engraving', 'woodEngraving', 'mezzotint', 'lithograph', 'halftone'] as const)('Lavering i %s', id => {
  const withWash = (wash: number, extra = {}, base = plain) =>
    mergeSettings({ methods: { [id]: { wash, ...extra } } }, base);

  it('er bit-identisk med før, når lavering er 0 (uanset laveringsfarve)', async () => {
    const pixels = flatSource(128);
    await getMethod(id).renderToCanvas(source, plain, 80, 1);
    const expected = pixels().data.slice();
    await getMethod(id).renderToCanvas(source, withWash(0, { washColor: 'bordeauxTint' }), 80, 1);
    expect(pixels().data).toEqual(expected);
  });

  it('giver en varmere og mørkere tone på mellemgrå med lavering', async () => {
    const pixels = flatSource(128);
    await getMethod(id).renderToCanvas(source, plain, 80, 1);
    const before = pixels().data.slice();
    await getMethod(id).renderToCanvas(source, withWash(0.8), 80, 1);
    const after = pixels().data;
    expect(mean(after, 0)).toBeGreaterThan(mean(after, 2));
    expect(mean(after, 0) - mean(after, 2)).toBeGreaterThan(mean(before, 0) - mean(before, 2));
    expect(mean(after, 2)).toBeLessThan(mean(before, 2));
  });

  it('gør også tonefaldet varmt', async () => {
    const pixels = flatSource(128);
    const faded = withWash(0.8, { minPeriodPx: 16 });
    await getMethod(id).renderToCanvas(source, faded, 80, 1);
    const { data } = pixels();
    expect(mean(data, 0)).toBeGreaterThan(mean(data, 2));
  });

  it('lader hvidt papir stå urørt i multiply (også med lavering)', async () => {
    const pixels = flatSource(255);
    const multiply = mergeSettings({ forceCpu: true, methods: { [id]: { wash: 1 } } });
    await getMethod(id).renderToCanvas(source, multiply, 80, 1);
    expect(pixels().data.every(value => value === 255)).toBe(true);
  });

  it('holder multiply uden for farvedrift: laveret mellemtone × papir er stadig varm', async () => {
    const pixels = flatSource(128);
    const multiply = mergeSettings({ forceCpu: true, methods: { [id]: { wash: 0.8, minPeriodPx: 16 } } });
    await getMethod(id).renderToCanvas(source, multiply, 80, 1);
    const { data } = pixels();
    expect(mean(data, 0)).toBeGreaterThan(mean(data, 2));
  });

  it.each([0, 96])('bevarer kildealpha %s med lavering', async alpha => {
    const pixels = flatSource(50, alpha);
    await getMethod(id).renderToCanvas(source, withWash(0.7), 80, 1);
    expect(pixels().data.every((value, i) => i % 4 !== 3 || value === alpha)).toBe(true);
  });
});

describe.each(['hatch', 'engraving', 'woodEngraving', 'mezzotint', 'lithograph', 'halftone'] as const)(
  'Akvatinte-korn i %s', id => {
    const grained = (washGrain: number, wash = 0.8, extra = {}) =>
      mergeSettings({ methods: { [id]: { wash, washGrain, minPeriodPx: 16, ...extra } } }, plain);
    const distinct = (data: Uint8ClampedArray) => new Set(Array.from(data).filter((_, i) => i % 4 === 2)).size;

    it('er bit-identisk med før, når washGrain er 0 — og uden lavering uanset washGrain', async () => {
      const pixels = flatSource(128);
      await getMethod(id).renderToCanvas(source, grained(0, 0), 80, 1);
      const unwashed = pixels().data.slice();
      await getMethod(id).renderToCanvas(source, grained(1, 0), 80, 1);
      expect(pixels().data.every((value, i) => value === unwashed[i])).toBe(true);

      await getMethod(id).renderToCanvas(source, grained(0), 80, 1);
      const smooth = pixels().data.slice();
      await getMethod(id).renderToCanvas(source, mergeSettings({ methods: { [id]: { wash: 0.8, minPeriodPx: 16 } } }, plain), 80, 1);
      expect(pixels().data.every((value, i) => value === smooth[i])).toBe(true);
    });

    it('bryder laveringen op i korn: en jævn tone får flere forskellige pixelværdier', async () => {
      const pixels = flatSource(128);
      await getMethod(id).renderToCanvas(source, grained(0), 80, 1);
      expect(distinct(pixels().data)).toBe(1);
      await getMethod(id).renderToCanvas(source, grained(0.9), 80, 1);
      const withGrain = pixels().data.slice();
      expect(distinct(withGrain)).toBeGreaterThan(1);
      // Kornet fjerner lavering (lysere/mindre varm i gennemsnit), men farverne forbliver varme.
      expect(mean(withGrain, 0)).toBeGreaterThan(mean(withGrain, 2));
    });

    it('lader hvidt papir stå urørt med korn', async () => {
      const pixels = flatSource(255);
      await getMethod(id).renderToCanvas(source, mergeSettings({ forceCpu: true, methods: { [id]: { wash: 1, washGrain: 1 } } }), 80, 1);
      expect(pixels().data.every(value => value === 255)).toBe(true);
    });
  },
);

describe('Akvatinte-kornets maske', () => {
  const density = (shadow: number) => {
    let covered = 0;
    for (let i = 0; i < 4000; i++) covered += washGrainMask((i % 80) * 1.2 + 0.6, Math.floor(i / 80) * 1.2 + 0.6, 1.2, shadow);
    return covered / 4000;
  };

  it('giver tættere korn i mørke partier og næsten ingen i det helt lyse', () => {
    expect(density(0.9)).toBeGreaterThan(density(0.5));
    expect(density(0.5)).toBeGreaterThan(density(0.15));
    expect(density(0)).toBeLessThan(0.1);
  });

  it('er deterministisk og forankret i pixelkoordinater', () => {
    expect(washGrainMask(10.5, 20.5, 1.2, 0.6)).toBe(washGrainMask(10.5, 20.5, 1.2, 0.6));
  });
});

describe('Lavering i indstillingsfiler', () => {
  it('bevarer akvatinte-korn gennem JSON, udfylder 0 for gamle filer og afviser værdier uden for 0-1', () => {
    expect(parseSettings('{"version":2,"methods":{"hatch":{"wash":0.3}}}').methods.hatch.washGrain).toBe(0);
    const settings = mergeSettings({ methods: { hatch: { wash: 0.6, washGrain: 0.8 }, halftone: { washGrain: 0.4 } } });
    expect(parseSettings(serializeSettings(settings))).toEqual(settings);
    expect(() => parseSettings('{"version":2,"methods":{"engraving":{"washGrain":1.4}}}'))
      .toThrow('Akvatinte-korn i laveringen skal være et tal mellem 0 og 1.');
  });

  it('udfylder standarder for gamle filer uden laveringsfelter', () => {
    const imported = parseSettings('{"version":2,"methods":{"hatch":{"spacing":4},"engraving":{}}}');
    expect(imported.methods.hatch).toMatchObject({ spacing: 4, wash: 0, washColor: 'gold' });
    expect(imported.methods.engraving).toMatchObject({ wash: 0, washColor: 'gold' });
  });

  it('afviser ugyldig laveringsfarve og lavering uden for 0-1', () => {
    expect(() => parseSettings('{"version":2,"methods":{"hatch":{"washColor":"brun"}}}'))
      .toThrow('Laveringsfarve skal være en af temaets farver: gold, goldInk, inkMutedOnInverse, surfaceSunken, bordeauxTint.');
    expect(() => parseSettings('{"version":2,"methods":{"engraving":{"washColor":"#12"}}}'))
      .toThrow('Laveringsfarve');
    expect(() => parseSettings('{"version":2,"methods":{"engraving":{"wash":1.5}}}')).toThrow('Lavering');
  });

  it('bevarer lavering gennem serialisering og parsing', () => {
    const settings = mergeSettings({
      methods: { hatch: { wash: 0.4, washColor: 'goldInk' }, engraving: { wash: 0.45, washColor: 'gold' } },
    });
    const parsed = parseSettings(serializeSettings(settings));
    expect(parsed).toEqual(settings);
    expect(parsed.methods.hatch).toMatchObject({ wash: 0.4, washColor: 'goldInk' });
  });
});
