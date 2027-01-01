// Slægternes våben fra databasen; kaldes gennem public.ts, der gør en fejl til en tom visning.
import { getAll, type VaabenKobling, type VaabenRaekke } from '@daa/core';
import { supabase } from '../supabase';
import { fetchMediaAfSlags, fetchObjectMedia, type MediaItem } from './media';
import type { VaabenGrundlag } from './public';
import { hentSlaegtRaekker } from './slaegtRaekker';

async function laesVaabenRaekker(): Promise<VaabenRaekke[]> {
  const rows = await getAll<{ id: number; blasonering: string | null; note: string | null }>(() =>
    supabase.from('coat_of_arms').select('id,blasonering,note').order('id'));
  return rows.map((r) => ({ id: String(r.id), blasonering: r.blasonering ?? '', note: r.note ?? '' }));
}

export async function laesVaabenGrundlag(): Promise<VaabenGrundlag> {
  const [vaaben, relationer, linjer, slaegter] = await Promise.all([
    laesVaabenRaekker(),
    getAll<{ subjekt_type: string; subjekt_id: number; objekt_id: number }>(() =>
      supabase.from('relation').select('subjekt_type,subjekt_id,objekt_id')
        .in('subjekt_type', ['slaegt', 'lineage']).eq('objekt_type', 'coat_of_arms').eq('rolle', 'vaaben').order('id')),
    getAll<{ id: number; navn: string | null; kode: string | null; slaegt_id: number | null }>(() =>
      supabase.from('lineage').select('id,navn,kode,slaegt_id').order('kode', { ascending: true }).order('id')),
    hentSlaegtRaekker(),
  ]);
  // Galleriet må kun vises, når mærkekoblingerne kunne læses.
  const medier = await fetchObjectMedia('coat_of_arms', vaaben.map((v) => Number(v.id)), { kastVedFejl: true });
  return {
    vaaben,
    koblinger: relationer.map((r) => ({ ejerType: r.subjekt_type as VaabenKobling['ejerType'], ejerId: String(r.subjekt_id), vaabenId: String(r.objekt_id) })),
    medierPrVaaben: Object.fromEntries(medier),
    linjer: linjer.map((l) => ({ id: String(l.id), navn: l.navn ?? 'Linje uden navn', kode: l.kode, slaegtId: l.slaegt_id == null ? null : String(l.slaegt_id) })),
    slaegtIdBySlug: Object.fromEntries(slaegter.flatMap((s) => (s.slug ? [[s.slug, String(s.id)]] : []))),
  };
}

export const laesVaabenGalleri = (): Promise<MediaItem[]> => fetchMediaAfSlags('våben', { udeladVaabenAfbildninger: true });
