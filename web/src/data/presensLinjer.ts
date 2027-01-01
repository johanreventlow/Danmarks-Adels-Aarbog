// Linje-metadata (titel/navn/våben) + dedikeret præsens-intro til Præsenslisten-visningen.
// Sideordnet presens.ts (som holder levende-flag + overhoved-ankre) — eget ansvar, egen fil.
import { supabase } from '../supabase';
import { getAll, effektivtSlaegtsnavn, vaabenFarve } from '@daa/core';
import { fetchObjectMedia, fetchVaabenAfbildninger, type MediaItem } from './media';

export type PresensLinjeInfo = { titel: string | null; slaegtsnavn: string | null; vaaben: MediaItem | null };

type RawLineage = {
  id: number; kode: string | null; navn: string | null; slaegtsnavn: string | null; presens_kode: string | null;
  // Slægtsnavnet bor på slægts-roden og arves ned; en gren har typisk selv NULL.
  parent_lineage_id: number | null;
};
type RawRelation = { subjekt_id: number; objekt_id: number };

// Ren mapper — testes uden Supabase. mediaByArm er keyet på coat_of_arms.id som streng
// (samme konvention som fetchObjectMedia's returtype).
//
// Nøgles på `presens_kode`, IKKE `kode` — præsenslistens "I"/"II" er redaktørens egen,
// løbende omnummerering af kun de nulevende linjer (uddøde linjer udelades og springes
// over), og matcher IKKE stamtræets faste `kode` (fx kode='IV' vises som "I linje" i
// præsenslisten, fordi kode='I' er en anden, uddød linje). Rækker uden `presens_kode`
// indgår ikke i præsenslisten og filtreres fra — ALDRIG fallback til `kode`, det ville
// kollidere (to linjer om samme nøgle).
export function mapPresensLinjer(
  lineageRows: RawLineage[],
  vaabenRel: RawRelation[],
  mediaByArm: Map<string, MediaItem[]>,
  andreMaerker: ReadonlySet<string> = new Set(),
): Record<string, PresensLinjeInfo> {
  const armIdByLineageId = new Map(vaabenRel.map((r) => [r.subjekt_id, r.objekt_id]));
  const maerkeIder = new Set(andreMaerker);
  for (const medier of mediaByArm.values()) {
    for (const m of medier) if (m.maerke === true) maerkeIder.add(m.id);
  }
  const out: Record<string, PresensLinjeInfo> = {};
  for (const l of lineageRows) {
    if (l.presens_kode == null) continue;
    const armId = armIdByLineageId.get(l.id);
    const media = armId != null ? mediaByArm.get(String(armId)) ?? [] : [];
    // Arvet, ikke råt: efter slægts-rod-migrationen er grenens egen slaegtsnavn NULL.
    out[l.presens_kode] = { titel: l.navn, slaegtsnavn: effektivtSlaegtsnavn(lineageRows, l.id), vaaben: vaabenFarve(media, (m) => !!m.url, (m) => maerkeIder.has(m.id)) };
  }
  return out;
}

export async function fetchPresensLinjer(): Promise<Record<string, PresensLinjeInfo>> {
  const lineageRows = await getAll<RawLineage>(() =>
    supabase.from('lineage').select('id,kode,navn,slaegtsnavn,presens_kode,parent_lineage_id').order('id'));
  const lineageIds = lineageRows.map((l) => l.id);
  const vaabenRel = lineageIds.length
    ? await getAll<RawRelation>(() =>
        supabase.from('relation').select('subjekt_id,objekt_id')
          .eq('subjekt_type', 'lineage').eq('objekt_type', 'coat_of_arms').eq('rolle', 'vaaben')
          .in('subjekt_id', lineageIds).order('id'))
    : [];
  const armIds = vaabenRel.map((r) => r.objekt_id);
  const mediaByArm = await fetchObjectMedia('coat_of_arms', armIds);
  const mediaIds = [...new Set([...mediaByArm.values()].flat().map((m) => Number(m.id)))];
  const afbildninger = await fetchVaabenAfbildninger(mediaIds);
  const maerkeIder = new Set(afbildninger.filter((r) => r.kvalifikator?.maerke === true).map((r) => String(r.subjekt_id)));
  return mapPresensLinjer(lineageRows, vaabenRel, mediaByArm, maerkeIder);
}

type RawIntroNarr = { id: number; tekst: string | null; source: { slags: string | null } | null };

// IKKE pickPreferredBio (packages/core) — den gater på BIO_SLAGS=Set(['DAA-udgave']) og ville
// stille afvise en 'præsens-intro'-kilde. Kun én kilde forventes i praksis; seneste id vinder
// defensivt hvis der alligevel skulle opstå flere.
export function pickPresensIntro(rows: RawIntroNarr[]): string | null {
  const cands = rows.filter((r) => r.source?.slags === 'præsens-intro' && (r.tekst ?? '').trim() !== '');
  if (!cands.length) return null;
  return [...cands].sort((a, b) => b.id - a.id)[0].tekst;
}

export async function fetchPresensIntro(): Promise<string | null> {
  // Håndfuld rækker (typisk kun 1 præsens-intro-kilde) — ingen getAll-paginering nødvendig.
  // Rå cast (samme mønster som fetchAbout/RawAboutRow i public.ts): Supabases genererede typer
  // for et embedded source_id(...)-join matcher ikke automatisk to-en-kardinalitet.
  //
  // subjekt_id=1 er en SENTINEL for "hele slægten" (SLAEGT_SUBJEKT_ID i redaktionRead), ikke en
  // fremmednøgle til lineage 1 — den følger derfor ikke med slægts-roden.
  const res = await supabase.from('narrative').select('id,tekst,source:source_id(slags)')
    .eq('subjekt_type', 'slaegt').eq('subjekt_id', 1).eq('privat', false);
  if (res.error) throw res.error;
  const rows = (res.data ?? []) as unknown as RawIntroNarr[];
  return pickPresensIntro(rows);
}
