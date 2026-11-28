// Fødenavne (spec 2026-11-28): `fact` på person (faktatype fødenavn) → afklaret `conclusion` → valgt `assertion`.
// Spejl af web/src/data/foedenavne.ts. Tolerant: en fejl giver {} (statuslinjen vises da uden fødenavn).
import { byggFoedenavne, getAll } from '@daa/core';
import type { supabase } from '../lib/supabase';

type Id = number | string;

export async function fetchFoedenavne(sb: NonNullable<typeof supabase>): Promise<Record<string, string>> {
  try {
    const facts = await getAll<{ id: Id; subjekt_id: Id }>(() =>
      sb.from('fact').select('id,subjekt_id').eq('subjekt_type', 'person').eq('faktatype', 'fødenavn').order('id'));
    if (!facts.length) return {};
    const conclusions = await getAll<{ target_id: Id; valgt_assertion_id: Id | null }>(() =>
      sb.from('conclusion').select('target_id,valgt_assertion_id').eq('target_type', 'fact').eq('status', 'afklaret')
        .in('target_id', facts.map((f) => f.id)).order('id'));
    const assertionIds = conclusions.map((c) => c.valgt_assertion_id).filter((v): v is Id => v != null);
    if (!assertionIds.length) return {};
    const assertions = await getAll<{ id: Id; vaerdi_tekst: string | null }>(() =>
      sb.from('assertion').select('id,vaerdi_tekst').in('id', assertionIds).order('id'));
    return byggFoedenavne(facts, conclusions, assertions);
  } catch (e) {
    console.warn('[loadFromSupabase] fødenavne utilgængelige — statuslinjen uden fødenavn:', e);
    return {};
  }
}
