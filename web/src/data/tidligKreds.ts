// Personens kreds, hentet mens appen er på vej (#622 trin 4). Startfilen kalder begynd(); appen tager svaret med tag(), som kun giver det til
// den bruger, det er hentet for. Modulet ligger i startfilen, så begge har det samme eksemplar; derfor ingen tunge imports her.
//
// Der spørges kun som gæst, og om personen kun, når intet tyder på et login. En fejl er »intet svar« (null): appen spørger så selv, og læseren ser den aldrig.
import { parseFolgesvendPath } from './nav';

export type TidligtSvar = { data: unknown; error: null };
type Loefte = Promise<TidligtSvar | null>;

let kreds: { id: string; bruger: string | null; svar: Loefte } | null = null; // bruger: den, svaret er hentet for; null = gæst
let version: Loefte | null = null;

const klient = {
  async rpc(navn: string, args: object): Loefte {
    try {
      const noegle = import.meta.env.VITE_SUPABASE_ANON_KEY;
      const r = await fetch(`${import.meta.env.VITE_SUPABASE_URL}/rest/v1/rpc/${navn}`, {
        method: 'POST',
        headers: { apikey: noegle, Authorization: `Bearer ${noegle}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(args),
      });
      return r.ok ? { data: await r.json(), error: null } : null;
    } catch {
      return null;
    }
  },
};

// Gemt login (også delt i flere nøgler eller midt i et login) eller et loginsvar i adressen. Kan lageret ikke læses, ved vi det ikke.
function maaskeLogin(): boolean {
  if (/[#&]access_token=|[?&]code=/.test(window.location.search + window.location.hash)) return true;
  try {
    return Object.keys(window.localStorage).some((n) => /^sb-.+-auth-token/.test(n));
  } catch {
    return true;
  }
}

export function begynd(): void {
  const { personId } = parseFolgesvendPath(window.location.pathname, window.location.search);
  if (!personId) return;
  if (!maaskeLogin()) kreds = { id: personId, bruger: null, svar: klient.rpc('public_person_kreds', { p_person_id: personId }) };
  version = klient.rpc('narrative_record_contract_version', {}); // ens for alle, så den hentes også ved et login
}

/** Appens eget svar for et medlem, hentet mens rollen slås op (useKreds.ts). */
export function gem(id: string, bruger: string, svar: Loefte): void { kreds = { id, bruger, svar }; }

/** Svaret for personen, højst én gang og kun til den bruger, det er hentet for. Spørger en anden, eller om en anden, er det forældet. */
export function tag(id: string, bruger: string | null): Loefte | null {
  const svar = kreds?.id === id && kreds.bruger === bruger ? kreds.svar : null;
  kreds = null;
  return svar;
}
export function kasser(): void { kreds = null; }

/** Biografiens kontraktversion, højst én gang. Den er ens for alle læsere. */
export function tagVersion(): Loefte | null {
  const svar = version;
  version = null;
  return svar;
}
