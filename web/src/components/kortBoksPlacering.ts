// Placering af boksen ved klik på et sted (kort spor 4): ren funktion, så den kan testes uden kort.
export const BOKS_BREDDE = 260;
const BOKS_HOEJDE = 240; // skøn til valget over/under seglet; boksen ruller ved mere indhold
const MIN_HOEJDE = 80; // aldrig mindre end et par rækker, selv i et meget lille kort
const RAND = 8;
const AFSTAND = 20;

export type BoksPlacering = { venstre: number; top?: number; bund?: number; maxHoejde?: number };

/** x/y = seglets position i containeren; bredde/hoejde = containerens størrelse (0 = ukendt). */
export function kortBoksPlacering(x: number, y: number, bredde: number, hoejde: number): BoksPlacering {
  const venstre = bredde > 0
    ? Math.min(Math.max(x - BOKS_BREDDE / 2, RAND), Math.max(RAND, bredde - BOKS_BREDDE - RAND))
    : x - BOKS_BREDDE / 2;
  if (hoejde <= 0) return { venstre, top: y + AFSTAND };
  const over = y + AFSTAND + BOKS_HOEJDE > hoejde;
  if (!over) {
    const top = Math.max(RAND, y + AFSTAND);
    return { venstre, top, maxHoejde: Math.max(MIN_HOEJDE, hoejde - top - RAND) };
  }
  return {
    venstre,
    bund: Math.max(RAND, hoejde - y + AFSTAND),
    maxHoejde: Math.max(MIN_HOEJDE, y - AFSTAND - RAND),
  };
}
