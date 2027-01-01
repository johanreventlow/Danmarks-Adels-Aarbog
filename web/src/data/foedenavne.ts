// Fødenavne (spec 2026-11-28): `fact` på person (faktatype fødenavn) → afklaret `conclusion` → valgt `assertion`.
// Spejl af adelsnavn.ts. Tolerant: fejl eller manglende data giver {} (statuslinjen vises da uden fødenavn).
import { dbIder, byggFoedenavne, getAll } from '@daa/core';
import { supabase } from '../supabase';

type Id = number | string;

export async function fetchFoedenavne(): Promise<Record<string, string>> {
  try {
    const facts = await getAll<{ id: Id; subjekt_id: Id }>(() =>
      supabase.from('fact').select('id,subjekt_id').eq('subjekt_type', 'person').eq('faktatype', 'fødenavn').order('id'));
    if (!facts.length) return {};
    const conclusions = await getAll<{ target_id: Id; valgt_assertion_id: Id | null }>(() =>
      supabase.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret')
        .in('target_id', dbIder(facts.map((f) => f.id))).order('id'));
    const assertionIds = conclusions.map((c) => c.valgt_assertion_id).filter((v): v is Id => v != null);
    if (!assertionIds.length) return {};
    const assertions = await getAll<{ id: Id; vaerdi_tekst: string | null }>(() =>
      supabase.from('assertion').select('id,vaerdi_tekst').in('id', dbIder(assertionIds)).order('id'));
    return byggFoedenavne(facts, conclusions, assertions);
  } catch (e) {
    console.warn('[loadModel] fødenavne utilgængelige — statuslinjen uden fødenavn:', e);
    return {};
  }
}
