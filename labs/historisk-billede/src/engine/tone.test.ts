import { describe, expect, it } from 'vitest';
import { applyInkIntensity, applyTone, buildToneLut } from './tone';

describe('Toneregulering', () => {
  it('bevarer luminansen med neutrale parametre', () => {
    const tone = { gamma: 1, brightness: 0, contrast: 0 };
    expect(applyTone(0.3, tone)).toBeCloseTo(0.3);
    const lut = buildToneLut(tone);
    expect(lut).toHaveLength(256);
    for (let i = 0; i < 256; i++) expect(lut[i]).toBeCloseTo(i / 255, 12);
  });

  it('bruger gamma, kontrast om midten og lysstyrke i denne rækkefølge', () => {
    const tone = { gamma: 2, brightness: 0.1, contrast: 0.5 };
    expect(applyTone(0.36, tone)).toBeCloseTo(0.75);
    expect(applyTone(1, tone)).toBe(1);
    expect(applyTone(0, { ...tone, brightness: -0.5 })).toBe(0);
    expect(applyTone(0.3, { gamma: 1, contrast: -1, brightness: 0 })).toBe(0.5);
  });

  it('skalerer blækdækningen og bevarer højlyset', () => {
    expect(applyInkIntensity(0.5, 1.2)).toBeCloseTo(0.4);
    expect(applyInkIntensity(0.3, 0)).toBe(1);
    expect(applyInkIntensity(1, 1.5)).toBe(1);
  });
});
