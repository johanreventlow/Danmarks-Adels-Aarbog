import { BESIDDELSE_ROLLER, datoRaekkerTilGeoDatoer, getAll, type GeoDato, type GeoEjerskab } from '@daa/core';
import type { supabase } from '../lib/supabase';
import { chunks } from './bidder';
import type { RawRelation } from './types';

type Id = string | number;
type Konklusion = Parameters<typeof datoRaekkerTilGeoDatoer>[1][number];
type Assertion = Parameters<typeof datoRaekkerTilGeoDatoer>[2][number];

// Små id-lister holder hver forespørgsel inden for gæsternes tidsloft.
const BID = 200;

export async function hentGeoDatoer(sb: NonNullable<typeof supabase>, factIds: Id[]): Promise<Record<string, GeoDato>> {
  const ids = [...new Set(factIds.map(String))];
  try {
    // Bidderne pr. tabel hentes samtidig: hver forespørgsel er lille, og kortet venter ikke på ti runder i træk.
    const konklusioner = (await Promise.all(chunks(ids, BID).map((bid) => getAll<Konklusion>(() =>
      sb.from('conclusion').select('target_id,valgt_assertion_id,status').eq('target_type', 'fact')
        .in('status', ['afklaret', 'omstridt']).in('target_id', bid).order('id'))))).flat();
    const assertionIds = [...new Set(konklusioner.flatMap((k) =>
      k.valgt_assertion_id == null ? [] : [String(k.valgt_assertion_id)]))];
    const assertions = (await Promise.all(chunks(assertionIds, BID).map((bid) => getAll<Assertion>(() =>
      sb.from('assertion').select('id,date_min,date_max,date_qualifier,date_certainty,date_raw')
        .in('id', bid).order('id'))))).flat();
    return datoRaekkerTilGeoDatoer(ids.map((id) => ({ id })), konklusioner, assertions);
  } catch (e) {
    console.warn('[loadGeo] Begivenhedsdatoer kunne ikke hentes:', e);
    return {};
  }
}

export function geoEjerskaberFraRelationer(relations: RawRelation[]): GeoEjerskab[] {
  return relations.flatMap((r) => {
    if (r.id == null || r.subjekt_type !== 'person' || r.objekt_type !== 'estate'
      || r.rolle == null || !BESIDDELSE_ROLLER.includes(r.rolle)) return [];
    return [{
      relationId: String(r.id), personId: String(r.subjekt_id), estateId: String(r.objekt_id),
      ejerperiode_start_min: r.ejerperiode_start_min ?? null,
      ejerperiode_start_max: r.ejerperiode_start_max ?? null,
      ejerperiode_end_min: r.ejerperiode_end_min ?? null,
      ejerperiode_end_max: r.ejerperiode_end_max ?? null,
      ejerperiode_type: r.ejerperiode_type ?? null,
    }];
  });
}
