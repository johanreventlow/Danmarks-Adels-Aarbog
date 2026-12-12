// Afledte selektorer over model + aux. Rene funktioner (testbare) — skærmene kalder dem
// frem for at grave i indekser direkte. Stamtræ-kernen (columnLabel/columnGen/buildDirection/
// buildBidirectionalColumns/unknownParentRing/unknownChildSection + TreeColumn-typerne) er
// ekstraheret til @daa/core/tree — kun de app-specifikke traverseringer (childrenOf/parentsOf,
// der læser mobilens childrenByUnion/parentsByChild-indekser) og øvrige mobil-selektorer bor her.
import { compareDanish, initialOf, sorterBoernEfterBogen, synligeLinjer, type GenCoord } from '@daa/core';
import type { Aux, Model, ModelPerson } from './types';

// Forside-tællere: personer / linjer / godser.
export function counts(model: Model | null, aux: Aux | null) {
  return {
    personer: model?.persons.length ?? 0,
    // Én pr. kanonisk linje på tværs af udgaver, aldrig tekniske nøgler (som web's HomeView).
    linjer: synligeLinjer(model?.lineage?.list ?? []).length,
    godser: aux?.estateList.length ?? 0,
  };
}

// Forældre for en person (fra primær fødselsfamilie).
export function parentsOf(model: Model, id: string): ModelPerson[] {
  return (model.indexes.parentsByChild[id] || [])
    .map((pid) => model.byId[pid])
    .filter((p): p is ModelPerson => Boolean(p));
}

// Ægtefæller (navn + evt. id hvis personen findes i basen).
export function spousesOf(model: Model, id: string) {
  return model.indexes.spousesBy[id] || [];
}

// Alle børn af en person (fladt, på tværs af ægteskaber) — til "børn & grene" i variant A.
export function childrenOf(model: Model, id: string): ModelPerson[] {
  const groups = model.indexes.childrenByUnion[id];
  if (!groups) return [];
  // Dedup på id (rækkefølgen bevares): efter en samme_som-sammenlægning kan samme kanoniske barn stå i to
  // ægteskaber hos samme forælder — web læser childIdx (et Set) og ser barnet én gang (review 37 M4).
  const ids = new Set<string>();
  Object.values(groups).forEach((arr) => arr.forEach((cid) => ids.add(cid)));
  return [...ids].map((cid) => model.byId[cid]).filter((c): c is ModelPerson => Boolean(c));
}

// Børn i Aarbogens rækkefølge (sorterBoernEfterBogen) — Spor-variantens eneste rækkefølge. Rækkerne, førstefødt-halen
// i buildSnapPath, søskende-indekset i vej-til-mig og storens moveSnapSib SKAL bruge samme rækkefølge, ellers lander et
// stryg på et andet barn end det, ruten/badgen regnede med. childrenOf selv forbliver usorteret (tællinger, kolonner).
export function boernIBogensOrden(model: Model, id: string): ModelPerson[] {
  return sorterBoernEfterBogen(childrenOf(model, id), id, model.bogNrBy, model.udgaver);
}

export function kunAarstal(p: { born: number | null; died: number | null; years: string }): string {
  const foedt = p.born == null ? '' : `* ${p.born}`;
  const doed = p.died == null ? '' : `† ${p.died}`;
  return [foedt, doed].filter(Boolean).join(' ') || p.years;
}

// Fokuspersonens slægtled i den linje, topbjælken viser, skrevet som årbogen: linjens eget tal og — for linjer, der
// udgår af en anden (fx den grevelige af 1673 af den mecklenburgske) — det gennemgående tal i parentes: »1. (12.)
// slægtled«. Udgaverne tæller forskelligt (1939 ligger fx 7 led under 2018-20 i den holstenske og mecklenburgske linje,
// fordi 2018-20 har flere ældre generationer med), så tallet tages fra den NYESTE udgave, der har et slægtled for
// personen i linjen (ukendt årstal sidst). Uenighed inden for den udgave giver null; et manglende gennemgående tal
// tæller ikke som uenighed.
// `linje` er den kanoniske linjenøgle (som topbjælken og linjechippen bruger); koordinaten bærer udgave + trykt kode og
// oversættes via `kildeKode` (Lineage.kildeKode). Uden afbildning sammenlignes den trykte kode direkte (ældre data).
export function slaegtledTekst(
  coords: readonly Pick<GenCoord, 'sourceId' | 'linje' | 'lokal' | 'gennem'>[] | undefined,
  linje: string | null,
  kildeKode?: Record<string, string>,
  udgaver?: readonly { sourceId: string; aar: number | null }[],
): string | null {
  if (linje == null) return null;
  const linjeAf = (c: Pick<GenCoord, 'sourceId' | 'linje'>) => kildeKode?.[`${c.sourceId}:${c.linje}`] ?? c.linje;
  const iLinjen = (coords ?? []).filter((c) => linjeAf(c) === linje && c.lokal != null);
  if (!iLinjen.length) return null;
  const aar = new Map((udgaver ?? []).map((u) => [u.sourceId, u.aar]));
  const nyesteKilde = [...new Set(iLinjen.map((c) => c.sourceId))].sort((a, b) => {
    const aa = aar.get(a) ?? null;
    const ba = aar.get(b) ?? null;
    return aa === ba ? 0 : aa == null ? 1 : ba == null ? -1 : ba - aa;
  })[0];
  const fraNyeste = iLinjen.filter((c) => c.sourceId === nyesteKilde);
  const lokale = new Set(fraNyeste.map((c) => c.lokal));
  const gennem = new Set(fraNyeste.map((c) => c.gennem).filter((g): g is number => g != null));
  if (lokale.size !== 1 || gennem.size > 1) return null;
  const [lokal] = lokale;
  const [g] = gennem;
  return g != null && g !== lokal ? `${lokal}. (${g}.) slægtled` : `${lokal}. slægtled`;
}

// Linjen i Spors topbjælke: den valgte linje (linjechippen), når fokus-personen står i den; ellers personens
// første kanoniske linje; uden linjer den valgte. Står en person i to linjer (fx én pr. udgave), viser sporet således
// den linje, man filtrerer på, frem for den, koordinat-RPC'en tilfældigvis leverer først (ORDER BY person_id, source_id).
// Uden valgt linje foretrækkes en udgået linje (`grenLinjer`): en linjes stamfar står også i den linje, han kom fra (fx
// Conrad i den mecklenburgske og som første mand i den grevelige af 1673); vis den linje, han grundlægger og hans
// efterkommere fortsætter i.
export function sporLinje(
  personLinjer: readonly string[] | undefined,
  aktivLinje: string | null,
  grenLinjer?: ReadonlySet<string>,
): string | null {
  const mine = personLinjer ?? [];
  if (aktivLinje && mine.includes(aktivLinje)) return aktivLinje;
  return mine.find((l) => grenLinjer?.has(l)) ?? mine[0] ?? aktivLinje;
}

// De kanoniske linjer, hvor personen har et gennemgående slægtled — dvs. linjer, der udgår af en anden (årbogens
// »Første (tolvte) slægtled«).
export function grenLinjer(
  coords: readonly Pick<GenCoord, 'sourceId' | 'linje' | 'gennem'>[] | undefined,
  kildeKode?: Record<string, string>,
): Set<string> {
  return new Set((coords ?? []).filter((c) => c.gennem != null).map((c) => kildeKode?.[`${c.sourceId}:${c.linje}`] ?? c.linje));
}

// Søskende = den primære forælders børn (inkl. personen selv). Hvis ingen forælder: kun personen.
export function siblingsOf(model: Model, id: string): ModelPerson[] {
  const person = model.byId[id];
  if (!person) return [];
  if (!person.parentId) return [person];
  const sibs = childrenOf(model, person.parentId);
  return sibs.length ? sibs : [person];
}

// Variant C · slægtsspor: byg en lodret linje [rod … fokus … første-barn-efterkommere]; »første« = først i bogen.
// depth = indeks for fokus-personen i path. Port af buildSnapPath fra v2-designet (linje 997).
export function buildSnapPath(
  model: Model,
  fid: string,
  fallbackRootId: string | null,
): { path: string[]; depth: number } {
  const up: string[] = [];
  let c: ModelPerson | undefined = model.byId[fid];
  let g = 0;
  while (c && g < 40) {
    up.unshift(c.id);
    c = c.parentId ? model.byId[c.parentId] : undefined;
    g++;
  }
  if (!up.length && fallbackRootId) up.push(fallbackRootId);
  const path = up.concat(sporHale(model, up[up.length - 1]));
  return { path, depth: Math.max(0, up.length - 1) };
}

// Hvilket barn »ned« lander på i Spor: barnet, der fører slægten videre (spec 2026-11-29-spor-linjen). Kun børn med egne
// børn; sønner før døtre; længst efterkommerkæde; lighed → først i bogen. Fører intet barn videre: først i bogen. Intet
// linjefilter, så sporet fortsætter ind i en ny linje. Én regel for buildSnapPath, storens moveSnapSib og planToMe, så
// stryg, badge og rød streg ikke divergerer.
const dybdeMemo = new WeakMap<Model, Map<string, number>>();
// Længste efterkommerkæde inkl. personen selv (1 = ingen børn). Cyklus-sikker; kun fuldstændige resultater gemmes.
function efterkommerDybde(model: Model, id: string): number {
  let memo = dybdeMemo.get(model);
  if (!memo) { memo = new Map(); dybdeMemo.set(model, memo); }
  const paaStien = new Set<string>();
  const visit = (pid: string): { d: number; helt: boolean } => {
    const kendt = memo!.get(pid);
    if (kendt != null) return { d: kendt, helt: true };
    if (paaStien.has(pid) || paaStien.size > 60) return { d: 0, helt: false };
    paaStien.add(pid);
    let best = 0;
    let helt = true;
    for (const k of childrenOf(model, pid)) {
      const r = visit(k.id);
      if (r.d > best) best = r.d;
      if (!r.helt) helt = false;
    }
    paaStien.delete(pid);
    if (helt) memo!.set(pid, best + 1);
    return { d: best + 1, helt };
  };
  return visit(id).d;
}

export function nedBarn(model: Model, parentId: string): string | null {
  const kids = boernIBogensOrden(model, parentId);
  if (!kids.length) return null;
  const fortsaetter = kids.map((k) => ({ k, d: efterkommerDybde(model, k.id) })).filter((x) => x.d >= 2);
  if (!fortsaetter.length) return kids[0].id;
  const soenner = fortsaetter.filter((x) => x.k.koen === 'mand');
  const pulje = soenner.length ? soenner : fortsaetter;
  let best = pulje[0];
  for (const x of pulje) if (x.d > best.d) best = x;
  return best.k.id;
}

// Halen under `fra` (eksklusiv) efter ned-reglen; stopper ved gentagelse eller 40 led.
export function sporHale(model: Model, fra: string | undefined): string[] {
  const ud: string[] = [];
  if (!fra) return ud;
  const set = new Set([fra]);
  let cur: string | null = fra;
  while (cur && ud.length < 40) {
    const n = nedBarn(model, cur);
    if (!n || set.has(n)) break;
    ud.push(n);
    set.add(n);
    cur = n;
  }
  return ud;
}

// Variant A "kort-fokus": bedsteforælder, forælder og denne generations søskende. Søskende står i Aarbogens
// rækkefølge (sorterBoernEfterBogen, paritetsplanens batch 6); et barn, der kun står i en ældre udgave, flettes ind på
// sin plads. Ægteskaber og børn pr. ægteskab tager variant A fra @daa/core's byggFokusRaekker (som personskærmen).
export function treeFocusA(model: Model, focusId: string) {
  const focus = model.byId[focusId] ?? null;
  const parent = focus?.parentId ? model.byId[focus.parentId] ?? null : null;
  const grandparent = parent?.parentId ? model.byId[parent.parentId] ?? null : null;
  const siblings = !focus ? [] : focus.parentId
    ? sorterBoernEfterBogen(siblingsOf(model, focusId), focus.parentId, model.bogNrBy, model.udgaver)
    : siblingsOf(model, focusId);
  return { focus, parent, grandparent, siblings };
}

export type WayStep = 'up' | 'down' | 'left' | 'right' | 'arrived';

// Anekæde inkl. personen selv, ældste først (samme klatre-mønster som buildSnapPath).
function ancestorsOf(model: Model, id: string): string[] {
  const out: string[] = [];
  let c: ModelPerson | undefined = model.byId[id];
  let g = 0;
  while (c && g < 40) {
    out.unshift(c.id);
    c = c.parentId ? model.byId[c.parentId] : undefined;
    g++;
  }
  return out;
}

// Bygger HELE gestus-planen fra fokus til mig (op til fælles ane → søskendeskift → ned),
// konstruktivt så der ikke opstår op/ned-bounce ved gren-kryds.
// null = ingen fælles ane (ingen vej); [] = fokus ER mig (du er der).
function planToMe(model: Model, snapPath: string[], snapDepth: number, meId: string): WayStep[] | null {
  const focus = snapPath[snapDepth];
  if (!focus) return null;
  if (focus === meId) return [];

  const M = ancestorsOf(model, meId); // mig's anekæde (rod → mig)
  if (!M.length || snapPath[0] !== M[0]) return null; // ingen fælles ane → ingen vej

  // Fælles præfiks af HELE snapPath og M — fanger at mig kan ligge på snapPath UNDER fokus
  // (fx når man scrollede op fra mig), så ruten bliver ren lodret uden falske søskendeskift.
  let commonLen = 0;
  while (commonLen < snapPath.length && commonLen < M.length && snapPath[commonLen] === M[commonLen]) commonLen++;

  const plan: WayStep[] = [];

  // Søskende-indeks (førstefødt = 0). -1 hvis ikke fundet (defensivt).
  const childIndex = (parentId: string, childId: string): number =>
    boernIBogensOrden(model, parentId).findIndex((p) => p.id === childId);

  // Lodret fra fokus til toDepth (op eller ned langs snapPath).
  const vertical = (toDepth: number) => {
    const delta = toDepth - snapDepth;
    for (let s = 0; s < Math.abs(delta); s++) plan.push(delta < 0 ? 'up' : 'down');
  };

  // Firstborn-nedstigning fra node M[d] ned til mig: per niveau ned + søskende-trin til rette barn.
  const descendFrom = (d: number): boolean => {
    for (let i = d; i < M.length - 1; i++) {
      plan.push('down');
      const lander = nedBarn(model, M[i]);
      const fra = lander ? childIndex(M[i], lander) : 0;
      const til = childIndex(M[i], M[i + 1]);
      if (fra < 0 || til < 0) return false;
      const sib = til - fra;
      for (let s = 0; s < Math.abs(sib); s++) plan.push(sib > 0 ? 'right' : 'left');
    }
    return true;
  };

  if (commonLen === M.length) {
    // Mig ligger PÅ snapPath (ane eller efterkommer på linjen) → ren lodret.
    vertical(M.length - 1);
  } else if (commonLen >= snapPath.length) {
    // snapPath er præfiks af M; mig ligger dybere end snapPath-enden → ned til enden, så firstborn-nedstigning.
    vertical(snapPath.length - 1);
    if (!descendFrom(snapPath.length - 1)) return null;
  } else {
    // Sidelæns divergens ved commonLen: naviger til den dybde, skift søskende fra
    // snapPath[commonLen] til M[commonLen] (samme forælder), stig så ned (firstborn).
    vertical(commonLen);
    const fromIdx = childIndex(M[commonLen - 1], snapPath[commonLen]);
    const toIdx = childIndex(M[commonLen - 1], M[commonLen]);
    const sib = toIdx - fromIdx;
    for (let s = 0; s < Math.abs(sib); s++) plan.push(sib > 0 ? 'right' : 'left');
    if (!descendFrom(commonLen)) return null;
  }
  return plan;
}

// Næste gestus + afstand fra fokus til mig i Spor. `remaining` = antal stryg i alt; `led` = slægtled (forælder→barn-
// kanter op til nærmeste fælles ane og ned til mig); `side` = stryg til siden undervejs. null = ingen fælles ane.
export function wayToMe(
  model: Model,
  snapPath: string[],
  snapDepth: number,
  meId: string,
): { step: WayStep; remaining: number; led: number; side: number } | null {
  const plan = planToMe(model, snapPath, snapDepth, meId);
  if (plan === null) return null;
  if (plan.length === 0) return { step: 'arrived', remaining: 0, led: 0, side: 0 };
  const M = ancestorsOf(model, meId);
  const F = snapPath.slice(0, snapDepth + 1);
  let k = 0;
  while (k < F.length && k < M.length && F[k] === M[k]) k++;
  const side = plan.filter((p) => p === 'left' || p === 'right').length;
  return { step: plan[0], remaining: plan.length, led: F.length - k + (M.length - k), side };
}

// Hele gestus-planen fra fokus til mig.
// null = ingen vej; [] = du er der; ellers sekvensen af gestusser (up/down/left/right).
export function routeToMe(
  model: Model,
  snapPath: string[],
  snapDepth: number,
  meId: string,
): WayStep[] | null {
  return planToMe(model, snapPath, snapDepth, meId);
}

// Den røde streg som faldlinje ud fra de faktiske forælder→barn-kanter (ikke gestusserne).
//  lodret: mellemrum g (række g → g+1), hvor stregen går lige ned langs sporet;
//  skraa: mellemrum g, hvor stregen går fra forælderen (midt) over rækken til barnet på indeks `til` (sporets barn står
//         på `fra`); fortsaetter: barnet, hvorunder vejen fortsætter uden for de viste rækker.
export type SporRute = {
  lodret: number[];
  skraa: { gap: number; fra: number; til: number } | null;
  fortsaetter: { d: number; idx: number } | null;
};
export function sporRute(model: Model, snapPath: string[], snapDepth: number, meId: string): SporRute | null {
  const M = ancestorsOf(model, meId);
  if (!M.length || snapPath[0] !== M[0]) return null;
  const ud: SporRute = { lodret: [], skraa: null, fortsaetter: null };
  if (snapPath[snapDepth] === meId) return ud;
  let k = 0;
  while (k <= snapDepth && k < M.length && snapPath[k] === M[k]) k++;
  const A = k - 1;
  for (let g = A; g < snapDepth; g++) ud.lodret.push(g);
  let g = A;
  while (g + 1 < M.length) {
    if (snapPath[g + 1] === M[g + 1]) { if (g >= snapDepth) ud.lodret.push(g); g++; continue; }
    if (snapPath[g + 1] == null) break;
    const sibs = boernIBogensOrden(model, snapPath[g]).map((p) => p.id);
    const fra = sibs.indexOf(snapPath[g + 1]);
    const til = sibs.indexOf(M[g + 1]);
    if (fra < 0 || til < 0) break;
    ud.skraa = { gap: g, fra, til };
    if (g + 2 < M.length) ud.fortsaetter = { d: g + 1, idx: til };
    break;
  }
  return ud;
}

export type SearchItem = { id: string; name: string; years: string; born: number | null };

const sortName = (a: SearchItem, b: SearchItem) => compareDanish(a.name, b.name);
const sortBorn = (a: SearchItem, b: SearchItem) =>
  (a.born ?? 99999) - (b.born ?? 99999) || compareDanish(a.name, b.name);

// Pool-baseret søge-/bladre-funktion med §9.1-semantik:
//  - query filtrerer på navn (case-insensitiv, substring)
//  - uden query + alfabetisk sort: activeLetter filtrerer på initial (efternavn)
//  - sortering: alfabetisk (dansk) eller fødeår
// Genbruges af både publikums-appen og redaktions-listen (DRY).
export function searchPool(
  pool: SearchItem[],
  opts: { query: string; sort: 'alpha' | 'born'; activeLetter: string | null },
): {
  matches: SearchItem[];
  letters: { label: string; key: string | null }[];
  showLetters: boolean;
  groups: { letter: string; people: SearchItem[] }[];
} {
  const q = opts.query.trim().toLowerCase();

  // Forekommende bogstaver (kun alfabetisk, ingen query, >1 bogstav).
  const present: Record<string, boolean> = {};
  pool.forEach((p) => { present[initialOf(p.name)] = true; });
  const letterKeys = Object.keys(present).sort(compareDanish);
  const showLetters = opts.sort !== 'born' && !q && letterKeys.length > 1;
  const letters = [{ label: 'Alle', key: null as string | null }].concat(
    letterKeys.map((k) => ({ label: k, key: k })),
  );

  let matches = pool.filter((p) => !q || p.name.toLowerCase().includes(q));
  if (!q && opts.sort !== 'born' && opts.activeLetter) {
    matches = matches.filter((p) => initialOf(p.name) === opts.activeLetter);
  }
  matches.sort(opts.sort === 'born' ? sortBorn : sortName);

  // Sticky-grupper: kun alfabetisk uden query.
  let groups: { letter: string; people: SearchItem[] }[] = [];
  if (opts.sort !== 'born' && !q) {
    const byL: Record<string, SearchItem[]> = {};
    matches.forEach((p) => { (byL[initialOf(p.name)] ||= []).push(p); });
    groups = Object.keys(byL).sort(compareDanish).map((k) => ({ letter: k, people: byL[k] }));
  }

  return { matches, letters, showLetters, groups };
}

// Tynd wrapper: bygger pool fra model og delegerer til searchPool.
// Bevares med uændret signatur + output så eksisterende skærme ikke brydes.
export function buildSearch(
  model: Model | null,
  opts: { query: string; sort: 'alpha' | 'born'; activeLetter: string | null },
) {
  const pool: SearchItem[] = (model?.persons ?? []).map((p) => ({
    id: p.id,
    name: p.name,
    years: p.years,
    born: p.born,
  }));
  return searchPool(pool, opts);
}
