import { describe, expect, it } from 'vitest';
import { aarbogsfotoLut, aarbogsfotoTabeller, faarAarbogsfoto } from '../index';

const farver = {
  ink: '#221f1a',
  inkMuted: '#655d4f',
  inkMutedOnInverse: '#cabfa9',
  papir: '#fbf8f1',
};

describe('faarAarbogsfoto', () => {
  it.each(['portræt', 'gods', 'segl', 'medalje', 'dokument', ' Portræt ', 'foto', 'maleri', 'portraet'])(
    'giver årbogstone til %s',
    (slags) => expect(faarAarbogsfoto(slags)).toBe(true),
  );

  it.each(['våben', '', null, undefined, 'ukendt'])(
    'bevarer originalfarverne for %s',
    (slags) => expect(faarAarbogsfoto(slags)).toBe(false),
  );
});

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
