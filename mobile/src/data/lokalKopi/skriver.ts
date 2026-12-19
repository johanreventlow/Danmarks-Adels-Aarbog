// Skriveren: beslutter efter hver vellykket frisk indlæsning, om den lokale kopi skrives, erstattes eller slettes.
// Privatlivskritisk: kun sessionsløse indlæsninger kan nogensinde blive til en kopi (byggKopi er fail-closed), og
// skriveren læser aldrig butikkens tilstand (model/aux/geo) — kun indlæsningsresultatet. Alle fejl sluges og logges
// kun som fast tekst + fejlens navn (aldrig besked eller data).
import { loadFromSupabase, type LoadResult } from '../load';
import { sessionsloesKlient } from '../../lib/supabase';
import type { Geo } from '../types';
import { byggKopi, harUsikreRaaflag, maaErstatte, REDAKTOER_FORSOEG_INTERVAL_MS } from './format';
import { friskUdsnit, kopiBiosForaeldet, kopiStrukturForaeldet } from './foraeldet';
import { laesKopi, laesRedaktoerForsoeg, noterRedaktoerForsoeg, skrivKopi, sletKopi } from './lager';

const SKRIVER_BIO_FRIST_MS = 30_000;
const SKRIVER_GEO_FRIST_MS = 20_000;

async function medFrist<T>(loefte: Promise<T>, ms: number): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const frist = new Promise<never>((_, afvis) => {
    timer = setTimeout(() => afvis(new Error('Tidsfrist overskredet')), ms);
  });
  try {
    return await Promise.race([loefte, frist]);
  } finally {
    clearTimeout(timer);
  }
}

function logFejl(operation: string, fejl: unknown): void {
  if (typeof __DEV__ !== 'undefined' && __DEV__) console.warn(`lokal kopi: ${operation} fejlede`, fejl instanceof Error ? fejl.name : 'UkendtFejl');
}

function logMaaling(tekst: string): void {
  if (typeof __DEV__ !== 'undefined' && __DEV__) console.log(`lokal kopi: ${tekst}`);
}

// Løbenummer taget ved indlæsningens START. Ældre resultater kan stadig kassere kopien.
let taeller = 0;
export const nySeq = (): number => ++taeller;

let senesteHaandteret = 0;
let kaede: Promise<unknown> = Promise.resolve();

export type SkriverValg = { seq: number; medGeo: () => boolean };

async function haandter(res: LoadResult, nu: () => number, opts: SkriverValg): Promise<void> {
  const foraeldet = opts.seq < senesteHaandteret;
  senesteHaandteret = Math.max(senesteHaandteret, opts.seq);
  try {
    // Usikre råflag i gæstens udsnit ugyldiggør hele kopien, uanset biografierne.
    if (res.sessionsloes === true && harUsikreRaaflag(res)) {
      logMaaling('slettet: usikre råflag');
      await sletKopi();
      return;
    }
    let eksisterende = await laesKopi(nu());
    // 1) Forældet struktur slettes straks, uden at vente på biografierne.
    if (eksisterende && kopiStrukturForaeldet(eksisterende, friskUdsnit(res))) {
      logMaaling(`slettet: struktur forældet (${res.sessionsloes === true ? 'gæst' : 'redaktør'})`);
      await sletKopi();
      eksisterende = null;
    }
    // 2) Biografierne (samme memoiserede løfte som butikken).
    const bios = await medFrist(res.loadBios(), SKRIVER_BIO_FRIST_MS);
    if (eksisterende && kopiBiosForaeldet(eksisterende, bios, res.canonicalIdById)) {
      logMaaling(`slettet: biografier forældet (${res.sessionsloes === true ? 'gæst' : 'redaktør'})`);
      await sletKopi();
      eksisterende = null;
    }
    // Ældre og ikke-sessionsløse resultater kan kun slette.
    if (foraeldet || res.sessionsloes !== true) return;
    // 3) Geo kun hvis en kortflade har bedt om det i denne session.
    let geo: Geo | null = null;
    if (opts.medGeo()) {
      try {
        geo = await medFrist(res.loadGeo(), SKRIVER_GEO_FRIST_MS);
      } catch (e) {
        logFejl('geo-hentning', e);
        geo = null;
      }
    }
    const ny = byggKopi(res, bios, geo, nu());
    if (ny == null) {
      logMaaling('slettet: kopien kunne ikke bygges');
      await sletKopi();
      return;
    }
    const erstat = maaErstatte(eksisterende, ny);
    if (erstat) await skrivKopi(ny);
    // Måling (Task 12): kun tal og udfald, aldrig indhold.
    logMaaling(`bios ${bios.komplet ? 'komplette' : 'delvise'}; kopi ${erstat ? `skrevet ${ny.fuldstaendig ? 'fuldstændig' : 'ufuldstændig'} (${ny.antalPersoner} personer)` : 'beholdt (fuldstændig findes)'}`);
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
// Kun reservationen (læs + notér forsøget) serialiseres; selve hentningen kører uden for kæden, så en hængende
// hentning ikke blokerer senere forsøg (efter døgnfristen) i samme appproces.
let reservationKaede: Promise<unknown> = Promise.resolve();

function reserverRedaktoerForsoeg(nu: () => number): Promise<boolean> {
  const r = reservationKaede.then(async () => {
    const sidste = await laesRedaktoerForsoeg();
    if (sidste != null && nu() - sidste < REDAKTOER_FORSOEG_INTERVAL_MS) return false;
    // Notér før hentning, så et nedbrud ikke giver en hentning ved hver start.
    return noterRedaktoerForsoeg(nu());
  });
  reservationKaede = r.catch(() => undefined);
  return r;
}

export async function lavRedaktoerKopi(nu: () => number): Promise<void> {
  try {
    if (!await reserverRedaktoerForsoeg(nu)) return;
    const klient = sessionsloesKlient();
    if (!klient) return;
    const seq = nySeq();
    const res = await loadFromSupabase({ klient });
    await haandterFriskResultat(res, nu, { seq, medGeo: () => false });
  } catch (e) {
    logFejl('redaktørkopi', e);
  }
}
