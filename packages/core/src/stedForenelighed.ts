// #731: afgør om to steder er forenelige (samme sted, forælderkæde eller navn i navn) og henter forælderkæden.
import type { StedForFakta, StedForFaktum } from './editionFacts';

export type ForaeldreRaekke = { id: string | number; parent_id: string | number | null };

const BOGSTAV_ELLER_TAL = /[\p{L}\p{N}]/u;
const MAKS_KALD = 5; // højst 6 led: parentId + 5 opslag
const MAKS_LED = MAKS_KALD + 1;

// `del` står i `helhed` som sammenhængende hele ord (Unicode-ordgrænser, uden forskel på store/små). Alle forekomster prøves.
export function navnIndeholder(helhed: string, del: string): boolean {
  const d = del.trim().toLowerCase();
  if (!d) return false;
  const h = helhed.toLowerCase();
  for (let i = h.indexOf(d); i !== -1; i = h.indexOf(d, i + 1)) {
    const foerTegn = [...h.slice(0, i)], foer = foerTegn[foerTegn.length - 1], efter = [...h.slice(i + d.length)][0];
    if (!(foer && BOGSTAV_ELLER_TAL.test(foer)) && !(efter && BOGSTAV_ELLER_TAL.test(efter))) return true;
  }
  return false;
}

// Samme sted, det ene under det andet (forælderkæden), eller det ene navn i det andet. Ukendt kæde regnes som forenelig.
export function stederForenelige(a: StedForFaktum, b: StedForFaktum): boolean {
  if (a.kaedeUkendt || b.kaedeUkendt) return true;
  if (a.stedId === b.stedId) return true;
  if (a.forfaedre?.includes(b.stedId) || b.forfaedre?.includes(a.stedId)) return true;
  return navnIndeholder(a.navn, b.navn) || navnIndeholder(b.navn, a.navn);
}

const tal = (v: string | number | null | undefined): number | null => {
  if (v == null) return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
};

// Henter forælderkæden, kun for de steder hvis type har mindst to forskellige stedId. Returnerer et nyt kort.
// Fejl i opslaget (null eller kast) giver alle steder `kaedeUkendt`, aldrig {} eller en afvisning.
export async function medForfaedre(
  kort: StedForFakta,
  hent: (ids: number[]) => Promise<ForaeldreRaekke[] | null>,
): Promise<StedForFakta> {
  const poster = Object.entries(kort);
  const stederPrType = new Map<string, Set<number>>();
  for (const [, s] of poster) {
    const t = s.faktatype ?? '';
    (stederPrType.get(t) ?? stederPrType.set(t, new Set()).get(t)!).add(s.stedId);
  }
  const aktive = poster.filter(([, s]) => (stederPrType.get(s.faktatype ?? '')?.size ?? 0) >= 2);
  if (!aktive.length) return { ...kort };

  const foraelder = new Map<number, number | null>();
  for (const [, s] of poster) if (s.parentId !== undefined) foraelder.set(s.stedId, s.parentId);
  const kaeder = new Map<string, number[]>(aktive.map(([id]) => [id, []]));
  const faerdige = new Set<string>();
  const manglende = new Set<number>(); // slået op, men ikke i svaret
  const ukendteKaeder = new Set<string>();
  let kald = 0;

  const fejlet = (): StedForFakta => Object.fromEntries(poster.map(([id, s]) => [id, { ...s, kaedeUkendt: true as const }]));

  for (;;) {
    // Sted hvis forælder mangler at blive slået op, pr. aktiv post (næste led i kæden)
    const mangler = new Set<number>();
    for (const [id, s] of aktive) {
      if (faerdige.has(id)) continue;
      const kaede = kaeder.get(id)!;
      const sidste = kaede.length ? kaede[kaede.length - 1] : s.stedId;
      if (!foraelder.has(sidste)) mangler.add(sidste);
    }
    if (mangler.size) {
      if (kald >= MAKS_KALD) break;
      kald++;
      let svar: ForaeldreRaekke[] | null;
      try { svar = await hent([...mangler]); } catch { return fejlet(); }
      if (!svar) return fejlet();
      for (const r of svar) { const i = tal(r.id); if (i != null) foraelder.set(i, tal(r.parent_id)); }
      for (const i of mangler) if (!foraelder.has(i)) { foraelder.set(i, null); manglende.add(i); }
    }
    let fremskridt = false;
    for (const [id, s] of aktive) {
      if (faerdige.has(id)) continue;
      const kaede = kaeder.get(id)!;
      const sidste = kaede.length ? kaede[kaede.length - 1] : s.stedId;
      if (manglende.has(sidste)) { ukendteKaeder.add(id); faerdige.add(id); continue; }
      const naeste = foraelder.get(sidste);
      if (naeste == null || naeste === s.stedId || kaede.includes(naeste) || kaede.length >= MAKS_LED) { faerdige.add(id); continue; }
      kaede.push(naeste);
      if (kaede.length >= MAKS_LED) faerdige.add(id);
      fremskridt = true;
    }
    if (!fremskridt) break;
  }

  const ud: StedForFakta = {};
  for (const [id, s] of poster) {
    const kaede = kaeder.get(id);
    ud[id] = { ...s, ...(kaede?.length ? { forfaedre: kaede } : {}), ...(ukendteKaeder.has(id) ? { kaedeUkendt: true as const } : {}) };
  }
  return ud;
}
