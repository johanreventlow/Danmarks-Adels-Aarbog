import { describe, expect, it } from 'vitest';
import { aarbogsfotoLut } from '../aarbogsfoto';
import { aarbogsfotoKaede, type AarbogsfotoKaede, type AarbogsfotoPlatform } from '../aarbogsfotoMobil';

const farver = { ink: '#221f1a', inkMuted: '#655d4f', inkMutedOnInverse: '#cabfa9', papir: '#fbf8f1' };
const lut = aarbogsfotoLut(farver);
const kanaler = [0, 1, 2];
const dek = (v: number) => v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
const enk = (v: number) => v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055;

function simulering(kaede: AarbogsfotoKaede, platform: AarbogsfotoPlatform, heltal = platform === 'android') {
  const maks = heltal ? 255 : 1;
  const klem = (v: number) => Math.min(maks, Math.max(0, v));
  const traef = heltal ? Math.round : (v: number) => v;
  const matrix = (tal: string) => {
    const m = tal.split(' ').map(Number);
    return (rgb: number[]) => kanaler.map((kanal) => {
      const start = kanal * 5;
      return rgb.reduce((sum, v, k) => sum + v * m[start + k], maks * m[start + 4]);
    });
  };
  const k1 = heltal || platform === 'ios' ? kaede.k1 : 1;
  const [luma, trin1, trin2, slut] = [kaede.luma, kaede.s1, kaede.s2, kaede.slut].map(matrix);
  const matriceVirkning = (rgb: number[]) => rgb.map((v) => klem(traef(v)));

  return (input: number) => {
    const l = matriceVirkning(luma([input, input, input]));
    const gang = (s: number[]) => s.map((v, k) => {
      const produkt = k1 * l[k] * v;
      return heltal ? Math.trunc(produkt) : produkt;
    });
    const s1 = trin1(l);
    const m1 = gang(matriceVirkning(s1));
    const s2 = trin2(m1.map(klem));
    const m2 = gang(matriceVirkning(s2));
    return { mellem: [...s1, ...m1, ...s2, ...m2], slut: matriceVirkning(slut(m2.map(klem))) };
  };
}

describe.each<AarbogsfotoPlatform>(['android', 'ios'])('Årbogsfoto på %s', (platform) => {
  const kaede = aarbogsfotoKaede(farver, platform);
  const telefon = simulering(kaede, platform);
  const pixel = (i: number) => platform === 'android'
    ? telefon(i).slut
    : telefon(dek(i / 255)).slut.map((v) => Math.round(255 * enk(v)));

  it('ligger tæt på webtabellen over hele gråskalaen', () => {
    const afvigelser = Array.from({ length: 256 }, (_, i) =>
      pixel(i).map((v, c) => Math.abs(v - lut[i * 3 + c])),
    ).flat();
    const gennemsnit = afvigelser.reduce((sum, v) => sum + v, 0) / afvigelser.length;
    const maksimum = Math.max(...afvigelser);
    // Målt i 8 bit med platformenes afrunding: Android 2,040 / 10, iOS 2,111 / 11.
    console.info(`${platform} – gns. ${gennemsnit.toFixed(3)}, maks. ${maksimum} trin`);
    expect(gennemsnit).toBeLessThanOrEqual(3);
    expect(maksimum).toBeLessThanOrEqual(12);
  });

  it('rammer papirfarven inden for ét trin og blækket inden for ti', () => {
    for (const [graa, tolerance] of [[255, 1], [0, 10]]) {
      pixel(graa).forEach((v, c) => expect(Math.abs(v - lut[graa * 3 + c])).toBeLessThanOrEqual(tolerance));
    }
  });

  it('holder mellemtrinnene i det normaliserede interval før klemning', () => {
    const normaliseret = simulering(kaede, platform, false);
    // Mål også mellem de 201 gitterpunkter, der bruges til at bygge kæden.
    for (let i = 0; i <= 2000; i++) {
      for (const v of normaliseret(i / 2000).mellem) {
        expect(v).toBeGreaterThanOrEqual(-1e-10);
        expect(v).toBeLessThanOrEqual(1 + 1e-10);
      }
    }
  });

  it('lader alfa passere gennem luma og slut og gør multiplikatorerne uigennemsigtige', () => {
    const alfa = (matrix: string) => matrix.split(' ').map(Number).slice(15);
    expect(alfa(kaede.luma)).toEqual([0, 0, 0, 1, 0]);
    expect(alfa(kaede.slut)).toEqual([0, 0, 0, 1, 0]);
    expect(alfa(kaede.s1)).toEqual([0, 0, 0, 0, 1]);
    expect(alfa(kaede.s2)).toEqual([0, 0, 0, 0, 1]);
  });

  it('bruger den native skala for arithmetic', () => {
    expect(kaede.k1).toBe(platform === 'ios' ? 1 : 1 / 255);
  });
});

it('afviser en omvendt sort-hvid palet, som kræver forskydning i arithmetic', () => {
  expect(() => aarbogsfotoKaede({
    ink: '#ffffff', inkMuted: '#999999', inkMutedOnInverse: '#404040', papir: '#000000',
  }, 'android')).toThrow(/kan ikke bevare alfa/);
});
