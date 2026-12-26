// Stamtræets fokus (spec docs/superpowers/specs/2026-11-29-stamtrae-fokus-design.md): hvem træet starter på, og
// listen »Senest set«. Rene regler, så web og mobil vælger ens; lagringen (localStorage / AsyncStorage) bor i apps.
import { erTekniskLinje, kanoniskeLinjer } from './lineage';
import type { Model } from './types';

export const SENEST_SET_MAKS = 5;

/** Første kandidat, der findes i modellen (startkæden: seneste stamtræ-fokus → mig → slægtens stamfader). */
export function vaelgStartFokus(kandidater: readonly (string | null | undefined)[], findes: (id: string) => boolean): string | null {
  for (const k of kandidater) if (k && findes(k)) return k;
  return null;
}

/** »⌖ Centrér« vises kun på kortet i fokus og kun, når det ikke allerede er midten (ankeret). Delt af web og mobil (#532). */
export function visCentrer(id: string, focusId: string | null, anchorId: string | null): boolean {
  return id === focusId && id !== anchorId;
}

/** `id` forrest, uden gentagelser, højst `maks` lang. */
export function noterSenestSet(liste: readonly string[], id: string, maks = SENEST_SET_MAKS): string[] {
  return [id, ...liste.filter((x) => x !== id)].slice(0, maks);
}

/** Tolerant læsning af den gemte liste: ugyldig JSON eller ikke en liste → tom; ikke-strenge droppes. */
export function parseSenestSet(raa: string | null): string[] {
  if (!raa) return [];
  try {
    const v: unknown = JSON.parse(raa);
    return Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string').slice(0, SENEST_SET_MAKS) : [];
  } catch {
    return [];
  }
}

/** Det, der kan vises: kanoniske id'er, uden dubletter, kun personer i den aktuelle model (fx ikke en levende efter log-ud). */
export function synligeSenestSet(liste: readonly string[], model: Model): string[] {
  const ud: string[] = [];
  for (const raa of liste) {
    const id = model.canonicalIdById?.[raa] ?? raa;
    if (model.byId[id] && !ud.includes(id)) ud.push(id);
  }
  return ud;
}

/**
 * Linjernes stamfædre i linjelistens orden (bogens): én pr. synlig linje, hvis stamfader findes i modellen. Slægten har
 * ingen fælles stamfar i data — linjerne hænger ikke sammen gennem en kendt ane — så »Skift« viser én genvej pr. linje
 * (projektejeren 29/11).
 */
export function linjernesStamfaedre(model: Model): { id: string; linje: string; noegle: string }[] {
  const lin = model.lineage;
  if (!lin) return [];
  const ud: { id: string; linje: string; noegle: string }[] = [];
  for (const l of lin.list) {
    if (erTekniskLinje(l.linje)) continue; // en linje, der kun er slægten selv, har stadig slægtens stamfader
    const id = l.headId ? model.canonicalIdById?.[l.headId] ?? l.headId : null;
    if (!id || !model.byId[id] || ud.some((x) => x.id === id)) continue;
    ud.push({ id, linje: l.navn ?? lin.navn[l.linje] ?? 'Linje', noegle: l.linje });
  }
  return ud;
}

/**
 * Hvor stamtræet starter, når intet andet er valgt: den første linjes stamfader; uden linjer første person uden
 * forældre; ellers første person; tom model → null. (Før: »første person uden forældre« — en tilfældig person blandt
 * de mange uden kendte forældre, fx 41 Eler.)
 */
export function slaegtensStamfader(model: Model): string | null {
  const foerste = linjernesStamfaedre(model)[0];
  if (foerste) return foerste.id;
  const rod = model.persons.find((p) => !(model.indexes.parentsByChild[p.id]?.length));
  return rod?.id ?? model.persons[0]?.id ?? null;
}

/**
 * Linjens yngste: den senest fødte person i hver linje (kanonisk linjenøgle → person-id), blandt personerne i den
 * aktuelle model — for en gæst altså uden levende. Personer uden fødselsår springes over; lighed → den først fundne.
 */
export function linjernesYngste(model: Model): Record<string, string> {
  const lin = model.lineage;
  const ud: Record<string, string> = {};
  if (!lin) return ud;
  const bedst: Record<string, number> = {};
  for (const raa of Object.keys(lin.byPerson)) {
    const id = model.canonicalIdById?.[raa] ?? raa;
    const born = model.byId[id]?.born;
    if (born == null) continue;
    for (const k of kanoniskeLinjer(lin, raa)) {
      if (bedst[k] == null || born > bedst[k]) { bedst[k] = born; ud[k] = id; }
    }
  }
  return ud;
}
