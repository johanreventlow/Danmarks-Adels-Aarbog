import { afterEach, describe, expect, it, vi } from 'vitest';
import { color } from '../theme';
import { hexToRgb, isHex } from './color';
import { palettes } from './methods/line-renderer';
import { backgroundColor, backgroundCss, surfaceCss } from './paper';
import { gradientLut } from './palette';
import { presets } from './presets';
import { profiles } from './profiles';
import { getMethod } from './registry';
import { DEFAULT_SETTINGS, mergeSettings, serializeSettings } from './settings-io';
import {
  effectiveBlend, INK_TOKENS, inkHex, paperHex, STOP_TOKENS, stopHex, SURFACE_TOKENS, SURFACES, surfaceHex, themeHex,
  WASH_TOKENS,
} from './theme';
import type { LabSettings, SourceImage } from './types';

const inTheme = (token: string) => Object.prototype.hasOwnProperty.call(color, token);
const solid = (token: string) => isHex(color[token as keyof typeof color]);

function checkSettings(settings: LabSettings, where: string) {
  const { global, methods } = settings;
  expect(INK_TOKENS, `${where}: blæk`).toContain(global.ink);
  expect(SURFACES, `${where}: flade`).toContain(global.background);
  for (const wash of [
    methods.hatch.washColor, methods.engraving.washColor, methods.woodEngraving.washColor,
    methods.halftone.washColor, methods.mezzotint.washColor, methods.lithograph.washColor,
    methods.lithograph.tintColor,
  ]) expect(WASH_TOKENS, `${where}: lavering/tonplade`).toContain(wash);
  for (const stop of methods.gradient.stops) expect(STOP_TOKENS, `${where}: gradientstop`).toContain(stop.color);
  expect(methods.gradient.goldAccent).not.toHaveProperty('color');
  // Ingen hex nogen steder i de gemte indstillinger: kun tokennavne.
  expect(serializeSettings(settings), `${where}: hex i indstillinger`).not.toMatch(/#[0-9a-f]{3,8}\b/i);
}

describe('Temaets farver i valg, standarder og forvalg', () => {
  it('alle valgbare farver findes i temaet som #rrggbb (paper = fladens farve)', () => {
    for (const token of [...INK_TOKENS, ...WASH_TOKENS, ...STOP_TOKENS.filter(item => item !== 'paper')]) {
      expect(inTheme(token), token).toBe(true);
      expect(solid(token), token).toBe(true);
      expect(themeHex(token)).toBe(color[token]);
    }
    for (const surface of SURFACES) expect(solid(SURFACE_TOKENS[surface]), surface).toBe(true);
    expect([...INK_TOKENS]).toEqual(['ink', 'inkSecondary', 'goldInk', 'bordeaux']);
    expect([...WASH_TOKENS]).toEqual(['gold', 'goldInk', 'inkMutedOnInverse', 'surfaceSunken', 'bordeauxTint']);
    expect([...SURFACES]).toEqual(['raised', 'ground', 'sunken', 'inverse']);
  });

  it('standardindstillingerne bruger kun temaets farver', () => {
    checkSettings(DEFAULT_SETTINGS, 'standard');
    expect(DEFAULT_SETTINGS.global).toMatchObject({ ink: 'ink', background: 'raised', paperTexture: 0 });
    expect(DEFAULT_SETTINGS.methods.gradient.stops).toEqual([
      { pos: 0, color: 'ink' }, { pos: 0.4, color: 'inkMuted' }, { pos: 0.75, color: 'inkMutedOnInverse' },
      { pos: 1, color: 'paper' },
    ]);
    expect(DEFAULT_SETTINGS.methods.hatch.washColor).toBe('gold');
  });

  it('alle forvalg og profiler bruger kun temaets farver', () => {
    expect(presets.length).toBeGreaterThan(20);
    for (const preset of presets) checkSettings(mergeSettings(preset.settings), `forvalg ${preset.title}`);
    for (const [id, profile] of Object.entries(profiles)) checkSettings(mergeSettings(profile.settings), `profil ${id}`);
  });

  it('forvalget »Slægtens farve« er et gradientkort fra bordeaux mod fladen', () => {
    const family = presets.find(preset => preset.title === 'Slægtens farve');
    expect(family?.method).toBe('gradient');
    const settings = mergeSettings(family!.settings);
    expect(settings.global.ink).toBe('bordeaux');
    expect(settings.methods.gradient.stops[0]).toEqual({ pos: 0, color: 'bordeaux' });
    expect(settings.methods.gradient.stops.at(-1)).toEqual({ pos: 1, color: 'paper' });
    const lut = gradientLut(settings, 'transparent');
    expect(Array.from(lut.slice(0, 3))).toEqual(Array.from(hexToRgb(color.bordeaux)));
    expect(Array.from(lut.slice(-3))).toEqual(Array.from(hexToRgb(color.surfaceRaised)));
  });

  it('sepia-forvalgene bruger goldInk som blæk og gold som lavering', () => {
    for (const title of ['Pen og blæk — sepia', 'Kobberstik — sepia', 'Rastertryk — sepia']) {
      const settings = mergeSettings(presets.find(preset => preset.title === title)!.settings);
      expect(settings.global.ink, title).toBe('goldInk');
      expect([settings.methods.hatch, settings.methods.engraving, settings.methods.halftone].some(m => m.wash > 0 && m.washColor === 'gold'), title).toBe(true);
    }
  });
});

describe('Fladen er papirets farve', () => {
  it.each([['raised', 'surfaceRaised'], ['ground', 'surfaceGround'], ['sunken', 'surfaceSunken']] as const)(
    'papiret på %s er fladens farve', (background, token) => {
      const global = mergeSettings({ global: { background } }).global;
      expect(paperHex(global)).toBe(color[token]);
      expect(surfaceHex(background)).toBe(color[token]);
      expect(backgroundColor(global)).toBe(color[token]);
      expect(backgroundCss(global)).toEqual({ backgroundColor: color[token] });
      expect(surfaceCss(global)).toEqual({ backgroundColor: color[token] });
      expect(effectiveBlend(global)).toBe('multiply');
    },
  );

  it('blæk og gradientstop slås op i temaet; paper følger fladen', () => {
    const global = mergeSettings({ global: { ink: 'goldInk', background: 'sunken' } }).global;
    expect(inkHex(global)).toBe(color.goldInk);
    expect(stopHex('paper', global)).toBe(color.surfaceSunken);
    expect(stopHex('bordeaux', global)).toBe(color.bordeaux);
  });

  it('mørk flade: papiret er surfaceRaised, fladen er surfaceInverse og blandingen er normal', () => {
    const global = mergeSettings({ global: { background: 'inverse', blend: 'multiply' } }).global;
    expect(paperHex(global)).toBe(color.surfaceRaised);
    expect(backgroundColor(global)).toBe(color.surfaceRaised);
    expect(backgroundCss(global)).toEqual({ backgroundColor: color.surfaceRaised });
    expect(surfaceCss(global)).toEqual({ backgroundColor: color.surfaceInverse });
    expect(effectiveBlend(global)).toBe('normal');
    // Også ved normal blanding som valg.
    expect(effectiveBlend(mergeSettings({ global: { background: 'inverse', blend: 'normal' } }).global)).toBe('normal');
  });

  it('mønsterpaletten kompenseres for papiret i multiply, men ikke på mørk flade', () => {
    const raised = palettes(mergeSettings({ forceCpu: true }), 'shown').pattern;
    const inverse = palettes(mergeSettings({ forceCpu: true, global: { background: 'inverse' } }), 'shown').pattern;
    // Højlyset: multiply-kompensation giver 255; normal blanding på mørk flade giver selve det lyse papir.
    expect(Array.from(raised.slice(-3))).toEqual([255, 255, 255]);
    expect(Array.from(inverse.slice(-3))).toEqual(Array.from(hexToRgb(color.surfaceRaised)));
    expect(Array.from(inverse.slice(0, 3))).toEqual(Array.from(hexToRgb(color.ink)));
  });
});

describe('Tryk på mørk flade i metoderne', () => {
  const source: SourceImage = {
    key: 'inverse', url: '/inverse.png', image: document.createElement('img'), width: 256, height: 128, dispose() {},
  };

  function flatSource(tone: number) {
    let result: ImageData | undefined;
    vi.stubGlobal('createImageBitmap', undefined);
    vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockImplementation(function (this: HTMLCanvasElement) {
      return {
        canvas: this,
        drawImage() {},
        getImageData(_x: number, _y: number, width: number, height: number) {
          const data = new Uint8ClampedArray(width * height * 4).fill(tone);
          for (let i = 3; i < data.length; i += 4) data[i] = 255;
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

  it.each(['hatch', 'engraving', 'woodEngraving', 'halftone'] as const)(
    'metode %s: hvidt papir bliver lyst papir (surfaceRaised) på mørk flade og 255 (multiply) på lys flade', async id => {
      const paper = Array.from(hexToRgb(color.surfaceRaised));
      const read = async (background: 'raised' | 'inverse') => {
        const pixels = flatSource(255);
        await getMethod(id).renderToCanvas(source, mergeSettings({ forceCpu: true, global: { background } }), 80, 1);
        const { data } = pixels();
        return Array.from(data.slice(0, 3));
      };
      expect(await read('inverse')).toEqual(paper);
      expect(await read('raised')).toEqual([255, 255, 255]);
    },
  );
});
