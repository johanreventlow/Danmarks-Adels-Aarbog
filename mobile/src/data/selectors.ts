// Afledte selektorer over model + aux. Rene funktioner (testbare) — skærmene kalder dem
// frem for at grave i indekser direkte. Stamtræ-kernen (columnLabel/columnGen/buildDirection/
// buildBidirectionalColumns/unknownParentRing/unknownChildSection + TreeColumn-typerne) er
// ekstraheret til @daa/core/tree — kun de app-specifikke traverseringer (childrenOf/parentsOf,
// der læser mobilens childrenByUnion/parentsByChild-indekser) og øvrige mobil-selektorer bor her.
import { compareDanish, initialOf, sorterBoernEfterBogen, synligeLinjer } from '@daa/core';
import { debiter, type Tael } from './budget';
import { parentsOf } from './foraeldre';
import { standardForaelder } from './foraeldreSider';
import type { SporLinje } from './sporLinje';
import type { Aux, Model, ModelPerson } from './types';

export { parentsOf };

// Forside-tællere: personer / linjer / godser.
export function counts(model: Model | null, aux: Aux | null) {
  return {
    personer: model?.persons.length ?? 0,
    // Én pr. kanonisk linje på tværs af udgaver, aldrig tekniske nøgler (som web's HomeView).
    linjer: synligeLinjer(model?.lineage?.list ?? []).length,
    godser: aux?.estateList.length ?? 0,
  };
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
// Med tæller (vejviseren, #715) gemmes rækkefølgen pr. model.indexes. Den er rutens uafhængige forberedelse og tæller
// ikke i søgningens budget, så budgetforbruget er det samme med kold og varm cache.
export function boernIBogensOrden(model: Model, id: string, tael?: Tael): ModelPerson[] {
  if (!tael) return sorterBoernEfterBogen(childrenOf(model, id), id, model.bogNrBy, model.udgaver);
  const cache = soegeCache(model);
  const kendt = cache.boern.get(id);
  if (kendt) return kendt.map((cid) => model.byId[cid]).filter((c): c is ModelPerson => Boolean(c));
  const boern = childrenOf(model, id);
  const sorteret = sorterBoernEfterBogen(boern, id, model.bogNrBy, model.udgaver);
  cache.boern.set(id, sorteret.map((p) => p.id));
  return sorteret;
}

// Vejviserens cache (kun med tæller): børnenes rækkefølge og haler afhænger af kanterne og bogens orden, ikke af
// biografierne, så den hænger på model.indexes og overlever withBios (useStore.ts), der kun udskifter persons/byId.
// Kun fuldstændige resultater gemmes; et kast fra tælleren efterlader intet.
type SoegeCache = { bogNrBy: Model['bogNrBy']; udgaver: Model['udgaver']; boern: Map<string, string[]>; hale: Map<string, string[]> };
const soegeCaches = new WeakMap<object, SoegeCache>();
function soegeCache(model: Model): SoegeCache {
  let c = soegeCaches.get(model.indexes);
  if (!c || c.bogNrBy !== model.bogNrBy || c.udgaver !== model.udgaver) {
    c = { bogNrBy: model.bogNrBy, udgaver: model.udgaver, boern: new Map(), hale: new Map() };
    soegeCaches.set(model.indexes, c);
  }
  return c;
}

// Generationers kort viser kun fødsels- og dødsår (»* 1830 † 1837«), så navnet har plads; de fulde datoer står på
// profilen. Uden årstal vises personens årstekst uændret.
export function kunAarstal(p: { born: number | null; died: number | null; years: string }): string {
  const foedt = p.born == null ? '' : `* ${p.born}`;
  const doed = p.died == null ? '' : `† ${p.died}`;
  return [foedt, doed].filter(Boolean).join(' ') || p.years;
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
// barn → valgt forælder (#715). Opstigning følger valget, når det er en gyldig forælder, ellers linjens standardforælder.
export type ForaeldreValg = Record<string, string>;

export function buildSnapPath(
  model: Model,
  fid: string,
  fallbackRootId: string | null,
  sporLinje: SporLinje,
  valg?: ForaeldreValg,
): { path: string[]; depth: number } {
  const up = opstigning(model, fid, sporLinje, valg);
  if (!up.length && fallbackRootId) up.push(fallbackRootId);
  const path = up.concat(sporHale(model, up[up.length - 1], sporLinje));
  return { path, depth: Math.max(0, up.length - 1) };
}

// Opstigningen alene (rod … fid), som buildSnapPath klatrer den: valget, når det er en gyldig forælder, ellers
// linjens standardforælder.
export function opstigning(model: Model, fid: string, sporLinje: SporLinje, valg?: ForaeldreValg, tael?: Tael): string[] {
  const up: string[] = [];
  let c: ModelPerson | undefined = model.byId[fid];
  let g = 0;
  while (c && g < 40) {
    debiter(tael);
    up.unshift(c.id);
    const valgt: string | undefined = valg?.[c.id];
    const gyldigtValg: boolean = !!valgt && parentsOf(model, c.id).some((p) => p.id === valgt);
    const naeste: string | null | undefined = gyldigtValg ? valgt : standardForaelder(model, c.id, sporLinje);
    c = naeste ? model.byId[naeste] : undefined;
    g++;
  }
  return up;
}

// Hvilket barn »ned« lander på i Spor: barnet, der fører slægten videre (spec 2026-11-29-spor-linjen). Kun børn med egne
// børn; sønner før døtre (kvindelinjen: døtre før sønner); længst efterkommerkæde; lighed → først i bogen. Fører intet
// barn videre: først i bogen. Intet linjefilter, så sporet fortsætter ind i en ny linje. Én regel for buildSnapPath,
// storens moveSnapSib og vejviseren, så stryg, badge og rød streg ikke divergerer.
// Nøglen er model.indexes (afhænger kun af childrenByUnion og hvilke id'er der findes), så memoet overlever withBios.
const dybdeMemo = new WeakMap<object, Map<string, number>>();
// Længste efterkommerkæde inkl. personen selv (1 = ingen børn). Cyklus-sikker; kun fuldstændige resultater gemmes.
// Rutens uafhængige forberedelse (O(N) én gang pr. indeks): tæller ikke i vejviserens budget.
function efterkommerDybde(model: Model, id: string): number {
  let memo = dybdeMemo.get(model.indexes);
  if (!memo) { memo = new Map(); dybdeMemo.set(model.indexes, memo); }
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

// tael: kun søgecachen (vejviseren); ned-reglen debiterer intet.
export function nedBarn(model: Model, parentId: string, sporLinje: SporLinje, tael?: Tael): string | null {
  const kids = boernIBogensOrden(model, parentId, tael);
  if (!kids.length) return null;
  const fortsaetter = kids.map((k) => ({ k, d: efterkommerDybde(model, k.id) })).filter((x) => x.d >= 2);
  if (!fortsaetter.length) return kids[0].id;
  // SporLinje-værdierne er bevidst de samme ord som koen ('mand'/'kvinde'), så de kan sammenlignes direkte.
  const foretrukne = fortsaetter.filter((x) => x.k.koen === sporLinje);
  const pulje = foretrukne.length ? foretrukne : fortsaetter;
  let best = pulje[0];
  for (const x of pulje) if (x.d > best.d) best = x;
  return best.k.id;
}

// Halen under `fra` (eksklusiv) efter ned-reglen; stopper ved gentagelse eller 40 led. Med tæller (vejviseren) gemmes
// halen pr. model.indexes; den er rutens uafhængige forberedelse og tæller ikke i budgettet (samme forbrug kold og varm).
export function sporHale(model: Model, fra: string | undefined, sporLinje: SporLinje, tael?: Tael): string[] {
  const ud: string[] = [];
  if (!fra) return ud;
  const cache = tael ? soegeCache(model) : null;
  const noegle = `${sporLinje}|${fra}`;
  const kendt = cache?.hale.get(noegle);
  if (kendt) return kendt.slice();
  const set = new Set([fra]);
  let cur: string | null = fra;
  while (cur && ud.length < 40) {
    const n = nedBarn(model, cur, sporLinje, tael);
    if (!n || set.has(n)) break;
    ud.push(n);
    set.add(n);
    cur = n;
  }
  cache?.hale.set(noegle, ud.slice());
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
