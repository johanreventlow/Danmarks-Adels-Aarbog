// Skriveren: beslutter efter hver vellykket frisk indlæsning, om den lokale kopi skrives, erstattes eller slettes.
// Privatlivskritisk: kun sessionsløse indlæsninger kan nogensinde blive til en kopi (byggKopi er fail-closed), og
// skriveren læser aldrig butikkens tilstand (model/aux/geo) — kun indlæsningsresultatet. Alle fejl sluges og logges
// kun som fast tekst + fejlens navn (aldrig besked eller data).
import { loadFromSupabase, type LoadResult } from '../load';
import { sessionsloesKlient } from '../../lib/supabase';
import type { Geo } from '../types';
import { byggKopi, maaErstatte, REDAKTOER_FORSOEG_INTERVAL_MS } from './format';
import { friskUdsnit, kopiBiosForaeldet, kopiStrukturForaeldet } from './foraeldet';
import { laesKopi, laesRedaktoerForsoeg, noterRedaktoerForsoeg, skrivKopi, sletKopi } from './lager';

function logFejl(operation: string, fejl: unknown): void {
  if (typeof __DEV__ !== 'undefined' && __DEV__) console.warn(`lokal kopi: ${operation} fejlede`, fejl instanceof Error ? fejl.name : 'UkendtFejl');
}

// Løbenummer taget ved indlæsningens START; en ældre indlæsning må ikke skrive eller slette efter en nyere.
let taeller = 0;
export const nySeq = (): number => ++taeller;

let senesteHaandteret = 0;
let kaede: Promise<unknown> = Promise.resolve();

export type SkriverValg = { seq: number; medGeo: () => boolean };

async function haandter(res: LoadResult, nu: () => number, opts: SkriverValg): Promise<void> {
  if (opts.seq < senesteHaandteret) return; // en nyere indlæsnings resultat er allerede håndteret
  senesteHaandteret = opts.seq;
  try {
    let eksisterende = await laesKopi(nu());
    // 1) Forældet struktur slettes straks, uden at vente på biografierne.
    if (eksisterende && kopiStrukturForaeldet(eksisterende, friskUdsnit(res))) {
      await sletKopi();
      eksisterende = null;
    }
    // 2) Biografierne (samme memoiserede løfte som butikken).
    const bios = await res.loadBios();
    if (eksisterende && kopiBiosForaeldet(eksisterende, bios, res.canonicalIdById)) {
      await sletKopi();
      eksisterende = null;
    }
    // Et ikke-sessionsløst resultat kan kun slette.
    if (res.sessionsloes !== true) return;
    // 3) Geo kun hvis en kortflade har bedt om det i denne session.
    let geo: Geo | null = null;
    if (opts.medGeo()) {
      try {
        geo = await res.loadGeo();
      } catch (e) {
        logFejl('geo-hentning', e);
        geo = null;
      }
    }
    const ny = byggKopi(res, bios, geo, nu());
    if (ny == null) {
      await sletKopi();
      return;
    }
    if (maaErstatte(eksisterende, ny)) await skrivKopi(ny);
  } catch (e) {
    logFejl('håndtering af frisk indlæsning', e);
  }
}

export function haandterFriskResultat(res: LoadResult, nu: () => number, opts: SkriverValg): Promise<void> {
  const ny = kaede.then(() => haandter(res, nu, opts));
  kaede = ny.catch(() => undefined);
  return ny.catch(() => undefined);
}

// Redaktører (delt klient) fodrer også kopien, højst én gang i døgnet: en sessionsløs hentning efter log-ind.
export async function lavRedaktoerKopi(nu: () => number): Promise<void> {
  try {
    const sidste = await laesRedaktoerForsoeg();
    if (sidste != null && nu() - sidste < REDAKTOER_FORSOEG_INTERVAL_MS) return;
    await noterRedaktoerForsoeg(nu()); // noteres FØR hentningen, så et nedbrud ikke giver en hentning ved hver start
    const klient = sessionsloesKlient();
    if (!klient) return;
    const seq = nySeq();
    const res = await loadFromSupabase({ klient });
    await haandterFriskResultat(res, nu, { seq, medGeo: () => false });
  } catch (e) {
    logFejl('redaktørkopi', e);
  }
}
