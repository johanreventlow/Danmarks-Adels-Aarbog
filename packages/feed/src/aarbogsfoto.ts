// Alle feedets billeder får årbogstonen, også våben (projektejerens valg 7/12: ét samlet udtryk i feedet).
// Originalfarverne ses i lightboxen.

// Forvalget »Årbogsfoto« fra billedlaboratoriet (labs/historisk-billede): gradientkort med standardpaletten,
// brun tone 0,4, kontrast 0,1, gamma 0,9 og korn 0,35. Ændres tonen dér, skal tallene her følge med.
export const AARBOGSFOTO = {
  kontrast: 0.1,
  gamma: 0.9,
  brunTone: 0.4,
  stop: [0, 0.4, 0.75, 1],
  korn: 0.35,
  kornstoerrelse: 1.2,
} as const;

// Korn lægges på lysheden før paletten som l' = l + styrke · (2n − 1).
// Frekvensen er feTurbulence baseFrequency pr. CSS-pixel.
export const AARBOGSFOTO_KORN = {
  styrke: 0.3 * AARBOGSFOTO.korn,
  frekvens: 0.5 / AARBOGSFOTO.kornstoerrelse,
};

// Små våben i samme blæk (projektejeren 2027-01-01). Med almindelig lysstyrke bliver rød, blå og sort næsten ens, og DAA tegner
// sorte figurer mørkegrå (#3c3c3c), altså lysere end rød. Kurven (ni trin fra 0 til 1, pr. kanal) gør derfor først de mørke
// toner mørkere; vægtene (R, G, B, tillæg) giver så rækkefølgen sort < rød < blå < guld < hvid.
export const VAABENBLAEK = {
  kurve: [0, 0.015, 0.045, 0.25, 0.44, 0.59, 0.73, 0.87, 1],
  vaegte: [0.17, 0.62, 0.1, 0.15],
} as const;

export type Farver = { ink: string; inkMuted: string; inkMutedOnInverse: string; papir: string };
type RGB = [number, number, number];
type Farvestop = readonly [position: number, farve: RGB];

const clamp = (l: number) => Math.min(1, Math.max(0, l));
const tilRgb = (hex: string): RGB => [
  parseInt(hex.slice(1, 3), 16),
  parseInt(hex.slice(3, 5), 16),
  parseInt(hex.slice(5, 7), 16),
];

function palet(stop: readonly Farvestop[], toner: readonly number[]): Uint8ClampedArray {
  const rgb = new Uint8ClampedArray(768);
  let hoejre = 0;
  for (let i = 0; i < toner.length; i++) {
    const t = toner[i];
    while (hoejre < stop.length - 1 && t > stop[hoejre][0]) hoejre++;
    while (hoejre > 0 && t < stop[hoejre - 1][0]) hoejre--;
    const [hi, slut] = stop[hoejre];
    const [lo, start] = stop[Math.max(0, hoejre - 1)];
    const f = hi === lo ? 0 : clamp((t - lo) / (hi - lo));
    for (let kanal = 0; kanal < 3; kanal++) {
      rgb[i * 3 + kanal] = start[kanal] + (slut[kanal] - start[kanal]) * f;
    }
  }
  return rgb;
}

export function aarbogsfotoLut(
  farver: Farver,
  { brunTone = AARBOGSFOTO.brunTone }: { brunTone?: number } = {},
): Uint8ClampedArray {
  const { gamma, kontrast, stop } = AARBOGSFOTO;
  const toner = Array.from({ length: 256 }, (_, i) =>
    clamp((clamp(i / 255) ** (1 / gamma) - 0.5) * (1 + kontrast) + 0.5),
  );
  const blaek = tilRgb(farver.ink);
  const papir = tilRgb(farver.papir);
  const fuld = palet([
    [stop[0], blaek],
    [stop[1], tilRgb(farver.inkMuted)],
    [stop[2], tilRgb(farver.inkMutedOnInverse)],
    [stop[3], papir],
  ], toner);
  const neutral = palet([[stop[0], blaek], [stop[3], papir]], toner);
  return neutral.map((vaerdi, k) => Math.round(vaerdi + (fuld[k] - vaerdi) * brunTone));
}

export function aarbogsfotoTabeller(farver: Farver): [string, string, string] {
  const lut = aarbogsfotoLut(farver);
  const tabel = (kanal: number) =>
    Array.from({ length: 256 }, (_, i) => (lut[i * 3 + kanal] / 255).toFixed(6)).join(' ');
  return [tabel(0), tabel(1), tabel(2)];
}
