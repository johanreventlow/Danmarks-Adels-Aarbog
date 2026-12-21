// Placering af boksen ved klik på et sted (kort spor 4): ren funktion, så den kan testes uden kort.
export const BOKS_BREDDE = 260;
const BOKS_HOEJDE = 240; // skøn til valget over/under seglet; boksen ruller ved mere indhold
const RAND = 8;
const AFSTAND = 20;

export type BoksPlacering = { venstre: number; top?: number; bund?: number; maxHoejde?: number };

/** x/y = seglets position i containeren; bredde/hoejde = containerens størrelse (0 = ukendt). */
export function kortBoksPlacering(x: number, y: number, bredde: number, hoejde: number): BoksPlacering {
  const venstre = bredde > 0
    ? Math.min(Math.max(x - BOKS_BREDDE / 2, RAND), Math.max(RAND, bredde - BOKS_BREDDE - RAND))
    : x - BOKS_BREDDE / 2;
  if (hoejde <= 0) return { venstre, top: y + AFSTAND };
  const topUnder = Math.max(RAND, y + AFSTAND);
  const pladsUnder = Math.max(0, hoejde - topUnder - RAND);
  // Bundforankring: ligger seglet under kortets underkant, rykker boksen op, så pladsen over regnes fra den.
  const bund = Math.max(RAND, hoejde - y + AFSTAND);
  const pladsOver = Math.max(0, hoejde - bund - RAND);
  // Under seglet, hvis der er plads til hele boksen; ellers over, hvis der er; ellers den side med mest plads.
  const under = pladsUnder >= BOKS_HOEJDE || (pladsOver < BOKS_HOEJDE && pladsUnder >= pladsOver);
  // maxHoejde er præcis den ledige plads (intet gulv): en lav boks, der ruller, er bedre end en, der ryger ud over kanten.
  if (under) return { venstre, top: topUnder, maxHoejde: pladsUnder };
  return { venstre, bund, maxHoejde: pladsOver };
}
