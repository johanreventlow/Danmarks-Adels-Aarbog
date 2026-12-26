// Rækkerne fra `slaegt`: ét kald, delt af slægtslisten (useSlaegter.ts) og våbnene (public.ts). Glemmes ved login og logout.
import { getAll, type SlaegtRaekke } from '@daa/core';
import { supabase } from '../supabase';

let hentning: Promise<SlaegtRaekke[]> | null = null;

/** Afvises ved fejl; så spørger det næste kald igen. */
export function hentSlaegtRaekker(): Promise<SlaegtRaekke[]> {
  if (hentning) return hentning;
  const igang = getAll<SlaegtRaekke>(() => supabase.from('slaegt').select('id,slug,navn,sorteringsnavn,status').order('id'));
  hentning = igang;
  igang.catch(() => { if (hentning === igang) hentning = null; });
  return igang;
}

export function glemSlaegtRaekker(): void { hentning = null; }
