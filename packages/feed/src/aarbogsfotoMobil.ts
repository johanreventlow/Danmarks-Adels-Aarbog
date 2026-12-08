import { aarbogsfotoLut, type Farver } from './aarbogsfoto';

export type AarbogsfotoPlatform = 'android' | 'ios';
export type AarbogsfotoKaede = {
  luma: string;
  s1: string;
  s2: string;
  slut: string;
  k1: number;
};

const kanaler = [0, 1, 2];
const alfaIgennem = [0, 0, 0, 1, 0];
const alfaUigennemsigtig = [0, 0, 0, 0, 1];
const matrix = (raekker: number[][]) => raekker.flat().map((tal) => tal.toFixed(12)).join(' ');
const lumaRaekke = [0.2126, 0.7152, 0.0722, 0, 0];
const luma = matrix([...kanaler.map(() => lumaRaekke), alfaIgennem]);

const tilLineaer = (v: number) => v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;

function tilpasKurve(x: number[], y: number[]) {
  // Normal-ligninger for basis x^j − 1. Derved passer den lyse ende præcis.
  const papir = y[255];
  const ligninger = kanaler.map(() => [0, 0, 0, 0]);
  for (let i = 0; i < x.length; i++) {
    const basis = kanaler.map((j) => x[i] ** (j + 1) - 1);
    for (const j of kanaler) {
      for (const k of kanaler) ligninger[j][k] += basis[j] * basis[k];
      ligninger[j][3] += basis[j] * (y[i] - papir);
    }
  }

  // Gauss-elimination. Den faste basis giver en positiv definit matrix.
  for (const j of kanaler) {
    const pivot = ligninger[j][j];
    ligninger[j] = ligninger[j].map((tal) => tal / pivot);
    for (const k of kanaler) {
      if (k === j) continue;
      const faktor = ligninger[k][j];
      ligninger[k] = ligninger[k].map((tal, i) => tal - faktor * ligninger[j][i]);
    }
  }
  const [p1, p2, p3] = ligninger.map((raekke) => raekke[3]);
  return { p0: papir - p1 - p2 - p3, p1, p2, p3 };
}

function skala(rest: (l: number) => number, trin: number, kanal: number, ekstremum?: number): number {
  const proevepunkter = Array.from({ length: 201 }, (_, i) => i / 200);
  // Den kvadratiske rest i trin 2 kan toppe mellem to gitterpunkter.
  if (ekstremum !== undefined && ekstremum > 0 && ekstremum < 1) proevepunkter.push(ekstremum);
  let maksimum = 0;
  for (const l of proevepunkter) {
    const r = rest(l);
    const produkt = l * r;
    if (!Number.isFinite(r) || r < 0 || produkt < 0) {
      throw new Error(`Årbogsfoto kan ikke bevare alfa med denne palet i trin ${trin}, kanal ${kanal + 1}: kurven kræver en forskydning i arithmetic.`);
    }
    maksimum = Math.max(maksimum, r, produkt);
  }
  return maksimum || 1;
}

export function aarbogsfotoKaede(farver: Farver, platform: AarbogsfotoPlatform): AarbogsfotoKaede {
  // iPhone-tallene afhænger af CoreImages lineære arbejdsrum.
  const iFarverum = (v: number) => platform === 'ios' ? tilLineaer(v / 255) : v / 255;
  const lut = aarbogsfotoLut(farver);
  const x = Array.from({ length: 256 }, (_, i) => iFarverum(i));
  const kurver = kanaler.map((kanal) => {
    const { p0, p1, p2, p3 } = tilpasKurve(x, x.map((_, i) => iFarverum(lut[i * 3 + kanal])));
    const r1 = (l: number) => p2 + p3 * l;
    const g1 = skala(r1, 1, kanal);
    const ekstremum = p3 === 0 ? undefined : -p2 / (2 * p3);
    const g2 = skala((l) => p1 + l * r1(l), 2, kanal, ekstremum);
    return { p0, p1, p2, p3, g1, g2 };
  });
  const diagonal = (kanal: number, vaerdi: number, forskydning: number) =>
    [...kanaler.map((k) => k === kanal ? vaerdi : 0), 0, forskydning];

  return {
    luma,
    s1: matrix([...kurver.map(({ p2, p3, g1 }) => [p3 / g1, 0, 0, 0, p2 / g1]), alfaUigennemsigtig]),
    s2: matrix([...kurver.map(({ p1, g1, g2 }, c) => diagonal(c, g1 / g2, p1 / g2)), alfaUigennemsigtig]),
    slut: matrix([...kurver.map(({ p0, g2 }, c) => diagonal(c, g2, p0)), alfaIgennem]),
    // Androids FeCompositeView.java i react-native-svg 15.15.4 afviger fra SVG-standarden:
    // arithmetic multiplicerer kanalerne i 0–255. Genafprøv både dette og CoreImages
    // arbejdsrum på telefonerne ved opdatering af biblioteket.
    k1: platform === 'android' ? 1 / 255 : 1,
  };
}
