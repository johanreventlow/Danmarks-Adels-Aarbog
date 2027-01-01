// Vielsesdatoer til »⚭« ved ægtefællen på personskærmen (paritetsplanens batch 6) — mobilens pendant til web's
// web/src/data/vielser.ts: fact (familie, vielse) → conclusion (valgt påstand) → assertion (date_min/date_max).
// Gæster må læse de tre tabeller (RLS), så der kræves ingen RPC. Sammenstillingen er delt (vielsesDatoerPrFamilie i
// @daa/core); hentningen er mobilens egen og deler hver id-liste i bidder à højst 200 (gæsteloftet 3 s pr. kald).
// Tolerant: enhver fejl, eller ingen klient, giver {} — så står der bare ingen ⚭, og familien er stadig korrekt.
import {
  dbIder, familieIderForPerson, getAll, medForfaedre, parKilderPrFamilie, stedForFaktaFraRaekker, vielsesDatoerPrFamilie, vielsesStederPrFamilie,
  type ForaeldreRaekke, type ModelIndexes, type ParKilder, type StedRaekke, type VielsesSted,
} from '@daa/core';
import type { supabase } from '../lib/supabase';
import { chunks } from './bidder';

type Id = number | string;
type FactRow = { id: Id; subjekt_id: Id };
type KonklRow = { target_id: Id; valgt_assertion_id: Id | null };
type AssertionRow = { id: Id; date_min: string | null; date_max: string | null; date_qualifier?: string | null; date_raw?: string | null };

export const VIELSE_BID = 200;

export async function hentVielsesDatoer(sb: NonNullable<typeof supabase> | null, familyIds: string[]): Promise<Record<string, string>> {
  if (!sb || !familyIds.length) return {};
  try {
    const facts: FactRow[] = [];
    for (const bid of chunks([...new Set(familyIds)], VIELSE_BID)) {
      facts.push(...await getAll<FactRow>(() =>
        sb.from('fact').select('id,subjekt_id').eq('subjekt_type', 'family').eq('faktatype', 'vielse')
          .in('subjekt_id', dbIder(bid)).order('id')));
    }
    if (!facts.length) return {};
    const konkl: KonklRow[] = [];
    for (const bid of chunks(facts.map((f) => f.id), VIELSE_BID)) {
      konkl.push(...await getAll<KonklRow>(() =>
        sb.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact')
          .in('status', ['afklaret', 'omstridt']).in('target_id', dbIder(bid)).order('id')));
    }
    const assertionIds = [...new Set(konkl.map((c) => c.valgt_assertion_id).filter((v): v is Id => v != null))];
    if (!assertionIds.length) return {};
    const assertions: AssertionRow[] = [];
    for (const bid of chunks(assertionIds, VIELSE_BID)) {
      assertions.push(...await getAll<AssertionRow>(() =>
        sb.from('assertion').select('id,date_min,date_max,date_qualifier,date_raw').in('id', dbIder(bid)).order('id')));
    }
    return vielsesDatoerPrFamilie(facts, konkl, assertions);
  } catch {
    return {};
  }
}

// Personens ægteskabsfamilier (family-id'er) til hentningen ovenfor, sorteret, så nøglen er stabil.
export function vielsesFamilier(indexes: ModelIndexes, personId: string): string[] {
  return [...new Set(familieIderForPerson(indexes, personId).aegteskaber.map((a) => a.familyId))].sort();
}

// #737: vielsesstedet pr. familie (fact.sted_id → place, som web) og de kilder, påstandene på faktummet er citeret fra
// (assertion → citation), så core kan afgøre udgaven. Bidder à højst 200. Tolerant: fejl i stedopslaget giver {};
// fejl i kilderne giver steder uden kilder (udgaven ukendt, core gætter ikke); fejl i forælderkæden giver ukendt kæde.
export async function hentVielsesSteder(sb: NonNullable<typeof supabase> | null, familyIds: string[]): Promise<Record<string, VielsesSted>> {
  if (!sb || !familyIds.length) return {};
  try {
    const facts: (StedRaekke & { subjekt_id: Id })[] = [];
    for (const bid of chunks([...new Set(familyIds)], VIELSE_BID)) {
      facts.push(...await getAll<StedRaekke & { subjekt_id: Id }>(() =>
        sb.from('fact').select('id,subjekt_id,sted_id,faktatype,place:sted_id(navn,type,parent_id)')
          .eq('subjekt_type', 'family').eq('faktatype', 'vielse').in('subjekt_id', dbIder(bid)).not('sted_id', 'is', null).order('id')));
    }
    if (!facts.length) return {};
    const kort = await medForfaedre(stedForFaktaFraRaekker(facts), async (ids) => {
      const ud: ForaeldreRaekke[] = [];
      for (const bid of chunks(ids, VIELSE_BID)) {
        const r = await sb.from('place').select('id,parent_id').in('id', bid);
        if (!r || r.error || !Array.isArray(r.data)) return null;
        ud.push(...(r.data as ForaeldreRaekke[]));
      }
      return ud;
    });
    const kilder: Record<string, string[]> = {};
    try {
      const assertions: { id: Id; target_id: Id }[] = [];
      for (const bid of chunks(facts.map((f) => f.id), VIELSE_BID)) {
        assertions.push(...await getAll<{ id: Id; target_id: Id }>(() =>
          sb.from('assertion').select('id,target_id').eq('target_type', 'fact').in('target_id', dbIder(bid)).order('id')));
      }
      const faktaByAssertion = new Map(assertions.map((a) => [String(a.id), String(a.target_id)]));
      for (const bid of chunks(assertions.map((a) => a.id), VIELSE_BID)) {
        const cits = await getAll<{ id: Id; assertion_id: Id | null; source_id: Id | null }>(() =>
          sb.from('citation').select('id,assertion_id,source_id').in('assertion_id', dbIder(bid)).order('id'));
        for (const c of cits) {
          const fakta = faktaByAssertion.get(String(c.assertion_id));
          if (fakta && c.source_id != null) (kilder[fakta] ??= []).push(String(c.source_id));
        }
      }
    } catch {
      // udgaven forbliver ukendt
    }
    return vielsesStederPrFamilie(facts.map((f) => ({ id: f.id, subjekt_id: f.subjekt_id })), kort, kilder);
  } catch {
    return {};
  }
}

// De kilder, parrets vielse og skilsmisse er citeret fra (fact → conclusion og assertion → citation), så en uenig
// dato kan tilskrives sin udgave. Tolerant: fejl giver {}, og så står datoen uden note.
export async function hentParKilder(sb: NonNullable<typeof supabase> | null, familyIds: string[]): Promise<Record<string, ParKilder>> {
  if (!sb || !familyIds.length) return {};
  try {
    const facts: (FactRow & { faktatype: string })[] = [];
    for (const bid of chunks([...new Set(familyIds)], VIELSE_BID)) {
      facts.push(...await getAll<FactRow & { faktatype: string }>(() =>
        sb.from('fact').select('id,subjekt_id,faktatype').eq('subjekt_type', 'family').in('faktatype', ['vielse', 'skilsmisse'])
          .in('subjekt_id', dbIder(bid)).order('id')));
    }
    if (!facts.length) return {};
    const konkl: KonklRow[] = [];
    for (const bid of chunks(facts.map((f) => f.id), VIELSE_BID)) {
      konkl.push(...await getAll<KonklRow>(() =>
        sb.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact')
          .in('status', ['afklaret', 'omstridt']).in('target_id', dbIder(bid)).order('id')));
    }
    const assertions: { id: Id; target_id: Id }[] = [];
    for (const bid of chunks(facts.map((f) => f.id), VIELSE_BID)) {
      assertions.push(...await getAll<{ id: Id; target_id: Id }>(() =>
        sb.from('assertion').select('id,target_id').eq('target_type', 'fact').in('target_id', dbIder(bid)).order('id')));
    }
    const citationer: { assertion_id: Id | null; source_id: Id | null }[] = [];
    for (const bid of chunks(assertions.map((a) => a.id), VIELSE_BID)) {
      citationer.push(...await getAll<{ assertion_id: Id | null; source_id: Id | null }>(() =>
        sb.from('citation').select('assertion_id,source_id').in('assertion_id', dbIder(bid)).order('id')));
    }
    return parKilderPrFamilie(facts, konkl, assertions, citationer);
  } catch {
    return {};
  }
}
