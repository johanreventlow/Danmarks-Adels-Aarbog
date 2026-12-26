// Handlingsnøglen (#860 R39-02, spejler web/src/data/handling.ts): databasen gemmer den på ændringssættet, så et gem, hvis svar
// gik tabt, kan slås op i stedet for at blive sendt igen.
import * as Crypto from 'expo-crypto';
import type { HistorikSaet } from '@daa/core';
import { supabase } from '../lib/supabase';

export const nyHandling = (): string => Crypto.randomUUID();

export function medNoegle<B extends { setHeader(n: string, v: string): B }>(kald: B, noegle: string): B {
  return kald.setHeader('x-daa-handling', noegle);
}

/** Oprettelsen står i databasen, men det, svaret skulle have givet kalderen (fx et id), er ukendt. Må ikke sendes igen. */
export class GemtUdenSvarFejl extends Error {}

const OPSLAG_GRAENSE_MS = 10_000;

/** Kaster, når opslaget ikke gav et rigtigt svar: kun et `antal` på 0 betyder »ikke gemt endnu«. Svaret rummer navne; log det aldrig. */
export async function hentMinHandling(noegle: string): Promise<{ saet: HistorikSaet[]; antal: number }> {
  if (!supabase) throw new Error('Supabase ikke konfigureret');
  let timer: ReturnType<typeof setTimeout>;
  const graense = new Promise<never>((_, afvis) => {
    timer = setTimeout(() => afvis(new Error('Opslaget af handlingen svarede ikke.')), OPSLAG_GRAENSE_MS);
  });
  const svar = await Promise.race([Promise.resolve(supabase.rpc('red_min_handling', { p_noegle: noegle })), graense])
    .finally(() => clearTimeout(timer));
  if (svar.error) throw new Error(svar.error.message);
  const data = svar.data as { saet?: HistorikSaet[]; antal?: unknown } | null;
  if (typeof data?.antal !== 'number') throw new Error('Ugyldigt svar fra opslaget af handlingen.');
  return { saet: data.saet ?? [], antal: data.antal };
}
