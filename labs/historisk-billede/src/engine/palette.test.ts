import { describe, expect, it } from 'vitest';
import { hexToRgb } from './color';
import { buildLut, compensateForMultiply, gradientLut, sampleLut, toTableValues } from './palette';
import { DEFAULT_SETTINGS, mergeSettings } from './settings-io';

const grayscale = [{ pos: 0, color: '#000000' }, { pos: 1, color: '#ffffff' }];
const entry = (lut: Uint8ClampedArray, index: number) => Array.from(lut.slice(index * 3, index * 3 + 3));

describe('Gradientpaletten', () => {
  it('sorterer stoppene og interpolerer de gamma-kodede sRGB-kanaler', () => {
    const lut = buildLut([
      { pos: 1, color: '#ffffff' }, { pos: 0.2, color: '#400000' }, { pos: 0, color: '#000000' },
    ]);
    expect(lut).toBeInstanceOf(Uint8ClampedArray);
    expect(lut).toHaveLength(256 * 3);
    expect(entry(lut, 0)).toEqual([0, 0, 0]);
    expect(entry(lut, 51)).toEqual([64, 0, 0]);
    expect(entry(lut, 153)).toEqual([160, 127, 127]);
    expect(entry(lut, 255)).toEqual([255, 255, 255]);
  });

  it('placerer guld ved guldstoppet, med blød lokal overgang', () => {
    const plain = buildLut(grayscale);
    const gold = buildLut(grayscale, {
      goldAccent: { enabled: true, pos: 153 / 255, width: 0.4, color: '#b9a06a' },
    });
    expect(entry(gold, 102)).toEqual(entry(plain, 102));
    expect(entry(gold, 204)).toEqual(entry(plain, 204));
    expect(entry(gold, 153)).toEqual([185, 160, 106]);
    expect(gold[130 * 3]).toBeGreaterThan(plain[130 * 3]);
    expect(gold[130 * 3]).toBeLessThan(185);
  });

  it('forskyder toner før paletten og leverer jævnt fordelte SVG-værdier', () => {
    const lut = buildLut(grayscale, { toneBias: 1 });
    expect(entry(lut, 128)).toEqual([64, 64, 64]);
    expect(toTableValues(lut, 0).split(' ')).toHaveLength(256);
    const short = toTableValues(lut, 0, 3).split(' ').map(Number);
    expect(short[0]).toBe(0);
    expect(short[1]).toBeCloseTo(sampleLut(lut, 0.5, 0) / 255, 5);
    expect(short[2]).toBe(1);
  });

  it('gendanner paletten over papir inden for ±2 og gør højlyset hvidt', () => {
    const { paper } = DEFAULT_SETTINGS.global;
    const base = buildLut(DEFAULT_SETTINGS.methods.gradient.stops);
    const compensated = compensateForMultiply(base, paper);
    const rgb = hexToRgb(paper);
    for (let i = 0; i < base.length; i++) {
      const shown = Math.round(compensated[i] * rgb[i % 3] / 255);
      expect(Math.abs(shown - base[i])).toBeLessThanOrEqual(2);
    }
    expect(entry(compensated, 255)).toEqual([255, 255, 255]);
    expect(gradientLut(DEFAULT_SETTINGS)).toEqual(compensated);
    expect(gradientLut(DEFAULT_SETTINGS, 'transparent')).toEqual(base);
    expect(gradientLut(mergeSettings({ global: { blend: 'normal' } }))).toEqual(base);
    expect(gradientLut(mergeSettings({ global: { background: 'white' } }))).toEqual(base);
  });
});
