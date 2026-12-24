// Auth-helpers: tynd wrapper om supabase.auth + profiles-opslag. Ren mapping-logik
// (mapProfileRow) er adskilt så den kan unit-testes uden netværk.
import AsyncStorage from '@react-native-async-storage/async-storage';
import type { Session } from '@supabase/supabase-js';
import { supabase } from './supabase';

export type Rolle = 'redaktion' | 'medlem';
export type Profile = { rolle: Rolle; reventlowPersonId: string | null };

export function mapProfileRow(row: { rolle?: string; reventlow_person_id?: number | null } | null): Profile {
  const rolle: Rolle = row?.rolle === 'redaktion' ? 'redaktion' : 'medlem';
  const rid = row?.reventlow_person_id;
  return { rolle, reventlowPersonId: rid != null ? String(rid) : null };
}

export const ROLLE_UDFALD = 'Rollen kunne ikke hentes — prøv igen';

// Review 37 W6: et opslags-udfald må ALDRIG stille degradere en redaktør til »medlem«. Kun en
// rigtig, tom profil (ingen række) giver 'medlem'; en fejl kastes, så kalderen kan vise den.
export async function fetchProfile(userId: string): Promise<Profile> {
  if (!supabase) return { rolle: 'medlem', reventlowPersonId: null };
  let svar;
  try {
    svar = await supabase
      .from('profiles').select('rolle,reventlow_person_id').eq('id', userId).maybeSingle();
  } catch (e) {
    console.warn('[auth] rolleopslag fejlede:', e);
    throw new Error(ROLLE_UDFALD);
  }
  if (svar.error) {
    console.warn('[auth] rolleopslag fejlede:', svar.error);
    throw new Error(ROLLE_UDFALD);
  }
  return mapProfileRow(svar.data);
}

// Sessionen returneres med, så storen kan sætte session og rolle i ét skridt (ingen getSession efter await).
export async function signIn(email: string, password: string): Promise<{ userId: string; session: Session | null } & Profile> {
  if (!supabase) throw new Error('Supabase ikke konfigureret');
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });
  if (error) throw new Error(error.message);
  let prof: Profile;
  try {
    prof = await fetchProfile(data.user.id);
  } catch (e) {
    // Uden kendt rolle er brugeren hverken redaktør eller medlem: log ud igen, så »Log ind« kan prøves på ny.
    await signOut().catch(() => undefined);
    throw e;
  }
  return { userId: data.user.id, session: data.session, ...prof };
}

export async function signOut(): Promise<void> {
  if (!supabase) return;
  const { error } = await supabase.auth.signOut();
  if (!error) return;
  // Kan et udløbet login ikke fornys, giver klienten op, før den sletter det, og så ville brugeren blive logget ind igen, når nettet er
  // tilbage (som i web/src/data/auth.ts). Nøglen er den, supabase-js selv bruger.
  const noegle = `sb-${new URL(process.env.EXPO_PUBLIC_SUPABASE_URL as string).hostname.split('.')[0]}-auth-token`;
  await Promise.all([AsyncStorage.removeItem(noegle), AsyncStorage.removeItem(`${noegle}-code-verifier`)]);
  await supabase.auth.signOut(); // nu uden et login at forny: klienten melder SIGNED_OUT
}
