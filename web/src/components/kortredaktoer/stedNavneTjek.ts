// Steder (redaktion): ren logik til stednavne fra importen, som ofte er snavsede (»i Kbhvn.«, »Adelgade s.st.«,
// »Kiel, 86 Aar«). mistaenkeligeNavn giver årsagerne til, at et navn ser mistænkeligt ud; kerneord giver det ord, man
// kan lede efter i bogens tekst. kerneord spejler SQL-funktionen private.sted_kerneord (schema.sql) — ret dem sammen.

// Foranstillet præposition i bogens stil (efterfulgt af mellemrum).
const PRAEPOSITION = /^(bisat fra|dbt\. i|ved|i|paa|på|fra|nær|under)\s+/i;
const RELATIV = /(^|\s)(s\.st\.|smst\.|samme sted)(?=$|[\s,;)])/i;
// Tjekket kræver lille forbogstav: »Ved Stranden« og »Under Uret« er egennavne, ikke bogens »ved Testby«.
const PRAEPOSITION_TJEK = /^(bisat fra|dbt\. i|ved|i|paa|på|fra|nær|under)\s+/;
// Et ord på højst seks bogstaver med punktum (K., S., Kbhvn.) — faste dele af stednavne (St., Kgs., Nr., Sdr. …) er undtaget.
const FORKORTELSE = /^\p{L}{1,6}\.$/u;
const UNDTAGNE_FORKORTELSER = new Set(['st.', 'skt.', 'sct.', 'kgs.', 'nr.', 'sdr.', 'ndr.', 'gl.', 'vestr.', 'østr.', 'øster.']);
const MAX_LAENGDE = 35;

export function mistaenkeligeNavn(navn: string): string[] {
  const n = navn.trim();
  const aarsager: string[] = [];
  if (RELATIV.test(n)) aarsager.push('relativ henvisning');
  if (PRAEPOSITION_TJEK.test(n)) aarsager.push('præposition forrest');
  if (/\d/.test(n)) aarsager.push('tal');
  if (/[();]/.test(n)) aarsager.push('parentes eller semikolon');
  if (/^\p{Ll}/u.test(n)) aarsager.push('lille forbogstav');
  if (n.length > MAX_LAENGDE) aarsager.push('langt navn');
  const ord = n.split(/\s+/).map((o) => o.replace(/[,;()]+$/, '').replace(/^[(]+/, ''));
  if (ord.some((o) => FORKORTELSE.test(o) && !UNDTAGNE_FORKORTELSER.has(o.toLowerCase()))) aarsager.push('forkortelse');
  return aarsager;
}

// Navnet uden foranstillet præposition, skåret ved første komma, semikolon eller parentes og uden efterstillet
// »s.st.«/»smst.«. Under tre tegn: null (for kort til et meningsfuldt tekstopslag).
export function kerneord(navn: string): string | null {
  let k = navn.trim().replace(PRAEPOSITION, '');
  k = k.split(',')[0].split(';')[0].split('(')[0];
  k = k.replace(/\s+(s\.st\.|smst\.)\s*$/i, '').trim();
  return k.length < 3 ? null : k;
}

// Spejler private.er_relativ_ordlyd i SQL med samme blanktegn ved markørerne.
const RELATIV_ORDLYD = /(^|[ \t\n\r\f\v(,])(s\.[ \t\n\r\f\v]?st\.|smst\.|s\.[ \t\n\r\f\v]?m\.|s\.[ \t\n\r\f\v]?[åÅ]\.)($|[ \t\n\r\f\v),;])/i;

export function erRelativOrdlyd(tekst: string | null): boolean {
  return tekst !== null && RELATIV_ORDLYD.test(tekst);
}

// Spejler private.stedform_norm i SQL.
export function stedformNorm(tekst: string): string {
  return tekst.toLowerCase()
    .replace(/\u00ad/g, '')
    .replace(/-\r?\n/g, '')
    .replace(/[ \t\n\r\f\v]+/g, ' ')
    .replace(/^ | $/g, '');
}
