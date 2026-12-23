import { supabase } from '../supabase';
import { GemtUdenSvarFejl, LoggetUdFejl, UafklaretFejl, kraevAktuel } from './handling';
import type { Change } from './redaktionWrite';

export type PurgeFil = { bucket: string; sti: string; oprettet?: string };
export type PurgeSted = { tabel: string; pk: Record<string, unknown>; handling: string; grund: string };
export type PurgePreview = {
  person_id: number | string; navn: string | null; sha256: string;
  steder: Record<string, PurgeSted[]>;
  familier_slettes: (number | string)[]; familier_bevares: (number | string)[];
  // Review 37 P1+P2. Valgfri: et preview fra en database uden ændringen har dem ikke (web deployes før prod-DDL).
  vielser_staar?: (number | string)[]; medier_skjules?: (number | string)[];
  // Kategorierne efter narrativer kom til med Codex-fund B; valgfri, så et preview fra en database uden dem stadig vises.
  familieindhold_slettes?: { family_id: number | string; fakta: (number | string)[]; noter: (number | string)[];
    narrativer: (number | string)[]; haendelser?: (number | string)[]; stories?: (number | string)[];
    relationer?: (number | string)[]; forslag?: (number | string)[]; historik?: number }[];
  // Review 37 P6: felterne fandtes i RPC'ens svar, men dialogen viste dem ikke.
  storage?: { bucket: string; sti: string }[];
  historik?: { events: number; saet: number };
  samme_som_komponent?: (number | string)[];
  'forældes'?: { narrativer: (number | string)[]; bindinger: (number | string)[] };
  blokeringer: { art: string; [key: string]: unknown }[];
  advarsler: { art: string; [key: string]: unknown }[];
  til_kontrol: { sted: string; tabel: string; pk: Record<string, unknown>; grund: string }[];
  levende_bruger: boolean;
};
// #783 trin 1: personens navn i ændringsloggens tekster om andre. Hentes for sig, så en langsom eller fejlet søgning aldrig
// spærrer for sletningen. soegt=false betyder, at profilen ikke har både et fornavn og et slægtsnavn, ikke »ingen fund«.
// #783 trin 2: grund = hvorfor stedet ikke kan renses (null: det kan). sted er serverens nøgle og sendes uændret tilbage. Felterne er
// valgfri: en database uden rensningen sender dem ikke, og så vises kun fundene.
export type RensGrund = 'publiceringshistorik' | 'bogens_tekst' | 'slet_oplysningen' | 'ret_teksten' | 'staar_i_databasen';
export type NavnILogFund = { sted?: string; grund?: RensGrund | null; sletning_af_person?: boolean; tabel: string; pk: Record<string, unknown>; felt: string; match: 'fuldt' | 'kort'; antal: number;
  seneste: string; change_set_id: number | string; subjekt_type: string | null; subjekt_id: number | string | null;
  subjekt_navn: string | null; uddrag: string };
export type NavnILog = { soegt: boolean; navne: string[]; antal: number; rensbare?: number; delt_navn?: boolean; navn_renset?: boolean; fund: NavnILogFund[] };
type SubmitFn = (c: Change, o: { dryRun: boolean; role?: string }) => Promise<{ dryRun: boolean; result?: unknown }>;
type RemoveResult = { data: { name: string }[] | null; error: { message: string } | null };
export type PurgeStorageDeps = {
  submit: SubmitFn;
  listOutbox: () => Promise<PurgeFil[]>;
  removeObjects: (bucket: string, stier: string[]) => Promise<RemoveResult>;
  // Kun et vellykket opslag eller en eksplicit 404 kan bekræfte fravær efter en mistet kvittering.
  objectAbsent: (bucket: string, sti: string) => Promise<boolean>;
};
export type PurgeResult = { kind: 'dry-run' | 'completed'; storageAdvarsel?: string };

export async function fetchPurgePreview(personId: string): Promise<PurgePreview> {
  const { data, error } = await supabase.rpc('red_slet_person_helt_preview', { p_person_id: personId });
  if (error) throw error;
  return data as PurgePreview;
}
export async function fetchNavnILog(personId: string): Promise<NavnILog> {
  const { data, error } = await supabase.rpc('red_person_navn_i_log', { p_person_id: personId });
  if (error) throw error;
  if (!Array.isArray((data as NavnILog | null)?.fund)) throw new Error('Uventet svar fra logsøgningen');
  return data as NavnILog;
}
export async function fetchPurgeUdbakke(): Promise<PurgeFil[]> {
  const { data, error } = await supabase.rpc('red_person_purge_udbakke');
  if (error) throw error;
  return (data ?? []) as PurgeFil[];
}
export const purgeStorage = {
  listOutbox: fetchPurgeUdbakke,
  removeObjects: async (bucket: string, paths: string[]) => supabase.storage.from(bucket).remove(paths),
  objectAbsent: async (bucket: string, sti: string) => {
    // Den eksisterende SELECT-policy giver redaktion fuldt indblik i media-bucketen.
    // En 404 i andre buckets kan skyldes manglende indblik og er ikke bevis på fravær.
    if (bucket !== 'media') return false;
    const { data, error } = await supabase.storage.from(bucket).exists(sti);
    return (!error && data === false) || (error != null && 'status' in error && error.status === 404);
  },
};

function rawError(e: unknown): string {
  if (e && typeof e === 'object') {
    const { code, message } = e as { code?: string; message?: string };
    if (code || message) return [code, message].filter(Boolean).join(': ');
  }
  return String(e);
}
export function purgeFejl(e: unknown): { kind: 'retry' | 'blocked' | 'raw' | 'findes_ikke' | 'ukendt_udfald'; tekst: string } {
  const raw = rawError(e);
  // Review 37 P5: profilen er væk — typisk fordi sletningen lykkedes, men svaret gik tabt. Dialogen rydder så filerne op.
  if (/\bPURGE_FINDES_IKKE\b/.test(raw)) {
    return { kind: 'findes_ikke', tekst: 'Profilen findes ikke længere — den er allerede slettet.' };
  }
  // Forbindelsen afbrudt: svaret kom aldrig, så ingen ved, om databasen nåede at slette.
  if (/Failed to fetch|NetworkError|Load failed|fetch failed/i.test(raw)) {
    return { kind: 'ukendt_udfald', tekst: 'Forbindelsen blev afbrudt, før svaret kom. Sletningen kan være gennemført — hent en ny forhåndsvisning for at se.' };
  }
  // 57014 = authenticated-rollens statement_timeout (8 s i prod). Hele kaldet rulles tilbage; første kald
  // i en kold prod-base kan ramme den (målt 18/11), et nyt forsøg er varmt.
  if (/\b57014\b/.test(raw)) {
    return { kind: 'retry', tekst: 'Det tog for lang tid — intet er slettet. Prøv igen.' };
  }
  if (/\b(PURGE_PREVIEW_AENDRET|PURGE_LOCKSET_DRIFT|PURGE_REST)\b|\b(40P01|55P03)\b/.test(raw)) {
    return { kind: 'retry', tekst: 'Noget ændrede sig undervejs — intet er slettet. Prøv igen.' };
  }
  if (/\bPURGE_BLOKERET:/.test(raw)) return { kind: 'blocked', tekst: `Blokering: ${raw}` };
  return { kind: 'raw', tekst: raw };
}

// RPC'en filtrerer stier med levende media-/variantreferencer. Restvindue: en upload kan
// genbruge en sti efter listOutbox og før Storage.remove; DB og Storage deler ingen transaktion.
// Samme klasse som executeUdrens; triggerne kan ikke tilbagekalde en allerede hentet liste.
// Udbakken er autoritativ EFTER commit. Samme oprydning bruges ved sletning og ved genforsøg.
// Fejl efter DB-sletning er advarsler, også når Storage, læsning eller kvittering kaster.
export async function executePurgeOprydning(
  // `sendt`: et skrivekald i handlingen er allerede sendt (personsletningen forud for oprydningen).
  opts: { dryRun: boolean; role?: string; erAktuel?: () => boolean; sendt?: boolean }, deps: PurgeStorageDeps,
): Promise<PurgeResult> {
  if (opts.role !== 'redaktion') throw new Error('Kun redaktion');
  if (opts.dryRun) return { kind: 'dry-run' };
  const fejl: string[] = [];
  let sendt = opts.sendt ?? false;
  const kraev = () => kraevAktuel(opts.erAktuel, sendt);
  try {
    const byBucket = new Map<string, Set<string>>();
    kraev();
    for (const { bucket, sti } of await deps.listOutbox()) {
      if (!byBucket.has(bucket)) byBucket.set(bucket, new Set());
      byBucket.get(bucket)!.add(sti);
    }
    for (const [bucket, paths] of byBucket) {
      try {
        kraev();
        sendt = true;
        const { data, error } = await deps.removeObjects(bucket, [...paths]);
        if (error) { fejl.push(`${bucket}: ${error.message}`); continue; }
        const confirmed = new Set((data ?? []).map((f) => f.name));
        for (const sti of paths) {
          try {
            if (!confirmed.has(sti)) {
              kraev();
              if (!await deps.objectAbsent(bucket, sti)) { fejl.push(`${bucket}/${sti}: sletning ikke bekræftet`); continue; }
            }
            kraev();
            const ack = await deps.submit({ art: 'kvitterPersonPurgeFil', subjektType: 'storage', subjektId: '',
              payload: { bucket, sti } }, { dryRun: opts.dryRun, role: opts.role });
            if (ack.dryRun) fejl.push(`${bucket}/${sti}: kvittering ikke udført`);
          } catch (e) {
            if (e instanceof LoggetUdFejl) throw e;
            // Review 37 P8: databasen kvitterer kun, når objektet er væk fra lageret.
            const raw = rawError(e);
            fejl.push(`${bucket}/${sti}: ${/\bPURGE_FIL_FINDES_STADIG\b/.test(raw) ? 'filen ligger stadig i lageret' : raw}`);
          }
        }
      } catch (e) {
        if (e instanceof LoggetUdFejl) throw e;
        fejl.push(`${bucket}: ${rawError(e)}`);
      }
    }
  } catch (e) {
    if (e instanceof LoggetUdFejl) throw e; // et brugerskift stopper oprydningen; det er ikke en advarsel
    fejl.push(rawError(e));
  }
  return fejl.length ? { kind: 'completed', storageAdvarsel:
    `Filer venter stadig på sletning eller kvittering (${fejl.join('; ')}). Prøv oprydningen igen i »Filer der venter på sletning«.` }
    : { kind: 'completed' };
}

export type RensOpts = { personId: string; steder: string[]; dryRun: boolean };
export async function executeRensNavnILog(opts: RensOpts & { role?: string }, submit: SubmitFn): Promise<{ dryRun: boolean }> {
  if (opts.role !== 'redaktion') throw new Error('Kun redaktion');
  const res = await submit({ art: 'rensNavnILog', subjektType: 'person', subjektId: opts.personId, payload: { steder: opts.steder } },
    { dryRun: opts.dryRun, role: opts.role });
  return { dryRun: res.dryRun };
}
/** Fejl fra rensningen. Dialogen henter altid forhåndsvisning og søgning igen, så listen viser, hvad der står nu. */
export function rensFejl(e: unknown): string {
  const raw = rawError(e);
  if (e instanceof GemtUdenSvarFejl) return 'Teksten er fjernet, men svaret gik tabt. Listen hentes igen.';
  if (e instanceof UafklaretFejl || /Failed to fetch|NetworkError|Load failed|fetch failed/i.test(raw)) {
    return 'Vi fik intet svar, så vi ved ikke, om teksten blev fjernet. Listen hentes igen og viser så, hvad der står nu.';
  }
  if (/\bRENS_(STED_AENDRET|KAN_IKKE|REST)\b/.test(raw)) return 'Noget har ændret sig siden søgningen, så intet er fjernet. Listen hentes igen.';
  if (/\b(57014|40P01|55P03)\b/.test(raw)) return 'Det tog for lang tid, så intet er fjernet. Prøv igen, eventuelt med færre steder.';
  return raw;
}

export async function executeSletHelt(
  opts: { personId: string; previewSha256: string; dryRun: boolean; role?: string; erAktuel?: () => boolean },
  deps: PurgeStorageDeps,
): Promise<PurgeResult> {
  if (opts.role !== 'redaktion') throw new Error('Kun redaktion');
  const res = await deps.submit({ art: 'sletPersonHelt', subjektType: 'person', subjektId: opts.personId,
    payload: { previewSha256: opts.previewSha256 } }, { dryRun: opts.dryRun, role: opts.role });
  if (res.dryRun) return { kind: 'dry-run' };
  return executePurgeOprydning({ ...opts, sendt: true }, deps);
}
