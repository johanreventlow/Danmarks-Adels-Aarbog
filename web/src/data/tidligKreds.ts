// Personens kreds, hentet mens appen er på vej (#622 trin 4). Startfilen kalder begynd(); appen tager svaret med tag(), som kun giver det til
// den bruger, det er hentet for. Modulet ligger i startfilen, så begge har det samme eksemplar; derfor ingen tunge imports her.
//
// Der spørges med det gemte login, når det er gyldigt, og som gæst, når der intet er. En fejl er »intet svar« (null): appen spørger så selv, og
// læseren ser den aldrig.
import { parseFolgesvendPath } from './nav';

export type TidligtSvar = { data: unknown; error: null };
type Loefte = Promise<TidligtSvar | null>;

let kreds: { id: string; bruger: string | null; svar: Loefte } | null = null; // bruger: den, svaret er hentet for; null = gæst
let rolle: { bruger: string; svar: Promise<string | null> } | null = null;
let version: Loefte | null = null;

const URL_REST = `${import.meta.env.VITE_SUPABASE_URL}/rest/v1`;
const NOEGLE: string = import.meta.env.VITE_SUPABASE_ANON_KEY;
async function hent(sti: string, token: string, args?: object): Loefte {
  try {
    const headers = { apikey: NOEGLE, Authorization: `Bearer ${token}`, ...(args && { 'Content-Type': 'application/json' }) };
    const r = await fetch(`${URL_REST}/${sti}`, args ? { method: 'POST', headers, body: JSON.stringify(args) } : { headers });
    return r.ok ? { data: await r.json(), error: null } : null;
  } catch {
    return null;
  }
}

// Supabase-klientens eget navn til det gemte login (supabase-js: SupabaseClient; låst med en test).
export const loginNoegle = (url: string) => `sb-${new URL(url).hostname.split('.')[0]}-auth-token`;
const MARGEN_MS = 90_000; // klienten fornyer selv et login, der har kortere tid igen (auth-js: EXPIRY_MARGIN_MS)

// null: gæst. undefined: ved ikke, og så hentes hverken person eller rolle her. Det gælder et loginsvar i adressen, et login, der er udløbet, delt i
// flere nøgler eller midt i et forløb, og et lager, der ikke kan læses. Startfilen fornyer aldrig et login; det kan kun klienten.
export function gemtLogin(): { userId: string; token: string } | null | undefined {
  if (/[#&]access_token=|[?&]code=/.test(window.location.search + window.location.hash)) return undefined;
  try {
    const noegler = Object.keys(window.localStorage).filter((n) => /^sb-.+-auth-token/.test(n));
    if (!noegler.length) return null;
    if (noegler.length > 1 || noegler[0] !== loginNoegle(import.meta.env.VITE_SUPABASE_URL)) return undefined;
    const s = JSON.parse(window.localStorage.getItem(noegler[0])!);
    const gyldig = [s.access_token, s.refresh_token, s.user.id].every((x) => typeof x === 'string' && x) && s.expires_at * 1000 - Date.now() >= MARGEN_MS;
    return gyldig ? { userId: s.user.id, token: s.access_token } : undefined;
  } catch {
    return undefined;
  }
}

// Kun et rigtigt svar er en rolle: et udfald må ikke gøre en redaktør til medlem (review 37 W6). Ingen række er »medlem«, som i auth.ts.
async function hentRolle(userId: string, token: string): Promise<string | null> {
  const raekker = (await hent(`profiles?select=rolle&id=eq.${encodeURIComponent(userId)}`, token))?.data;
  if (!Array.isArray(raekker) || raekker.length > 1) return null;
  const r: unknown = raekker.length ? raekker[0]?.rolle : 'medlem';
  return typeof r === 'string' ? r : null;
}

export function begynd(): void {
  const { personId } = parseFolgesvendPath(window.location.pathname, window.location.search);
  if (!personId) return;
  const login = gemtLogin();
  if (login !== undefined) kreds = { id: personId, bruger: login?.userId ?? null, svar: hent('rpc/public_person_kreds', login?.token ?? NOEGLE, { p_person_id: personId }) };
  if (login) rolle = { bruger: login.userId, svar: hentRolle(login.userId, login.token) };
  version = hent('rpc/narrative_record_contract_version', NOEGLE, {}); // ens for alle, så den hentes altid og uden login
}

/** Den rolle, startfilen har slået op for brugeren, højst én gang; null = appen spørger selv. */
export function tagRolle(bruger: string): Promise<string | null> | null {
  const svar = rolle?.bruger === bruger ? rolle.svar : null;
  rolle = null;
  return svar;
}

/** Er personen allerede hentet eller på vej for brugeren? */
export const harKreds = (id: string, bruger: string): boolean => kreds?.id === id && kreds.bruger === bruger;

/** Appens eget svar for et medlem, hentet mens rollen slås op (useKreds.ts). */
export function gem(id: string, bruger: string, svar: Loefte): void { kreds = { id, bruger, svar }; }

/** Svaret for personen, højst én gang og kun til den bruger, det er hentet for. Spørger en anden, eller om en anden, er det forældet. */
export function tag(id: string, bruger: string | null): Loefte | null {
  const svar = kreds?.id === id && kreds.bruger === bruger ? kreds.svar : null;
  kreds = null;
  return svar;
}
export function kasser(): void { kreds = null; rolle = null; }

/** Biografiens kontraktversion, højst én gang. Den er ens for alle læsere. */
export function tagVersion(): Loefte | null {
  const svar = version;
  version = null;
  return svar;
}
