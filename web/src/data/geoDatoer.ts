import { BESIDDELSE_ROLLER, datoRaekkerTilGeoDatoer, getAll, type GeoDato, type GeoEjerskab } from '@daa/core';
import type { supabase } from '../supabase';

type Id = string | number;
type Konklusion = Parameters<typeof datoRaekkerTilGeoDatoer>[1][number];
type Assertion = Parameters<typeof datoRaekkerTilGeoDatoer>[2][number];
type EjerskabsRaekke = Omit<GeoEjerskab, 'relationId' | 'personId' | 'estateId'> & {
  id: Id; subjekt_id: Id; objekt_id: Id;
};

// Små id-lister holder hver forespørgsel inden for gæsternes tidsloft.
const BID = 200;
const bidder = (liste: string[]) => Array.from({ length: Math.ceil(liste.length / BID) }, (_, i) => liste.slice(i * BID, (i + 1) * BID));

export async function hentGeoDatoer(sb: typeof supabase, factIds: Id[]): Promise<Record<string, GeoDato>> {
  const ids = [...new Set(factIds.map(String))];
  try {
    // Bidderne pr. tabel hentes samtidig: hver forespørgsel er lille, og kortet venter ikke på ti runder i træk.
    const konklusioner = (await Promise.all(bidder(ids).map((bid) => getAll<Konklusion>(() =>
      sb.from('conclusion').select('target_id,valgt_assertion_id,status').eq('target_type', 'fact')
        .in('status', ['afklaret', 'omstridt']).in('target_id', bid).order('id'))))).flat();
    const assertionIds = [...new Set(konklusioner.flatMap((k) =>
      k.valgt_assertion_id == null ? [] : [String(k.valgt_assertion_id)]))];
    const assertions = (await Promise.all(bidder(assertionIds).map((bid) => getAll<Assertion>(() =>
      sb.from('assertion').select('id,date_min,date_max,date_qualifier,date_certainty,date_raw')
        .in('id', bid).order('id'))))).flat();
    return datoRaekkerTilGeoDatoer(ids.map((id) => ({ id })), konklusioner, assertions);
  } catch (e) {
    console.warn('[loadGeo] Begivenhedsdatoer kunne ikke hentes:', e);
    return {};
  }
}

export async function hentGeoDetaljer(sb: typeof supabase, factIds: Id[]): Promise<Record<string, string>> {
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

export async function hentGeoEjerskaber(sb: typeof supabase): Promise<GeoEjerskab[]> {
  try {
    const rows = await getAll<EjerskabsRaekke>(() => sb.from('relation')
      .select('id,subjekt_id,objekt_id,ejerperiode_start_min,ejerperiode_start_max,ejerperiode_end_min,ejerperiode_end_max,ejerperiode_type')
      .eq('subjekt_type', 'person').eq('objekt_type', 'estate').in('rolle', BESIDDELSE_ROLLER).order('id'));
    return rows.map(({ id, subjekt_id, objekt_id, ...periode }) => ({
      relationId: String(id), personId: String(subjekt_id), estateId: String(objekt_id), ...periode,
    }));
  } catch (e) {
    console.warn('[loadGeo] Ejerskaber kunne ikke hentes:', e);
    return [];
  }
}
