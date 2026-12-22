// Én brugerhandling = én nøgle (#552). Nøglen sendes som header på handlingens skrivekald; databasen binder den til
// change_set'et, så udfaldet kan slås op, når svaret går tabt.
import type { HistorikSaet } from '@daa/core';
import { supabase } from '../supabase';

export const nyHandling = (): string => crypto.randomUUID();

export function medNoegle<B extends { setHeader(n: string, v: string): B }>(kald: B, noegle: string): B {
  return kald.setHeader('x-daa-handling', noegle);
}

export const INTET_SVAR = Symbol('intet svar');

/** Venter højst `ms` på svaret. Kaldet afbrydes ikke: det kan stadig nå frem til databasen bagefter. */
export function medFrist<T>(kald: PromiseLike<T>, ms: number): Promise<T | typeof INTET_SVAR> {
  return new Promise((resolve, reject) => {
    const ur = setTimeout(() => resolve(INTET_SVAR), ms);
    kald.then(
      (svar) => { clearTimeout(ur); resolve(svar); },
      (fejl) => { clearTimeout(ur); reject(fejl); },
    );
  });
}

export class UafklaretFejl extends Error {} // svaret kom aldrig, og intet blev fundet
/** Ændringen er fundet, men svaret, kalderen skal bruge, er tabt. `noegle`: handlingens nøgle, så kvitteringen kan slå den op. */
export class GemtUdenSvarFejl extends Error {
  constructor(besked: string, readonly noegle = '') { super(besked); }
}
export class LoggetUdFejl extends Error {
  /** `sendt`: mindst ét skrivekald i handlingen er sendt, så vi kan ikke love, at intet er gemt. */
  constructor(sendt = false) {
    super(sendt ? 'Du er logget ud. Se efter, om ændringen er gemt.' : 'Du er logget ud. Ændringen er ikke gemt.');
  }
}

/** Titlen på fejlvinduet: en gemt ændring må ikke hedde en fejl, og et ukendt udfald må ikke hedde hverken gemt eller fejlet. */
export function skriveFejlTitel(e: unknown, ellers: string): string {
  if (e instanceof GemtUdenSvarFejl) return 'Ændringen er gemt';
  if (e instanceof UafklaretFejl) return 'Vi ved ikke, om ændringen er gemt';
  return ellers;
}

/** Et delskridt, hvis svar ikke bruges: er det fundet i databasen, er det gennemført. */
export async function taalTabtSvar<T>(kald: Promise<T>): Promise<T | undefined> {
  try { return await kald; } catch (e) {
    if (e instanceof GemtUdenSvarFejl) return undefined;
    throw e;
  }
}

/** Spørges før hvert netværkstrin, så en handling ikke skriver videre under en anden bruger. */
export function kraevAktuel(erAktuel?: () => boolean, sendt = false): void {
  if (erAktuel && !erAktuel()) throw new LoggetUdFejl(sendt);
}

const OPSLAG_FRIST_MS = 10_000;

export async function hentMinHandling(noegle: string): Promise<{ saet: HistorikSaet[]; antal: number }> {
  const svar = await medFrist(supabase.rpc('red_min_handling', { p_noegle: noegle }), OPSLAG_FRIST_MS);
  if (svar === INTET_SVAR) throw new Error('Opslaget af handlingen svarede ikke.');
  if (svar.error) throw new Error(svar.error.message);
  const data = svar.data as { saet?: HistorikSaet[]; antal?: unknown } | null;
  if (typeof data?.antal !== 'number') throw new Error('Ugyldigt svar fra opslaget af handlingen.');
  return { saet: data.saet ?? [], antal: data.antal };
}
