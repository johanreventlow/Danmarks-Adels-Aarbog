// Ejerrækken på en besiddelses side (webredesign fase 7b, tegningen »Gods · Clausholm«) som ren funktion.
// Perioderne står, som bogen skriver dem; rækkefølgen er kronologisk efter periodens første årstal.
// Flyttet fra web/src/data (mobil-paritet, bid 9): web og mobil bygger ejerrækken og ejertallet med samme regler.
import { aarSpaend } from './fields';
import { compareDanish } from './collation';
import { linjeNavnFor } from './slaegtskab';
import type { Model } from './types';

export type EjerRelation = { personId: string; periode: string }; // personId kanonisk
export type EjerRaekke = { personId: string; navn: string; years: string; linje: string | null; periode: string; aar: number | null };
export type Ejerraekke = { raekker: EjerRaekke[] };

// Periodens visning: bogens tekst, som den står; uden tekst står »Periode ikke registreret«. Web og mobil bruger samme tekst.
export const periodeVisning = (r: Pick<EjerRaekke, 'periode'>): string => r.periode || 'Periode ikke registreret';

// Kun de ydre parenteser fjernes: »(1744-†, lagt under Frisenvold)« → »1744-†, lagt under Frisenvold«.
export function periodeTekst(raw: string): string {
  const t = raw.trim();
  return /^\([^()]*(\([^()]*\)[^()]*)*\)$/.test(t) ? t.slice(1, -1).trim() : t;
}

// Nøgle til sammenlægning: samme periode skrevet med forskellige bindestreger (»1783-†«, »1783‑†«) eller mellemrum er
// samme periode. Kun nøglen foldes; visningen står, som bogen skriver den.
// Et 2-cifret slutår efter et 4-cifret startår udvides, så »1712–38« og »1712-1738« er samme periode.
export const periodeNoegle = (p: string) =>
  p.replace(/[\u2010-\u2015\u2212]/g, '-').replace(/\s+/g, ' ').trim().toLowerCase()
    .replace(/\b(\d{2})(\d{2})-(\d{2})\b(?!\d)/g, '$1$2-$1$3');

// Samme ejerperiode fra to udgaver (»1708« i 1939, »1708-†« i 2018-20; »–1643« og »1628-1643«) vises én gang, indtil
// udgavemærket (fase 3) — projektejeren 2026-11-30, #471 fase 2, valg B; begge står stadig i databasen.
// To perioder er forenelige, når de deler et anker (samme startår eller samme slutår) og ingen af dem modsiger den
// anden (et manglende start- eller slutår modsiger intet). Uenige slutår (Wittenberg »1712–38« mod »1712-1744«) er
// IKKE forenelige og vises begge: bogens to bud skjules ikke (invariant 7). Linjerne gennemgås fra den mest
// fuldstændige (senest slutår, så et startår, så »†«, så flest tegn; ved lighed den første); en linje skjules kun,
// når den er forenelig med en linje, der allerede vises. Derfor skjuler en skjult linje aldrig andre, og en linje,
// der modsiger alle viste, står altid.
type Anker = { s: number | null; e: number | null };
const kunSlut = (p: string) => /^[-\u2010-\u2015\u2212]\s*\d/.test(p);
const aarstal = (n: string) => (n.replace(/(\d{3})\((\d)\?\)/g, '$1$2').match(/\d{3,4}/g) ?? []).map(Number);
function anker(raw: string): Anker | null {
  const p = periodeTekst(raw);
  const aar = aarstal(periodeNoegle(p)); // nøglen udvider »1712–38« til 1712-1738
  if (!aar.length) return null;
  const s = Math.min(...aar), e = Math.max(...aar);
  if (kunSlut(p)) return { s: null, e };
  return { s, e: aar.length >= 2 ? e : null };
}
// Kortets spor 3: samme læsning som databasens periodelæser afprøves mod på den fælles testliste.
export const periodeAnker = anker;
const forenelige = (a: Anker, b: Anker): boolean =>
  (a.s == null || b.s == null || a.s === b.s) && (a.e == null || b.e == null || a.e === b.e)
  && ((a.s != null && a.s === b.s) || (a.e != null && a.e === b.e));
const fuldstaendighed = (p: string, a: Anker): number[] =>
  [a.e ?? -1, a.s == null ? 0 : 1, p.includes('†') ? 1 : 0, periodeTekst(p).replace(/[\s\-\u2010-\u2015\u2212]/g, '').length];
const sammenlign = (x: number[], y: number[]): number => {
  for (let k = 0; k < x.length; k++) if (x[k] !== y[k]) return y[k] - x[k];
  return 0;
};
// Hvilke af én ejers perioder på ét gods skjules (samme rækkefølge som input). Perioder uden årstal skjules aldrig.
export function skjulteSammePeriode(perioder: readonly string[]): boolean[] {
  const a = perioder.map(anker);
  const f = perioder.map((p, i) => (a[i] ? fuldstaendighed(p, a[i]!) : []));
  const orden = perioder.map((_, i) => i).filter((i) => a[i] != null).sort((i, j) => sammenlign(f[i], f[j]) || i - j);
  const vist: number[] = [];
  const skjult = perioder.map(() => false);
  for (const i of orden) {
    if (vist.some((k) => forenelige(a[i]!, a[k]!))) skjult[i] = true;
    else vist.push(i);
  }
  return skjult;
}
// Personsiden: behold perioderne, der ikke skjules (samme regel som godssiden; rækkefølgen bevares).
export function samlePrStartaar(perioder: readonly string[]): string[] {
  const skjult = skjulteSammePeriode(perioder);
  return perioder.filter((_, i) => !skjult[i]);
}

// Antal forskellige ejere, læseren kan se: id'erne kanoniseres (samme person i flere udgaver er én ejer), og ejere
// uden for modellen tælles ikke.
export function antalEjere(ejerIds: readonly string[], model: Model): number {
  const canon = (id: string) => model.canonicalIdById?.[id] ?? id;
  return new Set(ejerIds.map(canon).filter((id) => model.byId[id])).size;
}

// Ejere, læseren ikke kan se (ikke i modellen: skjult af adgangsregler eller uden for de indlagte data), udelades
// — et id eller et tal ville røbe, at de findes. Samme person med samme periodetekst er én række; samme person med
// forskellige perioder er flere. Rækker uden årstal i perioden står i kronologien efter personens dødsår (projektejeren
// 2026-12-01): ved samme år før en dateret række; uden dødsår sidst (efter fødeår, så navn). En TOM række for en ejer, der
// allerede står med årstal, skjules: den gentager blot en ejer, læseren har set (typisk fra en anden udgave; telefontest
// 29/11). En udateret række med bogens tekst (»Bredenberg S.«) står altid.
export function byggEjerraekke(rel: readonly EjerRelation[], model: Model): Ejerraekke {
  type Raekke = EjerRaekke & { born: number | null; died: number | null };
  const set = new Set<string>();
  const alle: Raekke[] = [];
  for (const r of rel) {
    const p = model.byId[r.personId];
    if (!p) continue;
    const periode = periodeTekst(r.periode ?? '');
    const noegle = `${r.personId}|${periodeNoegle(periode)}`;
    if (set.has(noegle)) continue;
    set.add(noegle);
    alle.push({ personId: p.id, navn: p.name, years: p.years, linje: linjeNavnFor(model, p.id), periode, aar: aarSpaend(periode)?.[0] ?? null, born: p.born, died: p.died ?? aarSpaend(p.floruit ?? '')?.[1] ?? null });
  }
  // Samme ejerperiode fra to udgaver vises én gang (skjulteSammePeriode; samme regel som personsiden).
  const skjul = new Set<number>();
  for (const pid of new Set(alle.map((r) => r.personId))) {
    const idx = alle.map((_r, i) => i).filter((i) => alle[i].personId === pid && alle[i].aar != null);
    skjulteSammePeriode(idx.map((i) => alle[i].periode)).forEach((s, k) => { if (s) skjul.add(idx[k]); });
  }
  const medAar = new Set(alle.filter((r) => r.aar != null).map((r) => r.personId));
  const synlige = alle.filter((r, i) => !skjul.has(i) && !(r.aar == null && r.periode === '' && medAar.has(r.personId)));
  // dateret: første årstal; udateret: dødsår, ellers det seneste år personen nævnes (floruit, fx »-1428-«); ellers sidst
  const plads = (r: Raekke) => r.aar ?? r.died ?? Infinity;
  const sorteret = synlige.sort((a, b) => {
    const pa = plads(a), pb = plads(b);
    if (pa !== pb) return pa < pb ? -1 : 1;
    if ((a.aar == null) !== (b.aar == null)) return a.aar == null ? -1 : 1; // samme år: udateret før dateret
    return (a.born ?? 99999) - (b.born ?? 99999) || compareDanish(a.navn, b.navn);
  });
  return { raekker: sorteret.map(({ born: _b, died: _d, ...r }) => r) };
}
