import { afterEach, describe, expect, it, vi } from 'vitest';
import { grainAmount, grainAt, grainFrequency, GRAIN_MAX } from './gradient-grain';
import { gradient } from './methods/svg-gradient-map';
import { gradientLut } from './palette';
import { presets } from './presets';
import { mergeSettings, parseSettings, serializeSettings } from './settings-io';
import type { SourceImage } from './types';

const source: SourceImage = {
  key: 'korn', url: '/korn.png', image: document.createElement('img'), width: 256, height: 128, dispose() {},
};

// jsdom har ingen rasterisering: erstat kun canvas-I/O og kør gradientkortets faktiske renderkode.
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

const red = (data: Uint8ClampedArray) => Array.from({ length: data.length / 4 }, (_, i) => data[i * 4]);
const mean = (values: number[]) => values.reduce((a, b) => a + b, 0) / values.length;
const spread = (values: number[]) => Math.sqrt(mean(values.map(v => (v - mean(values)) ** 2)));
const base = { global: { blend: 'normal' as const } };

describe('Gradientkortets korn', () => {
  it('giver værdier 0–1 med middel omkring 0,5, deterministisk', () => {
    const values = Array.from({ length: 4000 }, (_, i) => grainAt(i % 80 + 0.5, Math.floor(i / 80) + 0.5, 1.2));
    expect(Math.min(...values)).toBeGreaterThanOrEqual(0);
    expect(Math.max(...values)).toBeLessThanOrEqual(1);
    expect(mean(values)).toBeCloseTo(0.5, 1);
    expect(grainAt(12.5, 7.5, 1.2)).toBe(grainAt(12.5, 7.5, 1.2));
  });

  it('måles i CSS-px: dobbelt kornstørrelse giver samme korn på dobbelt afstand', () => {
    expect(grainAt(20, 14, 2.4)).toBeCloseTo(grainAt(10, 7, 1.2), 12);
    expect(grainFrequency({ grainSize: 2 })).toBeCloseTo(grainFrequency({ grainSize: 1 }) / 2, 12);
    expect(grainAmount({ grain: 1 })).toBe(GRAIN_MAX);
  });

  it('er slået fra som standard, så gradientkortet er uændret', async () => {
    const pixels = flatSource(128);
    await gradient.renderToCanvas(source, mergeSettings(base), 80, 1);
    expect(new Set(red(pixels().data)).size).toBe(1);
    expect(mergeSettings().methods.gradient).toMatchObject({ grain: 0, grainSize: 1.2 });
  });

  it('spreder en jævn flade uden at flytte dens middeltone ret meget', async () => {
    const pixels = flatSource(128);
    await gradient.renderToCanvas(source, mergeSettings(base), 80, 1);
    const plain = red(pixels().data);
    await gradient.renderToCanvas(source, mergeSettings({ ...base, methods: { gradient: { grain: 0.5 } } }), 80, 1);
    const grained = red(pixels().data);
    expect(spread(grained)).toBeGreaterThan(5);
    expect(Math.abs(mean(grained) - mean(plain))).toBeLessThan(6);
  });

  it('lader gennemsigtige områder forblive gennemsigtige', async () => {
    const pixels = flatSource(128, 0);
    await gradient.renderToCanvas(source, mergeSettings({ ...base, methods: { gradient: { grain: 1 } } }), 80, 1);
    expect(Math.max(...Array.from({ length: pixels().data.length / 4 }, (_, i) => pixels().data[i * 4 + 3]))).toBe(0);
  });

  it('har samme kornstørrelse i CSS-px ved DPR 2 (kornet følger ikke skærmens pixeltæthed)', async () => {
    const settings = mergeSettings({ ...base, methods: { gradient: { grain: 0.5 } } });
    const pixels = flatSource(128);
    await gradient.renderToCanvas(source, settings, 80, 1);
    const one = pixels();
    const atOne = one.data[(3 * one.width + 5) * 4];
    await gradient.renderToCanvas(source, settings, 80, 2);
    const two = pixels();
    // Pixel (5, 3) ved DPR 1 dækker CSS-px 5–6; ved DPR 2 er centret (5,5; 3,5) mellem fysiske pixels 10–11.
    const nearby = [two.data[(7 * two.width + 10) * 4], two.data[(7 * two.width + 11) * 4]];
    expect(Math.min(...nearby.map(v => Math.abs(v - atOne)))).toBeLessThan(12);
  });

  it('valideres og bevares gennem JSON', () => {
    const settings = mergeSettings({ methods: { gradient: { grain: 0.4, grainSize: 2 } } });
    expect(parseSettings(serializeSettings(settings)).methods.gradient).toMatchObject({ grain: 0.4, grainSize: 2 });
    expect(() => parseSettings('{"version":2,"methods":{"gradient":{"grain":1.5}}}')).toThrow(/Gradientkortets korn/);
    expect(() => parseSettings('{"version":2,"methods":{"gradient":{"grainSize":0.1}}}')).toThrow(/kornstørrelse/);
  });

  it('forvalget Årbogsfoto er neutralt (brun tone 0) med mild kontrast og let korn', () => {
    const preset = presets.find(entry => entry.title === 'Årbogsfoto');
    expect(preset?.method).toBe('gradient');
    const resolved = mergeSettings(preset?.settings).methods.gradient;
    expect(resolved).toMatchObject({ warmth: 0, contrast: 0.1, gamma: 0.9, grain: 0.35 });
  });
});

describe('Gradientkortets brune tone', () => {
  const lutFor = (gradientOverride: object) =>
    gradientLut(mergeSettings({ ...base, methods: { gradient: gradientOverride } }), 'transparent');
  const rgb = (lut: Uint8ClampedArray, i: number) => Array.from(lut.slice(i * 3, i * 3 + 3));
  // Varme som rød minus blå i en mellemtone.
  const warmthAt = (lut: Uint8ClampedArray, i: number) => rgb(lut, i)[0] - rgb(lut, i)[2];

  it('er 1 som standard, så paletten er uændret', () => {
    expect(mergeSettings().methods.gradient.warmth).toBe(1);
  });

  it('0 giver samme palet som kun blæk og papir', () => {
    expect(lutFor({ warmth: 0 })).toEqual(lutFor({ stops: [{ pos: 0, color: 'ink' }, { pos: 1, color: 'paper' }] }));
  });

  it('vokser jævnt i brunt fra 0 til 1 i mellemtonerne og rører ikke blæk og papir', () => {
    const values = [0, 0.5, 1].map(warmth => warmthAt(lutFor({ warmth }), 128));
    expect(values[0]).toBeLessThan(values[1]);
    expect(values[1]).toBeLessThan(values[2]);
    for (const i of [0, 255]) expect(rgb(lutFor({ warmth: 0.3 }), i)).toEqual(rgb(lutFor({ warmth: 1 }), i));
  });

  it('valideres i JSON', () => {
    expect(() => parseSettings('{"version":2,"methods":{"gradient":{"warmth":2}}}')).toThrow(/brune tone/);
  });
});
