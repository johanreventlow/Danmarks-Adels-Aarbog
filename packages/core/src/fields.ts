// Felt-hjælpere — port fra design-HTML (parseYear linje 872, fmtYears 873-880, stripParen 812).
import { visDato } from './visDato';

// Bogens usikre sidste ciffer (»147(5?)«, person 77) læses som det foreslåede år (1475), ikke som år 147.
const USIKKERT_CIFFER = /(\d{3})\((\d)\?\)/g;
const medUsikreCifre = (s: string): string => s.replace(USIKKERT_CIFFER, '$1$2');

// Første 3-4-cifrede årstal i en streng, ellers null.
export function parseYear(s: string | null | undefined): number | null {
  if (s == null) return null;
  const m = medUsikreCifre(String(s)).match(/\d{3,4}/);
  return m ? parseInt(m[0], 10) : null;
}

// Alle årstal i en dato som spænd: »† 1406/1410« → [1406, 1410], »17. aug. 1840« → [1840, 1840]. Dage og
// måneder (1–2 cifre) tæller ikke. Null uden årstal (fx en uopløst »s.å.«).
export function aarSpaend(s: string | null | undefined): [number, number] | null {
  if (s == null) return null;
  const aar = [...medUsikreCifre(String(s)).matchAll(/\d{3,4}/g)].map((m) => parseInt(m[0], 10));
  return aar.length ? [Math.min(...aar), Math.max(...aar)] : null;
}

// Kort livsdato til en sammenfoldet persons overskrift: årstallet med bogens forbehold, uden dag og måned.
// »† efter 1575« → »efter 1575«, »17. aug. 1840« → »1840«, »† 1. aug. 147(5?)« → »147(5?)«, »1678 (?)« → »1678?«,
// »† mellem 1363 og 1364« → »1363/1364«, »1599 eller 1600« → »1599 eller 1600«, »o. 1550'erne« → »ca. 1550'erne«. Tekst uden årstal (»lille«, »ung«) gives ordret. Et forbehold, der står efter
// årstallet, gælder dagen (»† 1496, før 10. okt.«) og falder bort med den (projektejeren 2026-11-24).
// Forbeholdet er det sidste forbeholdsord foran årstallet (»kort før 1761« → »før 1761«, »† efter 17. jan. 1670« →
// »efter 1670«). »var † 1616« betyder død senest 1616 og vises som bogens eget »senest«. TNG's engelske ord (ABT, AFT,
// BEF) og de øvrige ca.-former skrives som i faktafelterne, også når visDato ikke kan læse resten af teksten.
export const FORBEHOLD = /(?:^|[\s(])(o\.|ca\.|omkr\.|omkring|circa|abt\.?|aft\.?|bef\.?|eft\.|efter|før|senest|tidligst|formentlig|vist ?nok|var †|var død)(?=\s|$)/gi;
const FORBEHOLD_SOM: Record<string, string> = {
  'o.': 'ca.', 'omkr.': 'ca.', omkring: 'ca.', circa: 'ca.', abt: 'ca.', 'abt.': 'ca.', 'eft.': 'efter', aft: 'efter', 'aft.': 'efter', bef: 'før', 'bef.': 'før',
  'var †': 'senest', 'var død': 'senest',
};
// To mulige år skrevet som »1599 eller 1600«, »1599 – 1600« eller »mellem 3. maj 1599 og 1600«. Mellem årstallene må der kun
// stå dage, måneder, forbehold og en kort parentes (»(?)«, »(2. maj)«); ellers handler »eller« og »og« om noget andet end
// året (»1712 i Kiel, eller …«, »mellem jul og nytår 1599«), og teksten læses som én dato.
// Et årti (»1550'erne«, »1550’erne«, »1550erne«) er ikke et år: endelsen følger årstallet hele vejen ud i den korte form.
const AARTI = '(?:[\'’]?erne)';
const AARSTAL = `(?<!\\d)(?:\\d{4}${AARTI}?|\\d{3}\\(\\d\\?\\))(?!\\d)`;
const AARSTAL_I_TEKST = new RegExp(`\\d{3,4}${AARTI}?`, 'g');
const FOERSTE_AARSTAL = new RegExp(`(\\d{3,4})(\\(\\d\\?\\))?([/–—-]\\d{2,4})?${AARTI}?`);
const FYLD = '(?:(?:\\d{1,2}\\.?(?:/\\d{1,2}\\.?)?|(?:jan|feb|mar|apr|maj|may|jun|jul|aug|sep|okt|oct|nov|dec)\\p{L}*\\.?|ca\\.|o\\.|omkr\\.|omkring|kort|før|efter|senest|tidligst|formentlig)\\s+){0,5}';
const NOTE = '(?:\\??\\s*\\((?:\\?|\\d{1,2}\\.? ?\\p{L}+\\.?)\\)|\\?)?';
const MELLEM = new RegExp(`mellem\\s+(${FYLD}${AARSTAL}${NOTE}),?\\s+og\\s+(${FYLD}${AARSTAL}${NOTE})`, 'iu');
const ENTEN_ELLER = new RegExp(`^((?:(?!\\d{3}).)*${AARSTAL}${NOTE})[\\s,]*\\(?(?:eller|el\\.)\\s+(${FYLD}${AARSTAL}(?:[/–—-]\\d{2,4}${AARTI}?)?${NOTE})`, 'iu');
const SPAEND = new RegExp(`^((?:(?!\\d{3}).)*${AARSTAL}${NOTE})(?:\\s+([/–—-])\\s*|([/–—-])\\s+)(${FYLD}${AARSTAL}${NOTE})`, 'iu');
export function kortLivsdato(tekst: string): string {
  // »+« er 1939-OCR'ens † (»+ ung«). MIDLERTIDIG (#604): fjernes, når datoerne er OCR-rettet.
  const t = visDato(tekst).replace(/^[*†+\s]+/, '').replace(/\s+/g, ' ').trim();
  const toAar = (foerste: string, sidste: string, tegn: string): string => {
    const [a, b] = [kortLivsdato(foerste), kortLivsdato(sidste)];
    return a === b ? a : a + tegn + b;
  };
  const mellem = MELLEM.exec(t);
  if (mellem) return toAar(mellem[1], mellem[2], '/');
  // »levede 1363, var død Aaret efter (1364)« → 1363/1364; »levede 1626, men død ikke længe efter« → efter 1626.
  if (/^levede\b/i.test(t)) {
    const aar = [...t.matchAll(AARSTAL_I_TEKST)].map((x) => x[0]);
    if (aar.length >= 2) return `${aar[0]}/${aar[aar.length - 1]}`;
    if (aar.length === 1) return `efter ${aar[0]}`;
  }
  const enten = ENTEN_ELLER.exec(t);
  if (enten) return toAar(enten[1], enten[2], ' eller ');
  // »1599 - 1200 daler« er ikke et spænd: det sidste år skal ligge efter det første.
  const spaend = SPAEND.exec(t);
  if (spaend && (parseYear(spaend[4]) ?? 0) >= (parseYear(spaend[1]) ?? 0)) return toAar(spaend[1], spaend[4], spaend[2] ?? spaend[3]);
  const m = FOERSTE_AARSTAL.exec(t);
  if (!m) return t;
  const ord = [...t.slice(0, m.index).matchAll(FORBEHOLD)].pop()?.[1].toLowerCase().replace('vistnok', 'vist nok');
  const forbehold = ord ? (FORBEHOLD_SOM[ord] ?? ord) + ' ' : '';
  const tvivl = /^\s*\(\?\)/.test(t.slice(m.index + m[0].length)) ? '?' : '';
  return forbehold + m[0] + tvivl;
}

// Som kortLivsdato, men med årstallet som reserve, når bogens tekst mangler. Null, når begge mangler.
export function kortLivsdatoEllerAar(tekst: string | null | undefined, aar: number | null): string | null {
  return tekst ? kortLivsdato(tekst) : aar == null ? null : String(aar);
}

// Ordret leveår-visning: "* 1640 † 1708", "* 1640", "† 1708" eller tom (Aarbogens tegn, ikke bindestreg:
// »1688–lille« læses forkert, »* 1688 † lille« gør ikke).
export function fmtYears(f: string | null | undefined, d: string | null | undefined): string {
  const clean = (s: string | null | undefined) =>
    s == null ? '' : String(s).replace(/^[*†\s]+/, '').trim();
  const F = clean(f);
  const D = clean(d);
  if (F && D) return '* ' + F + ' † ' + D;
  if (F) return '* ' + F;
  if (D) return '† ' + D;
  return '';
}

// Visningsår: livsdatoer vinder; ellers »Nævnes <floruit>« (DB-kolonnen visning_floruit); ellers tom.
export function fmtVisningsAar(
  foedt: string | null | undefined,
  doed: string | null | undefined,
  floruit: string | null | undefined,
): string {
  // Skrives her og ikke i fmtYears, som redaktionen bruger til at vise kildens tekst.
  const vis = (s: string | null | undefined) => (s == null ? '' : visDato(String(s)));
  const liv = fmtYears(vis(foedt), vis(doed));
  if (liv) return liv;
  return floruit ? 'Nævnes ' + vis(floruit) : '';
}

// Fjern omkransende parenteser/whitespace fra periode-tekst.
export function stripParen(s: string | null | undefined): string {
  return s == null ? '' : String(s).replace(/^[\s(]+|[\s)]+$/g, '').trim();
}
