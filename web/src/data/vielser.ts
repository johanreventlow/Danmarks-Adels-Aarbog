// Vielsesdatoer til »Gift med« på personsiden: fact (familie, vielse) → conclusion (valgt påstand) → assertion
// (date_min/date_max). Gæster må læse de tre tabeller (RLS), så der kræves ingen ny RPC. Nøglen er family-id'et
// fra familieIderForPerson; værdien er færdig tekst fra fmtVielse. Familier uden brugbar dato udelades.
// Enhver fejl giver {}: siden viser så bare ingen ⚭, og familien er stadig korrekt.
import { dbIder, getAll, medForfaedre, parKilderPrFamilie, stedForFaktaFraRaekker, vielsesDatoerPrFamilie, vielsesStederPrFamilie, type ForaeldreRaekke, type ParKilder, type StedRaekke, type VielsesSted } from '@daa/core';
import { supabase } from '../supabase';

type Id = number | string;

export async function hentVielsesDatoer(familyIds: string[]): Promise<Record<string, string>> {
  if (!familyIds.length) return {};
  try {
    const facts = await getAll<{ id: Id; subjekt_id: Id }>(() =>
      supabase.from('fact').select('id,subjekt_id').eq('subjekt_type', 'family').eq('faktatype', 'vielse')
        .in('subjekt_id', dbIder(familyIds)).order('id'));
    if (!facts.length) return {};
    const konkl = await getAll<{ target_id: Id; valgt_assertion_id: Id | null }>(() =>
      supabase.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact')
        .in('status', ['afklaret', 'omstridt']).in('target_id', dbIder(facts.map((f) => f.id))).order('id'));
    const assertionIds = konkl.map((c) => c.valgt_assertion_id).filter((v): v is Id => v != null);
    if (!assertionIds.length) return {};
    const assertions = await getAll<{ id: Id; date_min: string | null; date_max: string | null; date_qualifier?: string | null; date_raw?: string | null }>(() =>
      supabase.from('assertion').select('id,date_min,date_max,date_qualifier,date_raw').in('id', dbIder(assertionIds)).order('id'));
    return vielsesDatoerPrFamilie(facts, konkl, assertions);
  } catch {
    return {};
  }
}

// #737: vielsesstedet pr. familie (fact.sted_id → place, som personens egne fakta, #687/#731) og de kilder, påstandene på
// faktummet er citeret fra (assertion → citation), så core kan afgøre udgaven. Tre-fire samlede opslag, ingen N+1.
// Tolerant: fejl i stedopslaget giver {} (datoen står alene); fejl i kilderne giver steder uden kilder (udgaven ukendt,
// så core gætter ikke); fejl i forælderkæden giver ukendt kæde (ingen uenighed).
// vedUkendt kaldes, når svaret ikke dækker alle steder (opslaget fejlede, eller en familie har flere uenige vielsessteder,
// som udelades), så en manglende familie ikke forveksles med »ingen steder«.
export async function hentVielsesSteder(familyIds: string[], vedUkendt?: () => void): Promise<Record<string, VielsesSted>> {
  if (!familyIds.length) return {};
  try {
    const facts = await getAll<StedRaekke & { subjekt_id: Id }>(() =>
      supabase.from('fact').select('id,subjekt_id,sted_id,faktatype,place:sted_id(navn,type,parent_id)')
        .eq('subjekt_type', 'family').eq('faktatype', 'vielse').in('subjekt_id', dbIder(familyIds)).not('sted_id', 'is', null).order('id'));
    if (!facts.length) return {};
    const kort = await medForfaedre(stedForFaktaFraRaekker(facts), async (ids) => {
      const r = await supabase.from('place').select('id,parent_id').in('id', ids);
      return !r || r.error || !Array.isArray(r.data) ? null : (r.data as ForaeldreRaekke[]);
    });
    const kilder: Record<string, string[]> = {};
    try {
      const assertions = await getAll<{ id: Id; target_id: Id }>(() =>
        supabase.from('assertion').select('id,target_id').eq('target_type', 'fact').in('target_id', dbIder(facts.map((f) => f.id))).order('id'));
      const faktaByAssertion = new Map(assertions.map((a) => [String(a.id), String(a.target_id)]));
      if (assertions.length) {
        const cits = await getAll<{ id: Id; assertion_id: Id | null; source_id: Id | null }>(() =>
          supabase.from('citation').select('id,assertion_id,source_id').in('assertion_id', dbIder(assertions.map((a) => a.id))).order('id'));
        for (const c of cits) {
          const fakta = faktaByAssertion.get(String(c.assertion_id));
          if (fakta && c.source_id != null) (kilder[fakta] ??= []).push(String(c.source_id));
        }
      }
    } catch {
      // udgaven forbliver ukendt
    }
    const steder = vielsesStederPrFamilie(facts.map((f) => ({ id: f.id, subjekt_id: f.subjekt_id })), kort, kilder);
    if (facts.some((f) => !steder[String(f.subjekt_id)])) vedUkendt?.();
    return steder;
  } catch {
    vedUkendt?.();
    return {};
  }
}

// De kilder, parrets vielse og skilsmisse er citeret fra (fact → conclusion og assertion → citation), så en uenig
// dato kan tilskrives sin udgave. Tolerant: fejl giver {}, og så står datoen uden note.
export async function hentParKilder(familyIds: string[]): Promise<Record<string, ParKilder>> {
  if (!familyIds.length) return {};
  try {
    const facts = await getAll<{ id: Id; subjekt_id: Id; faktatype: string }>(() =>
      supabase.from('fact').select('id,subjekt_id,faktatype').eq('subjekt_type', 'family').in('faktatype', ['vielse', 'skilsmisse'])
        .in('subjekt_id', dbIder(familyIds)).order('id'));
    if (!facts.length) return {};
    const konkl = await getAll<{ target_id: Id; valgt_assertion_id: Id | null }>(() =>
      supabase.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact')
        .in('status', ['afklaret', 'omstridt']).in('target_id', dbIder(facts.map((f) => f.id))).order('id'));
    const assertions = await getAll<{ id: Id; target_id: Id }>(() =>
      supabase.from('assertion').select('id,target_id').eq('target_type', 'fact').in('target_id', dbIder(facts.map((f) => f.id))).order('id'));
    if (!assertions.length) return {};
    const citationer = await getAll<{ assertion_id: Id | null; source_id: Id | null }>(() =>
      supabase.from('citation').select('assertion_id,source_id').in('assertion_id', dbIder(assertions.map((a) => a.id))).order('id'));
    return parKilderPrFamilie(facts, konkl, assertions, citationer);
  } catch {
    return {};
  }
}
