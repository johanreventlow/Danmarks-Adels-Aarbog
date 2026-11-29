// Stamtræets fokus (spec docs/superpowers/specs/2026-11-29-stamtrae-fokus-design.md): hvem træet starter på, og
// listen »Senest set«. Rene regler, så web og mobil vælger ens; lagringen (localStorage / AsyncStorage) bor i apps.
import type { Model } from './types';

export const SENEST_SET_MAKS = 5;

/** Første kandidat, der findes i modellen (startkæden: seneste stamtræ-fokus → mig → slægtens stamfader). */
export function vaelgStartFokus(kandidater: readonly (string | null | undefined)[], findes: (id: string) => boolean): string | null {
  for (const k of kandidater) if (k && findes(k)) return k;
  return null;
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

/** Slægtens stamfader: første person uden forældre i modellen; ellers første person; tom model → null. */
export function slaegtensStamfader(model: Model): string | null {
  const rod = model.persons.find((p) => !(model.indexes.parentsByChild[p.id]?.length));
  return rod?.id ?? model.persons[0]?.id ?? null;
}
