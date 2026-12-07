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

export async function hentGeoDatoer(sb: typeof supabase, factIds: Id[]): Promise<Record<string, GeoDato>> {
  const ids = [...new Set(factIds.map(String))];
  try {
    const konklusioner: Konklusion[] = [];
    for (let i = 0; i < ids.length; i += BID) {
      const bid = ids.slice(i, i + BID);
      konklusioner.push(...await getAll<Konklusion>(() =>
        sb.from('conclusion').select('target_id,valgt_assertion_id,status').eq('target_type', 'fact')
          .in('status', ['afklaret', 'omstridt']).in('target_id', bid).order('id')));
    }
    const assertionIds = [...new Set(konklusioner.flatMap((k) =>
      k.valgt_assertion_id == null ? [] : [String(k.valgt_assertion_id)]))];
    const assertions: Assertion[] = [];
    for (let i = 0; i < assertionIds.length; i += BID) {
      const bid = assertionIds.slice(i, i + BID);
      assertions.push(...await getAll<Assertion>(() =>
        sb.from('assertion').select('id,date_min,date_max,date_qualifier,date_certainty,date_raw')
          .in('id', bid).order('id')));
    }
    return datoRaekkerTilGeoDatoer(ids.map((id) => ({ id })), konklusioner, assertions);
  } catch (e) {
    console.warn('[loadGeo] Begivenhedsdatoer kunne ikke hentes:', e);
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
