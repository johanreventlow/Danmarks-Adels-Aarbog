// Slægtsnavn som helt ord til sidst i et navn (#401). Ingiftes navn er det fulde navn (»Anna Hansen«); når fødenavnet
// »Hansen« vises for sig (præsenslistens »født …«, profilens faktaliste), må det ikke stå dobbelt. Sammenligningen
// ignorerer store bogstaver og bindestregs-tegn (‐ ‑ ‒ – som -).
const normBindestreg = (s: string): string => s.replace(/[‐‑‒–]/g, '-').toLowerCase();

export function slutterPaaSlaegtsnavn(navn: string, slaegtsnavn: string): boolean {
  const s = slaegtsnavn.trim();
  return s !== '' && normBindestreg(navn.trim()).endsWith(` ${normBindestreg(s)}`);
}

// Navnet uden slægtsnavnet til sidst; står der intet andet tilbage, bevares navnet.
export function udenSlaegtsnavnTilSidst(navn: string, slaegtsnavn: string): string {
  if (!slutterPaaSlaegtsnavn(navn, slaegtsnavn)) return navn;
  const n = navn.trim();
  return n.slice(0, n.length - slaegtsnavn.trim().length).trim() || navn;
}

// To slægtsnavne er det samme navn: ens efter trim, store/små bogstaver og bindestregs-tegn. Tomt er aldrig ens.
export function sammeSlaegtsnavn(a: string, b: string): boolean {
  const x = normBindestreg(a.trim());
  return x !== '' && x === normBindestreg(b.trim());
}

// Partikelord, der aldrig må stå sidst i fornavnene (»Anna von« er ikke et fornavn) — kun med lille begyndelsesbogstav.
const PARTIKLER: ReadonlySet<string> = new Set(['von', 'van', 'de', 'du', 'da', 'di', 'af', 'zu', 'zum', 'vom', 'der', 'la', 'le', 'til']);

// #537: en ingifts navn delt i fornavne, når det ender på fødenavnet (»Anna Hansen« + »Hansen« → »Anna«).
// null = deles ikke: navnet ender ikke på fødenavnet som helt ord, intet står tilbage, eller resten ender på en partikel.
export function fornavneFoerFoedenavn(navn: string, foedenavn: string): string | null {
  if (!slutterPaaSlaegtsnavn(navn, foedenavn)) return null;
  const rest = udenSlaegtsnavnTilSidst(navn, foedenavn);
  const sidste = rest.split(/\s+/).pop() ?? '';
  return rest === navn || PARTIKLER.has(sidste) ? null : rest;
}
