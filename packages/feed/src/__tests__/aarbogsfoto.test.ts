import { describe, expect, it } from 'vitest';
import { VAABENBLAEK, aarbogsfotoLut, aarbogsfotoTabeller } from '../index';

const farver = {
  ink: '#221f1a',
  inkMuted: '#655d4f',
  inkMutedOnInverse: '#cabfa9',
  papir: '#fbf8f1',
};

describe('årbogsfotoets palet', () => {
  it('går fra blæk til papir i 256 RGB-trin', () => {
    const lut = aarbogsfotoLut(farver);
    expect(lut).toBeInstanceOf(Uint8ClampedArray);
    expect(lut).toHaveLength(768);
    expect([...lut.slice(0, 3)]).toEqual([34, 31, 26]);
    expect([...lut.slice(-3)]).toEqual([251, 248, 241]);
  });

  it('blander mellemtonen mellem neutral og fuld palet', () => {
    const mellemtone = (brunTone?: number) => [...aarbogsfotoLut(farver, { brunTone }).slice(384, 387)];
    const neutral = mellemtone(0);
    const fuld = mellemtone(1);
    const blandet = mellemtone();
    expect(neutral).toEqual([134, 131, 125]);
    expect(fuld).toEqual([119, 110, 95]);
    expect(blandet).toEqual([128, 123, 113]);
    blandet.forEach((kanal, i) => {
      expect(kanal).toBeGreaterThan(fuld[i]);
      expect(kanal).toBeLessThan(neutral[i]);
    });
    expect(blandet[0] - blandet[2]).toBeGreaterThan(neutral[0] - neutral[2]);
  });

  it('giver tre SVG-tabeller med 256 normaliserede kanalværdier', () => {
    const tabeller = aarbogsfotoTabeller(farver);
    expect(tabeller).toHaveLength(3);
    tabeller.forEach((tabel, kanal) => {
      const trin = tabel.split(' ');
      expect(trin).toHaveLength(256);
      expect(trin.every((tal) => /^\d\.\d{6}$/.test(tal) && Number(tal) >= 0 && Number(tal) <= 1)).toBe(true);
      expect(trin[128]).toBe(([128, 123, 113][kanal] / 255).toFixed(6));
    });
  });
});

describe('små våben i blæk', () => {
  // DAA's egne farver (sort figur er mørkegrå). Regner som filtret: kurve pr. kanal, vægte og til sidst paletten.
  const lut = aarbogsfotoLut(farver);
  const { kurve, vaegte: [r, g, b, tillaeg] } = VAABENBLAEK;
  const lyshed = (hex: string) => {
    const [R, G, B] = [1, 3, 5].map((i) => {
      const x = (parseInt(hex.slice(i, i + 2), 16) / 255) * (kurve.length - 1);
      const n = Math.min(Math.floor(x), kurve.length - 2);
      return kurve[n] + (kurve[n + 1] - kurve[n]) * (x - n);
    });
    const tone = Math.min(1, Math.max(0, r * R + g * G + b * B + tillaeg));
    return lut[Math.round(tone * 255) * 3];
  };

  it('holder sort mørkest og skiller rød, blå, guld og hvid', () => {
    const toner = ['#3c3c3c', '#cf1626', '#0074b9', '#f9b132', '#ffffff'].map(lyshed);
    for (let i = 1; i < toner.length; i++) expect(toner[i] - toner[i - 1]).toBeGreaterThanOrEqual(15);
    expect(toner[4]).toBe(251); // hvid er papirets farve
  });
});
