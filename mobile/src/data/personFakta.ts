// Personens fakta med kilde pr. udgave (paritetsplanens batch 7) — mobilens pendant til web's fakta-hentning i
// fetchPersonDetail (web/src/data/public.ts): RPC'en public_person_facts for den foldede persons medlems-id'er
// (physicalPersonIds, som web's personMemberIds) og opslaget af, hvem der har skrevet en oplysning (assertion + citation). Visningen bygges af
// @daa/core's byggUdgaveFakta med præcis samme input som web, så rækkerne er de samme.
//
// RPC'en har i dag intet loft på array-længden (docs/decisions.md, »Hul 1«); mobilen holder sig alligevel til få
// id'er pr. kald (FAKTA_BID), så et kald aldrig nærmer sig gæsternes 3 s-loft. En person har typisk 1-3 medlemmer.
// En fejl i RPC'en giver fejl = true (skærmen siger »Fakta kunne ikke hentes«); kildeopslaget er tolerant.
import {
  FAKTA_UDELADT, physicalPersonIds, REDAKTION_UNDTAGET, SLUKKET_ENIGHED, stedForFaktaFraRaekker, medForfaedre,
  type ForaeldreRaekke, type Model, type Provenance, type PublicPersonFactRow, type StedForFakta, type StedRaekke, type UdgaveFaktaInput,
} from '@daa/core';
import type { supabase } from '../lib/supabase';
import { chunks } from './bidder';
import { hentGeoDetaljer } from './geoDatoer';

export const FAKTA_BID = 20;
const CITATION_BID = 200;

type Sb = NonNullable<typeof supabase>;
export type PersonFaktaResultat = { input: UdgaveFaktaInput | null; fejl: boolean };

// Faktarækkerne for alle id'erne, i bidder à højst FAKTA_BID; null ved enhver fejl (også et kast i svarbehandlingen).
export async function hentFaktaRaekker(sb: Sb, personIds: readonly string[]): Promise<PublicPersonFactRow[] | null> {
  const numIds = [...new Set(personIds)].map(Number).filter((n) => !Number.isNaN(n));
  try {
    const ud: PublicPersonFactRow[] = [];
    for (const bid of chunks(numIds, FAKTA_BID)) {
      const res = await sb.rpc('public_person_facts', { p_person_ids: bid });
      if (!res || res.error || !Array.isArray(res.data)) return null;
      ud.push(...(res.data as PublicPersonFactRow[]));
    }
    return ud;
  } catch {
    return null;
  }
}

export type EgneKilder = { fritekstKilde: Record<string, string[]>; egneUdenKilde: ReadonlySet<string>; fejlet: boolean };
type RawPaastand = { id: number | string; uforanderlig: boolean | null; citation: { citat_tekst: string | null; source_id: number | null }[] | null };

// Hvem har skrevet de påstande, der hverken har kilde eller bogpost, og hvilken kildetekst hører til dem (#552) — port af
// web's fetchEgneKilder (samme select-streng). Kildetekst gives kun for valgte eller redaktørens egne påstande, og for
// navnene kun for valgte. Fejler én bid, er hele opslaget fejlet: tomme felter og fejlet = true; fakta står stadig.
export async function hentEgneKilder(sb: Sb, rows: readonly PublicPersonFactRow[]): Promise<EgneKilder> {
  const udenKilde = rows.filter((r) => r.source_id == null && !r.record_ref && !FAKTA_UDELADT.includes(r.faktatype));
  const ids = [...new Set(udenKilde.map((r) => r.assertion_id))];
  const tomt = (fejlet: boolean): EgneKilder => ({ fritekstKilde: {}, egneUdenKilde: new Set(), fejlet });
  if (!ids.length) return tomt(false);
  try {
    const valgte = new Set(udenKilde.filter((r) => r.chosen === true).map((r) => String(r.assertion_id)));
    const navne = new Set(udenKilde.filter((r) => REDAKTION_UNDTAGET.has(r.faktatype)).map((r) => String(r.assertion_id)));
    const fritekstKilde: Record<string, string[]> = {};
    const egne = new Set<string>();
    for (const bid of chunks(ids, CITATION_BID)) {
      const res = await sb.from('assertion').select('id,uforanderlig,citation(citat_tekst,source_id)').in('id', bid as number[]);
      if (res.error || !Array.isArray(res.data)) return tomt(true);
      for (const a of res.data as unknown as RawPaastand[]) {
        const id = String(a.id);
        const egen = a.uforanderlig === false;
        if (egen) egne.add(id);
        if (!valgte.has(id) && (!egen || navne.has(id))) continue;
        for (const c of a.citation ?? []) {
          // En note på en registreret kilde hører til redaktionen og vises ikke for læserne.
          if (c.source_id == null && c.citat_tekst?.trim()) (fritekstKilde[id] ??= []).push(c.citat_tekst);
        }
      }
    }
    return { fritekstKilde, egneUdenKilde: egne, fejlet: false };
  } catch {
    return tomt(true);
  }
}

// #687: personens faktums steder (fact.sted_id → place) og detaljer (fact_steddetalje) til faktumlinjen — port af web's
// fetchStedForFakta (samme select-streng, paritetstesten). Tolerant: enhver fejl, også en synkron, giver {}.
export async function hentStedForFakta(sb: Sb, personIds: readonly string[]): Promise<StedForFakta> {
  try {
    const numIds = [...new Set(personIds)].map(Number).filter((n) => !Number.isNaN(n));
    const res = await sb.from('fact').select('id,sted_id,faktatype,place:sted_id(navn,type,parent_id)')
      .eq('subjekt_type', 'person').in('subjekt_id', numIds).not('sted_id', 'is', null);
    if (!res || res.error || !Array.isArray(res.data)) return {};
    const raekker = res.data as unknown as StedRaekke[];
    const kort = stedForFaktaFraRaekker(raekker, await hentGeoDetaljer(sb, raekker.map((r) => r.id)));
    // #731: forælderkæden til uenighedsnoterne; fejl giver kaedeUkendt, aldrig {}
    return await medForfaedre(kort, async (ids) => {
      const r = await sb.from('place').select('id,parent_id').in('id', ids);
      return !r || r.error || !Array.isArray(r.data) ? null : (r.data as ForaeldreRaekke[]);
    });
  } catch {
    return {};
  }
}

// Input til byggUdgaveFakta — samme felter som web (public.ts: rows, udgaver, udgaveForPersonRaekke, fritekstKilde,
// egneUdenKilde, kildeopslagFejlet, SLUKKET_ENIGHED, stedForFakta).
export function byggFaktaInput(
  rows: PublicPersonFactRow[],
  model: Pick<Model, 'udgaver' | 'udgaveForPersonRaekke'>,
  kilder: EgneKilder,
  stedForFakta?: StedForFakta,
): UdgaveFaktaInput {
  return {
    rows,
    udgaver: model.udgaver ?? [],
    udgaveForPersonRaekke: model.udgaveForPersonRaekke ?? {},
    fritekstKilde: kilder.fritekstKilde,
    egneUdenKilde: kilder.egneUdenKilde,
    ...(kilder.fejlet ? { kildeopslagFejlet: true as const } : {}),
    slukketEnighed: SLUKKET_ENIGHED,
    ...(stedForFakta ? { stedForFakta } : {}),
  };
}

export async function hentPersonFakta(
  sb: Sb | null,
  canonicalId: string,
  mergedFrom: readonly Provenance[] | undefined,
  model: Pick<Model, 'udgaver' | 'udgaveForPersonRaekke'>,
): Promise<PersonFaktaResultat> {
  if (!sb) return { input: null, fejl: true };
  const ids = physicalPersonIds(canonicalId, mergedFrom);
  // #687: stedene hentes parallelt med fakta-RPC'en (tolerant, giver {} ved fejl)
  const [rows, steder] = await Promise.all([hentFaktaRaekker(sb, ids), hentStedForFakta(sb, ids)]);
  if (rows === null) return { input: null, fejl: true };
  const kilder = await hentEgneKilder(sb, rows);
  return { input: byggFaktaInput(rows, model, kilder, steder), fejl: false };
}
