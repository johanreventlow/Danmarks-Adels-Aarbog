import { dbIder, BESIDDELSE_ROLLER, datoRaekkerTilGeoDatoer, getAll, type GeoDato, type GeoEjerskab } from '@daa/core';
import type { supabase } from '../lib/supabase';
import { chunks } from './bidder';

type Id = string | number;
type Konklusion = Parameters<typeof datoRaekkerTilGeoDatoer>[1][number];
type Assertion = Parameters<typeof datoRaekkerTilGeoDatoer>[2][number];
type EjerskabsRaekke = Omit<GeoEjerskab, 'relationId' | 'personId' | 'estateId'> & { id: Id; subjekt_id: Id; objekt_id: Id };

// Små id-lister holder hver forespørgsel inden for gæsternes tidsloft.
const BID = 200;

export async function hentGeoDatoer(sb: NonNullable<typeof supabase>, factIds: Id[]): Promise<Record<string, GeoDato>> {
  const ids = [...new Set(factIds.map(String))];
  try {
    // Bidderne pr. tabel hentes samtidig: hver forespørgsel er lille, og kortet venter ikke på ti runder i træk.
    const konklusioner = (await Promise.all(chunks(ids, BID).map((bid) => getAll<Konklusion>(() =>
      sb.from('conclusion').select('target_id,valgt_assertion_id,status').eq('target_type', 'fact')
        .in('status', ['afklaret', 'omstridt']).in('target_id', dbIder(bid)).order('id'))))).flat();
    const assertionIds = [...new Set(konklusioner.flatMap((k) =>
      k.valgt_assertion_id == null ? [] : [String(k.valgt_assertion_id)]))];
    const assertions = (await Promise.all(chunks(assertionIds, BID).map((bid) => getAll<Assertion>(() =>
      sb.from('assertion').select('id,date_min,date_max,date_qualifier,date_certainty,date_raw')
        .in('id', dbIder(bid)).order('id'))))).flat();
    return datoRaekkerTilGeoDatoer(ids.map((id) => ({ id })), konklusioner, assertions);
  } catch (e) {
    console.warn('[loadGeo] Begivenhedsdatoer kunne ikke hentes:', e);
    return {};
  }
}

export async function hentGeoDetaljer(sb: NonNullable<typeof supabase>, factIds: Id[]): Promise<Record<string, string>> {
  const ids = [...new Set(factIds.map(String))];
  try {
    const raekker = (await Promise.all(chunks(ids, BID).map((bid) => getAll<{ fact_id: Id | null; detalje: string | null }>(() =>
      sb.from('fact_steddetalje').select('fact_id,detalje').in('fact_id', dbIder(bid)).order('fact_id'))))).flat();
    return Object.fromEntries(raekker.flatMap(({ fact_id, detalje }) =>
      detalje?.trim() ? [[String(fact_id), detalje]] : []));
  } catch (e) {
    console.warn('[loadGeo] Stedsdetaljer kunne ikke hentes:', e);
    return {};
  }
}

// Ejerperioderne hentes først, når kortet åbnes (som på web): opstartens person-relationer forbliver uændrede (#658:
// +370 KB ved opstart), og en fejl her koster kun årstallene — ikke embeder, ejere eller medielinks.
export async function hentGeoEjerskaber(sb: NonNullable<typeof supabase>): Promise<GeoEjerskab[]> {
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
