import { afterEach, describe, expect, it, vi } from 'vitest';
import { color } from '../theme';
import { hexToRgb } from './color';
import { getMethod } from './registry';
import { mergeSettings, parseSettings, serializeSettings } from './settings-io';
import type { MethodId, SettingsOverride, SourceImage } from './types';

// Metodespecifikke tests for de historiske trykmetoder G–J (de fælles garantier står i line-methods.test.ts).
const source: SourceImage = {
  key: 'trykmetoder', url: '/trykmetoder.png', image: document.createElement('img'), width: 512, height: 256,
  dispose() {},
};

type Pixel = (x: number, y: number) => number;

// Blæk og papir er temaets farver (ink på surfaceRaised), ikke sort på hvidt.
const INK = hexToRgb(color.ink);
const PAPER = hexToRgb(color.surfaceRaised);
const isPaper = (value: number, i: number) => i % 4 === 3 || value === PAPER[i % 4];
const ink = (value: number) => (PAPER[0] - value) / (PAPER[0] - INK[0]);

// Alle tests tegner ved DPR 2 (200 fysiske px bredt), så mønstret står fuldt: ved DPR 1 er en periode på
// 2-3 px under tonefaldets grænse, og outputtet er mest tone.
// jsdom har ingen rasterisering. Erstat kun canvas-I/O og kør metodernes faktiske renderkode.
// `tone` er enten en flad værdi eller en funktion af (x, y).
function stubSource(tone: number | Pixel) {
  let result: ImageData | undefined;
  vi.stubGlobal('createImageBitmap', undefined);
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockImplementation(function (this: HTMLCanvasElement) {
    return {
      canvas: this,
      drawImage() {},
      getImageData(_x: number, _y: number, width: number, height: number) {
        const data = new Uint8ClampedArray(width * height * 4);
        for (let i = 0; i < width * height; i++) {
          const value = typeof tone === 'number' ? tone : tone(i % width, Math.floor(i / width));
          data.fill(value, i * 4, i * 4 + 3);
          data[i * 4 + 3] = 255;
        }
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

const base = mergeSettings({ forceCpu: true, global: { ink: 'ink', blend: 'normal' } });

async function render(id: MethodId, tone: number | Pixel, override: SettingsOverride = {}, width = 100, dpr = 2) {
  const pixels = stubSource(tone);
  await getMethod(id).renderToCanvas(source, mergeSettings(override, base), width, dpr);
  vi.restoreAllMocks();
  return pixels();
}

// Gennemsnitlig blækdækning (sort blæk på hvidt papir, normal blanding), valgfrit over en delmængde af pixel.
function coverage({ data, width }: ImageData, inside: (x: number, y: number) => boolean = () => true) {
  let sum = 0;
  let count = 0;
  for (let i = 0; i < data.length; i += 4) {
    const index = i / 4;
    if (!inside(index % width, Math.floor(index / width))) continue;
    sum += ink(data[i]);
    count++;
  }
  return sum / count;
}

describe('H · Mezzotinte', () => {
  const tones = [25, 80, 130, 180, 225];

  it('har faldende blækdækning med stigende lys', async () => {
    const values: number[] = [];
    for (const tone of tones) values.push(coverage(await render('mezzotint', tone)));
    for (let i = 1; i < values.length; i++) expect(values[i]).toBeLessThan(values[i - 1]);
  });

  it('har dækning i nærheden af 1 − lys (ensfordelt korn) uden dybdekurve', async () => {
    const result = await render('mezzotint', 128, { methods: { mezzotint: { shadowDepth: 0 } } });
    expect(Math.abs(coverage(result) - (1 - 128 / 255))).toBeLessThan(0.1);
  });

  it('har intet periodisk mønster: autokorrelationen ved én periode er lav', async () => {
    const { data, width, height } = await render('mezzotint', 128);
    const period = Math.round(3 * 1.1 * 2);
    let near = 0;
    let far = 0;
    let variance = 0;
    const mean = coverage({ data, width, height } as ImageData);
    for (let row = 0; row < height; row++) {
      for (let col = 0; col + period < width; col++) {
        const a = ink(data[(row * width + col) * 4]) - mean;
        near += a * (ink(data[(row * width + col + 1) * 4]) - mean);
        far += a * (ink(data[(row * width + col + period) * 4]) - mean);
        variance += a * a;
      }
    }
    expect(Math.abs(far / variance)).toBeLessThan(0.25);
    // Kornet har dog en kort korrelationslængde (det er ikke hvid støj).
    expect(near / variance).toBeGreaterThan(far / variance);
  });

  it('er deterministisk og afhænger af antallet af vuggeretninger', async () => {
    const a = (await render('mezzotint', 128)).data.slice();
    const b = (await render('mezzotint', 128)).data.slice();
    const one = (await render('mezzotint', 128, { methods: { mezzotint: { rockerAngles: 1 } } })).data.slice();
    expect(b).toEqual(a);
    expect(one).not.toEqual(a);
  });

  it('afviser et ikke-helt antal vuggeretninger med dansk tekst', () => {
    expect(() => parseSettings('{"version":1,"methods":{"mezzotint":{"rockerAngles":2.5}}}'))
      .toThrow('Antal vuggeretninger skal være et helt tal.');
    const settings = mergeSettings({ methods: { mezzotint: { rockerAngles: 4, softness: 0.6, wash: 0.2 } } });
    expect(parseSettings(serializeSettings(settings))).toEqual(settings);
  });
});

describe('I · Litografi', () => {
  const stone = (override: object = {}): SettingsOverride => ({ methods: { lithograph: override } });
  const mean = ({ data }: ImageData, channel: number) => {
    let sum = 0;
    for (let i = channel; i < data.length; i += 4) sum += data[i];
    return sum / (data.length / 4);
  };

  it('farver mellemtoner med tonpladen, men lader højlys stå papirhvide', async () => {
    const plain = await render('lithograph', 150, stone({ tintPlate: 0 }));
    const tinted = await render('lithograph', 150, stone({ tintPlate: 0.8 }));
    // Temaets blæk og papir er selv varme (R > B); tonpladen gør blå svagere end rød ud over det.
    expect(mean(tinted, 0) - mean(tinted, 2)).toBeGreaterThan(mean(plain, 0) - mean(plain, 2) + 3);
    expect(mean(tinted, 0)).toBeLessThan(mean(plain, 0) + 0.5);

    const highlights = await render('lithograph', 250, stone({ tintPlate: 1 }));
    expect(highlights.data.every(isPaper)).toBe(true);
  });

  it('har faldende blækdækning med stigende lys', async () => {
    const values: number[] = [];
    for (const tone of [20, 70, 120, 170, 215]) values.push(coverage(await render('lithograph', tone, stone({ tintPlate: 0 }))));
    for (let i = 1; i < values.length; i++) expect(values[i]).toBeLessThan(values[i - 1]);
  });

  it('får kridtstrøget til at ændre billedet, men ikke gennemsnitsdækningen væsentligt', async () => {
    const none = await render('lithograph', 128, stone({ tintPlate: 0, strokeAmount: 0 }));
    const strong = await render('lithograph', 128, stone({ tintPlate: 0, strokeAmount: 1 }));
    expect(strong.data).not.toEqual(none.data);
    expect(Math.abs(coverage(strong) - coverage(none))).toBeLessThan(0.1);
  });

  it('afviser en ugyldig tonpladefarve med dansk tekst og bevarer indstillinger gennem JSON', () => {
    expect(() => parseSettings('{"version":1,"methods":{"lithograph":{"tintColor":"gul"}}}'))
      .toThrow('Tonpladens farve skal være en af temaets farver: gold, goldInk, inkMutedOnInverse, surfaceSunken, bordeauxTint.');
    const settings = mergeSettings(stone({ tintPlate: 0.6, tintColor: 'bordeauxTint', strokeAngle: -20 }));
    expect(parseSettings(serializeSettings(settings))).toEqual(settings);
    expect(parseSettings('{"version":1}').methods.lithograph).toMatchObject({ tintPlate: 0.5, tintColor: 'surfaceSunken' });
  });
});

describe('J · Rastertryk', () => {
  const screen = (override: object = {}): SettingsOverride => ({ methods: { halftone: { dotGain: 0, ...override } } });

  it.each([30, 70, 128, 180, 225])('har dækning omkring 1 − lys på en jævn flade (grå %s, ingen dot gain)', async grey => {
    const result = await render('halftone', grey, screen(), 160, 2);
    expect(Math.abs(coverage(result) - (1 - grey / 255))).toBeLessThan(0.08);
  });

  it.each(['kæde', 'linje'] as const)('holder dækningen for prikformen %s', async dotShape => {
    const result = await render('halftone', 128, screen({ dotShape }), 160, 2);
    expect(Math.abs(coverage(result) - (1 - 128 / 255))).toBeLessThan(0.08);
  });

  it('ændrer billedet med prikformen', async () => {
    const round = (await render('halftone', 128, screen({ dotShape: 'rund' }))).data.slice();
    const chain = (await render('halftone', 128, screen({ dotShape: 'kæde' }))).data.slice();
    const line = (await render('halftone', 128, screen({ dotShape: 'linje' }))).data.slice();
    expect(chain).not.toEqual(round);
    expect(line).not.toEqual(round);
    expect(line).not.toEqual(chain);
  });

  it('gør mellemtoner mørkere med dot gain', async () => {
    const plain = coverage(await render('halftone', 128, screen()));
    const gained = coverage(await render('halftone', 128, screen({ dotGain: 0.25 })));
    expect(gained).toBeGreaterThan(plain + 0.1);
  });

  it('afviser en ugyldig prikform med dansk tekst og bevarer gyldige gennem JSON', () => {
    expect(() => parseSettings('{"version":1,"methods":{"halftone":{"dotShape":"firkant"}}}'))
      .toThrow('Prikform skal være en af værdierne rund, kæde, linje.');
    const settings = mergeSettings({ methods: { halftone: { dotShape: 'kæde', screenPeriod: 3.5, wash: 0.3 } } });
    expect(parseSettings(serializeSettings(settings))).toEqual(settings);
    expect(parseSettings('{"version":1}').methods.halftone).toMatchObject({ dotShape: 'rund', screenAngle: 45 });
  });
});

describe('G · Træstik', () => {
  const wood = (override: object = {}): SettingsOverride => ({ methods: { woodEngraving: override } });

  it('giver bredere hvide snit (mindre blækdækning) på lysere flader', async () => {
    const dark = coverage(await render('woodEngraving', 70));
    const middle = coverage(await render('woodEngraving', 140));
    const light = coverage(await render('woodEngraving', 205));
    expect(dark).toBeGreaterThan(middle);
    expect(middle).toBeGreaterThan(light);
  });

  it('går over i rent papir over hvidtærsklen', async () => {
    const { data } = await render('woodEngraving', 240, wood({ whiteThreshold: 0.8 }));
    expect(data.every(isPaper)).toBe(true);
  });

  it('holder kanter mere sorte, når edgeHold øges', async () => {
    // Lys flade med et mørkt bånd: kanterne ligger omkring x = 100.
    const edge = (x: number) => x < 100 ? 235 : 150;
    const near = (x: number) => Math.abs(x - 100) < 6;
    const free = coverage(await render('woodEngraving', edge, wood({ edgeHold: 0, whiteThreshold: 1 })), near);
    const held = coverage(await render('woodEngraving', edge, wood({ edgeHold: 1, whiteThreshold: 1 })), near);
    expect(held).toBeGreaterThan(free);
  });

  it('bevarer indstillinger gennem JSON og afviser ugyldige værdier på dansk', () => {
    const settings = mergeSettings(wood({ maxCut: 0.6, edgeHold: 0.2, wash: 0.3, washColor: 'goldInk' }));
    expect(parseSettings(serializeSettings(settings))).toEqual(settings);
    expect(parseSettings('{"version":1}').methods.woodEngraving).toMatchObject({ spacing: 2.4, maxCut: 0.8 });
    expect(() => parseSettings('{"version":1,"methods":{"woodEngraving":{"edgeHold":2}}}'))
      .toThrow('Hold konturer sorte skal være et tal mellem 0 og 1.');
  });
});
