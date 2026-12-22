// Ændringshistorikken: `hentHistorik` læser `red_historik` (panelet, #552).
// Redaktøren arbejder i det RÅ id-rum (loadModel({ collapse: false })), så historikken slås op på det rå person-id —
// ingen samme_som-kanonisering her (skrive-id-rummet).
import type { HistorikSaet } from '@daa/core';
import { supabase } from '../supabase';

export type HistorikType = 'person' | 'estate' | 'family' | 'organisation' | 'place' | 'source' | 'coat_of_arms' | 'media'
  | 'lineage' | 'slaegt';

/** En posts historik (`red_historik`), nyeste først. `foerId` = forrige sides `naeste_foer_id`. */
export async function hentHistorik(type: HistorikType, id: string, foerId?: number | null): Promise<{ saet: HistorikSaet[]; naeste_foer_id: number | null }> {
  const { data, error } = await supabase.rpc('red_historik', {
    p_type: type, p_id: Number(id), p_limit: 50, ...(foerId != null ? { p_foer_id: foerId } : {}),
  });
  if (error) throw new Error(error.message);
  const svar = data as { saet?: HistorikSaet[]; naeste_foer_id?: number | null } | null;
  if (!Array.isArray(svar?.saet)) throw new Error('Ugyldigt svar fra historikken.');
  return { saet: svar.saet, naeste_foer_id: svar.naeste_foer_id ?? null };
}
