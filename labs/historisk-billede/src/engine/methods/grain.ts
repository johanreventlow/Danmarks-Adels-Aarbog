// Fælles støtte til de stokastiske korn (mezzotinte og litografi).

// Et stokastisk korn har ingen periode, men en korrelationslængde. For at kunne bruge samme tonefaldsregel som
// de periodiske mønstre (patternWeight) regnes kornets »periode« som ca. tre gitterceller (lys + mørk + lys).
export const GRAIN_PERIOD = 3;

// Heltals-hash (murmur-agtig finalisering) til de CPU-only korn. hashCell i line-math.ts er kvadratisk
// (a² + b² …) og giver synlige ringe, når den bruges som fint, tæt korn; den bevares kun, hvor GLSL skal matche.
export function hash2(x: number, y: number): number {
  let h = Math.imul(x | 0, 0x27d4eb2d) ^ Math.imul((y | 0) + 0x3c6ef372, 0x165667b1);
  h = Math.imul(h ^ (h >>> 15), 0x85ebca6b);
  h = Math.imul(h ^ (h >>> 13), 0xc2b2ae35);
  return ((h ^ (h >>> 16)) >>> 0) / 4294967295;
}

// Gør en stokastisk værdi (fx summen af flere støjlag, som er klokkeformet fordelt) tilnærmet ensfordelt 0–1, så en
// tærskel t giver en blækdækning på ca. 1 − t. Fordelingen måles på et fast, deterministisk prøvenet af funktionen
// selv (kvantiltabel), så resultatet er ens ved hver rendering af samme indstillinger.
export function uniformize(sample: (x: number, y: number) => number): (value: number) => number {
  const SIDE = 72;
  const STEP = 3.713;
  const values = new Float64Array(SIDE * SIDE);
  for (let j = 0; j < SIDE; j++) {
    for (let i = 0; i < SIDE; i++) values[j * SIDE + i] = sample(i * STEP + 0.31, j * (STEP + 0.29) + 0.17);
  }
  values.sort();
  const last = values.length - 1;
  return value => {
    let low = 0;
    let high = last;
    if (value <= values[0]) return 0;
    if (value >= values[last]) return 1;
    while (high - low > 1) {
      const middle = (low + high) >> 1;
      if (values[middle] <= value) low = middle; else high = middle;
    }
    const span = values[high] - values[low];
    return (low + (span > 0 ? (value - values[low]) / span : 0)) / last;
  };
}
