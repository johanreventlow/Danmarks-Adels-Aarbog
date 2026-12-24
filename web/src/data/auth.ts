// Redaktør-auth til web-arbejdsbordet. Supabase Auth (e-mail/adgangskode) via den eksisterende
// anon-klient; efter login bruger samme klient brugerens JWT automatisk til RPC-skrivning.
// Rollen slås op i `profiles` (redaktion → skriver direkte; øvrige → forslag til staging).
import { supabase } from '../supabase';
import { loginNoegle, tagRolle } from './tidligKreds';

export type Rolle = 'redaktion' | 'medlem' | string;
export type RedSession = { email: string; role: Rolle; userId: string };

export const ROLLE_UDFALD = 'ROLLE_UDFALD';
// Et udløbet login kunne ikke fornys (nettet eller login-tjenesten), men ligger der endnu: heller ikke en gæst.
export const LOGIN_UDFALD = 'LOGIN_UDFALD';

// Review 37 W6: et opslags-udfald må ALDRIG stille degradere en redaktør til »medlem« (så
// rettelser blev til forslag resten af sessionen). Kun en rigtig, tom profil giver 'medlem';
// en fejl kastes, så kalderen kan vise den og prøve igen.
// token: loginet, userId er læst sammen med. Uden det bruger klienten det login, der gælder, når kaldet sendes, og det kan være en anden brugers
// (skift i en anden fane): så giver opslaget ingen rækker, og en redaktør ville ligne et medlem.
async function rolleFor(userId: string, token?: string): Promise<Rolle> {
  let svar;
  try {
    const opslag = supabase.from('profiles').select('rolle').eq('id', userId);
    svar = await (token ? opslag.setHeader('Authorization', `Bearer ${token}`) : opslag).maybeSingle();
  } catch (e) {
    console.warn('[auth] rolleopslag fejlede:', e);
    throw new Error(ROLLE_UDFALD);
  }
  if (svar.error) {
    console.warn('[auth] rolleopslag fejlede:', svar.error);
    throw new Error(ROLLE_UDFALD);
  }
  return (svar.data?.rolle as Rolle) ?? 'medlem';
}

export async function signIn(email: string, password: string): Promise<RedSession> {
  const { data, error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
  if (error) throw new Error(error.message);
  const userId = data.user?.id ?? '';
  let role: Rolle;
  try {
    role = await rolleFor(userId, data.session?.access_token);
  } catch (e) {
    // Uden kendt rolle er brugeren hverken redaktør eller medlem: log ud igen, så »Log ind« kan prøves på ny.
    await signOut().catch(() => undefined);
    throw e;
  }
  return { email: data.user?.email ?? email.trim(), role, userId };
}

// Login-fejl i ord, læseren kan bruge. Supabase svarer på engelsk ("Invalid login credentials");
// den rå tekst logges, men vises ikke.
export function loginFejlTekst(e: unknown): string {
  const m = e instanceof Error ? e.message : String(e);
  if (/invalid login credentials/i.test(m)) return 'E-mail eller adgangskode er forkert.';
  if (/email not confirmed/i.test(m)) return 'E-mailadressen er ikke bekræftet endnu.';
  if (m === ROLLE_UDFALD) return 'Din rolle kunne ikke hentes. Prøv igen om lidt.';
  if (m === LOGIN_UDFALD) return 'Dit login kunne ikke fornys. Tjek din forbindelse, og genindlæs siden.';
  console.warn('[login] fejlede:', m);
  return 'Login lykkedes ikke. Prøv igen om lidt.';
}

// Abonnér på sessionsskift fra Supabase (udløb, logout i en anden fane, brugerskift). Callbacken må
// ikke selv kalde Supabase synkront (deadlock i supabase-js): udskyd opslag med setTimeout.
export function onAuthChange(cb: (event: string, userId: string | null) => void): () => void {
  const { data } = supabase.auth.onAuthStateChange((event, session) => cb(event, session?.user?.id ?? null));
  return () => data.subscription.unsubscribe();
}

export async function signOut(): Promise<void> {
  const { error } = await supabase.auth.signOut();
  if (!error) return;
  // Kan et udløbet login ikke fornys, giver klienten op, før den sletter det, og så ville hun blive logget ind igen, når nettet er tilbage.
  // Sker det, mens en fornyelse er på vej, kasserer klienten selv det nye login, når det gamle er væk (auth-js: commit guard).
  const noegle = loginNoegle(import.meta.env.VITE_SUPABASE_URL);
  try {
    for (const n of [noegle, `${noegle}-code-verifier`]) window.localStorage.removeItem(n);
  } catch { return; } // lageret er spærret: så ligger loginet kun i hukommelsen
  await supabase.auth.signOut(); // nu uden et login at forny: klienten melder SIGNED_OUT, også til de andre faner
}

// Genskab en eksisterende session ved sideindlæsning (Supabase persisterer JWT i localStorage).
// vedLogin kaldes, så snart loginet er læst, og før rollen slås op (null = ingen), så personens data kan hentes samtidig (#622).
export type Login = { userId: string; token: string };
export async function currentSession(vedLogin?: (login: Login | null) => void): Promise<RedSession | null> {
  const { data, error } = await supabase.auth.getSession();
  const s = data.session;
  const tidligRolle = tagRolle(s?.user.id ?? ''); // tages altid, så den ikke bliver liggende
  if (error) {
    console.warn('[auth] loginet kunne ikke fornys:', error);
    throw new Error(LOGIN_UDFALD);
  }
  vedLogin?.(s ? { userId: s.user.id, token: s.access_token } : null);
  if (!s) return null;
  return { email: s.user.email ?? '', role: (await tidligRolle) ?? await rolleFor(s.user.id, s.access_token), userId: s.user.id };
}
