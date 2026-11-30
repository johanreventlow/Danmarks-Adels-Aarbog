// Ejerrækken på en besiddelses side (webredesign fase 7b, tegningen »Gods · Clausholm«) som ren funktion.
// Perioderne står, som bogen skriver dem; rækkefølgen er kronologisk efter periodens første årstal.
// Flyttet fra web/src/data (mobil-paritet, bid 9): web og mobil bygger ejerrækken og ejertallet med samme regler.
import { aarSpaend } from './fields';
import { compareDanish } from './collation';
import { linjeNavnFor } from './slaegtskab';
import type { Model } from './types';

export type EjerRelation = { personId: string; periode: string }; // personId kanonisk
export type EjerRaekke = { personId: string; navn: string; years: string; linje: string | null; periode: string; aar: number | null };
export type Ejerraekke = { raekker: EjerRaekke[]; udenAar: EjerRaekke[] };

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

// Samme ejer med samme startår på samme gods er samme ejerperiode fra to udgaver (»1712-1744« i 2018-20, »1712–38« i
// 1939; »1708-†« og »1708«). Indtil udgavemærket (fase 3) vises kun den mest fuldstændige linje (projektejeren
// 2026-11-30, #471 fase 2, valg B); begge står stadig i databasen. Mest fuldstændig = senest slutår, så »†«, så længst
// tekst; ved lighed vinder den første. Perioder uden årstal røres ikke.
const fuldstaendighed = (p: string): [number, number, number] => {
  const spaend = aarSpaend(periodeNoegle(p)); // nøglen udvider »1712–38« til 1712-1738
  return [spaend?.[1] ?? -1, p.includes('†') ? 1 : 0, p.replace(/[\s\-‐-―−]/g, '').length];
};
const merFuldstaendig = (a: string, b: string): boolean => {
  const x = fuldstaendighed(a), y = fuldstaendighed(b);
  return x[0] !== y[0] ? x[0] > y[0] : x[1] !== y[1] ? x[1] > y[1] : x[2] > y[2];
};
export function startaar(p: string): number | null {
  return aarSpaend(p)?.[0] ?? null;
}
// Kun et slutår (»–1643«, »-1699«): perioden begynder med en tankestreg.
const kunSlut = (p: string) => /^[-‐-―−]\s*\d/.test(p.trim());
const slutaar = (p: string) => aarSpaend(periodeNoegle(p))?.[1] ?? null;
// Samme ejerperiode: samme startår, eller et rent slutår lig den andens slutår (»–1643« og »1628-1643«).
export function sammeEjerperiode(a: string, b: string): boolean {
  const sa = startaar(a), sb = startaar(b);
  if (sa == null || sb == null) return false;
  if (kunSlut(a) !== kunSlut(b)) return slutaar(a) === slutaar(b);
  return sa === sb;
}
// Behold pr. ejerperiode kun den mest fuldstændige (rækkefølgen følger den første forekomst).
export function samlePrStartaar(perioder: readonly string[]): string[] {
  const ud: string[] = [];
  for (const p of perioder) {
    const s = startaar(p);
    const i = s == null ? -1 : ud.findIndex((q) => sammeEjerperiode(q, p));
    if (i < 0) ud.push(p);
    else if (merFuldstaendig(p, ud[i])) ud[i] = p;
  }
  return ud;
}

// Antal forskellige ejere, læseren kan se: id'erne kanoniseres (samme person i flere udgaver er én ejer), og ejere
// uden for modellen tælles ikke.
export function antalEjere(ejerIds: readonly string[], model: Model): number {
  const canon = (id: string) => model.canonicalIdById?.[id] ?? id;
  return new Set(ejerIds.map(canon).filter((id) => model.byId[id])).size;
}

// Ejere, læseren ikke kan se (ikke i modellen: skjult af adgangsregler eller uden for de indlagte data), udelades
// — et id eller et tal ville røbe, at de findes. Samme person med samme periodetekst er én række; samme person med
// forskellige perioder er flere. Rækker uden årstal (ingen periode, eller en tekst uden år) står for sig til sidst —
// undtagen en TOM række for en ejer, der allerede står med årstal: den gentager blot en ejer, læseren har set (typisk
// fra en anden udgave; telefontest 29/11). En udateret række med bogens tekst (»Bredenberg S.«) står altid.
export function byggEjerraekke(rel: readonly EjerRelation[], model: Model): Ejerraekke {
  const set = new Set<string>();
  const alle: (EjerRaekke & { born: number | null })[] = [];
  for (const r of rel) {
    const p = model.byId[r.personId];
    if (!p) continue;
    const periode = periodeTekst(r.periode ?? '');
    const noegle = `${r.personId}|${periodeNoegle(periode)}`;
    if (set.has(noegle)) continue;
    set.add(noegle);
    alle.push({ personId: p.id, navn: p.name, years: p.years, linje: linjeNavnFor(model, p.id), periode, aar: aarSpaend(periode)?.[0] ?? null, born: p.born });
  }
  // Samme ejer + samme startår → kun den mest fuldstændige linje (se samlePrStartaar).
  for (let i = alle.length - 1; i >= 0; i--) {
    const r = alle[i];
    if (r.aar == null) continue;
    const j = alle.findIndex((q, k) => k !== i && q.personId === r.personId && q.aar != null && sammeEjerperiode(q.periode, r.periode));
    if (j >= 0 && !merFuldstaendig(r.periode, alle[j].periode)) alle.splice(i, 1);
  }
  const efterFoedsel = (a: { born: number | null; navn: string }, b: { born: number | null; navn: string }) =>
    (a.born ?? 99999) - (b.born ?? 99999) || compareDanish(a.navn, b.navn);
  const ud = ({ born: _b, ...r }: EjerRaekke & { born: number | null }): EjerRaekke => r;
  const medAar = new Set(alle.filter((r) => r.aar != null).map((r) => r.personId));
  return {
    raekker: alle.filter((r) => r.aar != null).sort((a, b) => a.aar! - b.aar! || efterFoedsel(a, b)).map(ud),
    udenAar: alle.filter((r) => r.aar == null && !(r.periode === '' && medAar.has(r.personId))).sort(efterFoedsel).map(ud),
  };
}
