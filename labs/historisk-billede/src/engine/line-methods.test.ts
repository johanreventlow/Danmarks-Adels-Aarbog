import { afterEach, describe, expect, it, vi } from 'vitest';
import { renderKey } from './cache';
import { defaultHatch } from './line-settings';
import { gradient } from './methods/svg-gradient-map';
import { color } from '../theme';
import { hexToRgb } from './color';
import { getMethod } from './registry';
import { paperHex } from './theme';
import { mergeSettings, parseSettings, serializeSettings } from './settings-io';
import type { SourceImage } from './types';

const source: SourceImage = {
  key: 'kontrol', url: '/kontrol.png', image: document.createElement('img'), width: 256, height: 128,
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

const settings = mergeSettings({ forceCpu: true, global: { ink: 'ink', blend: 'normal' } });

// Blæk og papir er temaets farver (ink på surfaceRaised): rent papir er papirets kanalværdier, fuldt blæk er blækkets.
const INK = hexToRgb(color.ink);
const PAPER = hexToRgb(color.surfaceRaised);

// Et felt pr. metode, der ændrer selve mønstret (bruges til cache-nøglen).
const patternChange = {
  hatch: { spacing: 9 }, engraving: { spacing: 9 }, woodEngraving: { spacing: 9 }, halftone: { screenPeriod: 9 },
  mezzotint: { grainSize: 3 }, lithograph: { grainSize: 3 },
} as const;

// Litografiens tonplade farver også tonefaldet (så billedet ikke skifter farve, når kornet går over i tone), så
// tonefaldet ligner kun gradientkortet, når tonpladen er slået fra. Det er den eneste tilpasning af de fælles tests.
const withoutTint: Record<string, object> = { lithograph: { tintPlate: 0 } };

describe.each(['hatch', 'engraving', 'woodEngraving', 'mezzotint', 'lithograph', 'halftone'] as const)('Canvasmetoden %s', id => {
  it('registreres som tilgængelig canvasmetode', () => {
    expect(getMethod(id)).toMatchObject({ kind: 'canvas', available: true });
  });

  it('lægger intet blæk på hvidt (rent papir i temaets papirfarve)', async () => {
    const pixels = flatSource(255);
    await getMethod(id).renderToCanvas(source, settings, 80, 1);
    expect(pixels().data.every((value, i) => i % 4 === 3 ? value === 255 : value === PAPER[i % 4])).toBe(true);
  });

  it('har høj gennemsnitlig blækdækning på sort', async () => {
    const pixels = flatSource(0);
    await getMethod(id).renderToCanvas(source, settings, 80, 1);
    const { data } = pixels();
    let ink = 0;
    for (let i = 0; i < data.length; i += 4) ink += (PAPER[0] - data[i]) / (PAPER[0] - INK[0]);
    expect(ink / (data.length / 4)).toBeGreaterThan(0.65);
  });

  it.each([0, 96])('bevarer kildealpha %s', async alpha => {
    const pixels = flatSource(50, alpha);
    await getMethod(id).renderToCanvas(source, settings, 80, 1);
    expect(pixels().data.every((value, i) => i % 4 !== 3 || value === alpha)).toBe(true);
  });

  // Hvid kilde = papir: metoden skriver 255 (neutral i multiply), så fladens farve står uændret efter blanding.
  it.each(['raised', 'ground', 'sunken'] as const)('giver neutrale papirområder i multiply på fladen %s', async background => {
    const pixels = flatSource(255);
    await getMethod(id).renderToCanvas(source, mergeSettings({ forceCpu: true, global: { background } }), 80, 1);
    const { data } = pixels();
    expect(data.every(value => value === 255)).toBe(true);
    const surface = hexToRgb(paperHex({ background }));
    for (let c = 0; c < 3; c++) expect(Math.round(data[c] * surface[c] / 255)).toBe(surface[c]);
  });

  it('rasteriserer i afrundet målbredde gange DPR og bevarer aspektforholdet', async () => {
    const pixels = flatSource(100);
    const canvas = await getMethod(id).renderToCanvas(source, settings, 81, 1.5);
    expect([canvas.width, canvas.height]).toEqual([122, 61]);
    expect([pixels().width, pixels().height]).toEqual([122, 61]);
  });

  it('bruger samme tone som gradientkortet under minimumsperioden', async () => {
    const pixels = flatSource(100);
    // Gradientkortets egen kontrast og gamma er slået fra her; de gælder kun gradientkortet selv (testen nedenfor).
    const faded = mergeSettings({
      global: { brightness: 0.1, gamma: 1.3, blend: 'multiply' },
      methods: { [id]: { minPeriodPx: 16, ...withoutTint[id] }, gradient: { contrast: 0, gamma: 1 } },
    }, settings);
    await gradient.renderToCanvas(source, faded, 80, 1);
    const expected = pixels().data.slice();
    await getMethod(id).renderToCanvas(source, faded, 80, 1);
    expect(pixels().data).toEqual(expected);
  });

  it('påvirkes ikke af gradientkortets egen kontrast og gamma under minimumsperioden', async () => {
    const pixels = flatSource(100);
    const render = async (gradientTone: { contrast: number; gamma: number }) => {
      await getMethod(id).renderToCanvas(source, mergeSettings({
        methods: { [id]: { minPeriodPx: 16, ...withoutTint[id] }, gradient: gradientTone },
      }, settings), 80, 1);
      return pixels().data.slice();
    };
    expect(await render({ contrast: 0.6, gamma: 0.5 })).toEqual(await render({ contrast: 0, gamma: 1 }));
  });

  it('lægger mønsterparametre og CPU-kontakt i cache-nøglen', () => {
    const method = getMethod(id);
    const key = renderKey(source, method, settings, 80, 1);
    expect(renderKey(source, method, mergeSettings({ forceCpu: false }, settings), 80, 1)).not.toBe(key);
    expect(renderKey(source, method, mergeSettings({ methods: { [id]: patternChange[id] } }, settings), 80, 1))
      .not.toBe(key);
  });
});

it('bevarer mønsterindstillinger og CPU-kontakt gennem JSON og udfylder øvrige standarder', () => {
  const imported = parseSettings('{"version":1,"forceCpu":true,"methods":{"hatch":{"thresholds":[0.8,0.6,0.3]},"engraving":{"ripple":0.4,"rippleCenter":[0.3,0.2]}}}');
  expect(imported.forceCpu).toBe(true);
  expect(imported.methods.hatch).toMatchObject({ spacing: defaultHatch.spacing, thresholds: [0.8, 0.6, 0.3] });
  expect(imported.methods.engraving).toMatchObject({ followForm: 0.6, ripple: 0.4, rippleCenter: [0.3, 0.2] });
  expect(parseSettings(serializeSettings(imported))).toEqual(imported);
});
