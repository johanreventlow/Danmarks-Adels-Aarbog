// Mobilens enkle linje-metadata: titel/slægtsnavn + én signeret våben-URL samt præsens-intro.
import { getAll, effektivtSlaegtsnavn, vaabenFarve } from '@daa/core';
import { signPaths } from '../lib/media';
import { supabase } from '../lib/supabase';

export type PresensLinjeInfo = {
  titel: string | null;
  slaegtsnavn: string | null;
  vaabenUrl: string | null;
};

type RawLineage = {
  id: number;
  kode: string | null;
  navn: string | null;
  slaegtsnavn: string | null;
  presens_kode: string | null;
  // Slægtsnavnet bor på slægts-roden og arves ned; en gren har typisk selv NULL.
  parent_lineage_id: number | null;
};
type RawRelation = { subjekt_id: number; objekt_id: number };
type RawMediaRelation = RawRelation & { kvalifikator?: { maerke?: boolean } | null };
type RawMedia = { id: number; storage_path: string | null };

// Nøgles på presens_kode, ikke kode: præsenslisten omnummererer kun nulevende linjer.
// Første signerbare afbildning uden mærke pr. våben vælges i relationsrækkefølgen.
export function mapPresensLinjer(
  lineageRows: RawLineage[],
  vaabenRel: RawRelation[],
  mediaRel: RawMediaRelation[],
  mediaRows: RawMedia[],
  signed: Map<string, string>,
): Record<string, PresensLinjeInfo> {
  const armIdByLineageId = new Map(vaabenRel.map((r) => [r.subjekt_id, r.objekt_id]));
  const mediaById = new Map(mediaRows.map((m) => [m.id, m]));
  const maerkeIder = new Set(mediaRel.filter((r) => r.kvalifikator?.maerke === true).map((r) => r.subjekt_id));
  const mediaByArmId = new Map<number, { id: number; maerke: boolean; uri: string | null }[]>();
  for (const rel of mediaRel) {
    const path = mediaById.get(rel.subjekt_id)?.storage_path;
    const medier = mediaByArmId.get(rel.objekt_id) ?? [];
    // maerke er koblingens eget flag; maerkeIder (alle våbens mærker) holder andre våbens mærker ude af farven.
    medier.push({ id: rel.subjekt_id, maerke: rel.kvalifikator?.maerke === true, uri: path ? signed.get(path) ?? null : null });
    mediaByArmId.set(rel.objekt_id, medier);
  }
  const out: Record<string, PresensLinjeInfo> = {};
  for (const lineage of lineageRows) {
    if (lineage.presens_kode == null) continue;
    const armId = armIdByLineageId.get(lineage.id);
    const medier = armId == null ? [] : mediaByArmId.get(armId) ?? [];
    const vaabenUrl = vaabenFarve(medier, (m) => !!m.uri, (m) => maerkeIder.has(m.id))?.uri ?? null;
    out[lineage.presens_kode] = {
      titel: lineage.navn,
      // Arvet, ikke råt: efter slægts-rod-migrationen er grenens egen slaegtsnavn NULL.
      slaegtsnavn: effektivtSlaegtsnavn(lineageRows, lineage.id),
      vaabenUrl,
    };
  }
  return out;
}

export async function fetchPresensLinjer(): Promise<Record<string, PresensLinjeInfo>> {
  if (!supabase) return {};
  const sb = supabase;
  const lineageRows = await getAll<RawLineage>(() =>
    sb.from('lineage').select('id,kode,navn,slaegtsnavn,presens_kode,parent_lineage_id').order('id'));
  const lineageIds = lineageRows.map((lineage) => lineage.id);
  const vaabenRel = lineageIds.length
    ? await getAll<RawRelation>(() =>
        sb.from('relation').select('subjekt_id,objekt_id')
          .eq('subjekt_type', 'lineage')
          .eq('objekt_type', 'coat_of_arms')
          .eq('rolle', 'vaaben')
          .in('subjekt_id', lineageIds)
          .order('id'))
    : [];
  const armIds = new Set(vaabenRel.map((rel) => rel.objekt_id));
  const mediaRel = armIds.size
    ? await getAll<RawMediaRelation>(() =>
        sb.from('relation').select('subjekt_id,objekt_id,kvalifikator')
          .eq('subjekt_type', 'media')
          .eq('objekt_type', 'coat_of_arms')
          .eq('rolle', 'afbildet')
          .order('id'))
    : [];
  const mediaIds = [...new Set(mediaRel.filter((rel) => armIds.has(rel.objekt_id)).map((rel) => rel.subjekt_id))];
  const mediaRows = mediaIds.length
    ? await getAll<RawMedia>(() =>
        sb.from('media').select('id,storage_path').in('id', mediaIds).order('id'))
    : [];
  const signed = await signPaths(
    mediaRows.map((media) => media.storage_path ?? '').filter(Boolean),
  );
  return mapPresensLinjer(lineageRows, vaabenRel, mediaRel, mediaRows, signed);
}

type RawIntroNarr = {
  id: number;
  tekst: string | null;
  source: { slags: string | null } | null;
};

export function pickPresensIntro(rows: RawIntroNarr[]): string | null {
  const candidates = rows.filter(
    (row) => row.source?.slags === 'præsens-intro' && (row.tekst ?? '').trim() !== '',
  );
  if (!candidates.length) return null;
  return [...candidates].sort((a, b) => b.id - a.id)[0].tekst;
}

export async function fetchPresensIntro(slaegtId: string | null): Promise<string | null> {
  if (!supabase || slaegtId == null) return null;
  const res = await supabase.from('narrative').select('id,tekst,source:source_id(slags)')
    .eq('subjekt_type', 'slaegt').eq('subjekt_id', Number(slaegtId)).eq('privat', false);
  if (res.error) throw res.error;
  const rows = (res.data ?? []) as unknown as RawIntroNarr[];
  return pickPresensIntro(rows);
}
