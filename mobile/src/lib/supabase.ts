// Supabase-klient. url-polyfill SKAL importeres før supabase-js i RN, ellers brækker
// fetch/URL (advisor 2026-06-23). AsyncStorage som auth-storage så session (og senere
// profiles.reventlow_person_id) overlever app-genstart.
import type { Database } from '@daa/core';
import 'react-native-url-polyfill/auto';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { createClient } from '@supabase/supabase-js';

// Anon/publishable-nøgle er offentlig by design (RLS gater læseadgang) — men holdes i env,
// ikke hardcoded. Sæt i mobile/.env via EXPO_PUBLIC_-prefix (eksponeres i klient-bundlen).
const url = process.env.EXPO_PUBLIC_SUPABASE_URL;
const anonKey = process.env.EXPO_PUBLIC_SUPABASE_ANON_KEY;

if (!url || !anonKey) {
  // Kaster ikke — loaderen viser en fejlbesked, hvis klienten mangler.
  console.warn(
    '[supabase] EXPO_PUBLIC_SUPABASE_URL / _ANON_KEY mangler — ingen data kan hentes.',
  );
}

export const supabaseEnabled = Boolean(url && anonKey);

export const supabase = supabaseEnabled
  ? createClient<Database>(url as string, anonKey as string, {
      auth: {
        storage: AsyncStorage,
        autoRefreshToken: true,
        persistSession: true,
        detectSessionInUrl: false,
      },
    })
  : null;

// Gæsteklient uden session (ingen persistering, ingen token-fornyelse): data hentet med den er det, en anon-bruger
// ser, uanset om telefonen har en gemt login-session. Egen storageKey, så den aldrig rører den delte klients
// session. Memoiseret, så `sb === sessionsloesKlient()` er et strukturelt mærke i indlæsningen.
let sessionsloes: NonNullable<typeof supabase> | null | undefined;
export function sessionsloesKlient(): NonNullable<typeof supabase> | null {
  if (sessionsloes !== undefined) return sessionsloes;
  sessionsloes = supabaseEnabled
    ? createClient<Database>(url as string, anonKey as string, {
        auth: {
          persistSession: false,
          autoRefreshToken: false,
          detectSessionInUrl: false,
          storageKey: 'daa-gaest',
        },
      })
    : null;
  return sessionsloes;
}
