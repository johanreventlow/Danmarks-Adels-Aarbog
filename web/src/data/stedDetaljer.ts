// Stedsdetaljer (bogens ord om stedet) pr. faktum. Personsiden bruger dem med det samme, kortet først senere (geoDatoer.ts).
import { getAll } from '@daa/core';
import type { Sb } from './forside/kilder';

type Id = string | number;

// Små id-lister holder hver forespørgsel inden for gæsternes tidsloft.
const BID = 200;
export const bidder = (liste: string[]) => Array.from({ length: Math.ceil(liste.length / BID) }, (_, i) => liste.slice(i * BID, (i + 1) * BID));

export async function hentGeoDetaljer(sb: Sb, factIds: Id[]): Promise<Record<string, string>> {
  const ids = [...new Set(factIds.map(String))];
  try {
    const raekker = (await Promise.all(bidder(ids).map((bid) => getAll<{ fact_id: Id; detalje: string | null }>(() =>
      sb.from('fact_steddetalje').select('fact_id,detalje').in('fact_id', bid).order('fact_id'))))).flat();
    return Object.fromEntries(raekker.flatMap(({ fact_id, detalje }) =>
      detalje?.trim() ? [[String(fact_id), detalje]] : []));
  } catch (e) {
    console.warn('[loadGeo] Stedsdetaljer kunne ikke hentes:', e);
    return {};
  }
}

// Samme detaljer, spurgt på personerne, så de kan hentes samtidig med deres stedfakta i stedet for bagefter (#622). null: kunne ikke spørges.
export async function hentPersonDetaljer(sb: Sb, personIds: number[]): Promise<Record<string, string> | null> {
  try {
    const { data, error } = await sb.from('fact_steddetalje').select('fact_id,detalje,fact!inner(subjekt_id)')
      .eq('fact.subjekt_type', 'person').in('fact.subjekt_id', personIds);
    if (error || !Array.isArray(data)) return null;
    return Object.fromEntries((data as unknown as { fact_id: Id; detalje: string }[]).map((r) => [String(r.fact_id), r.detalje]));
  } catch {
    return null;
  }
}
