// Lager for den lokale kopi: én fil i cache-mappen, skrevet atomisk (tmp-fil + move over målet).
// Kopien er en ren accelerator: ingen fejl herfra må vælte appen, så alt sluges. Fejl logges kun i
// udvikling og kun som fast tekst + fejlens navn (aldrig e.message: parserfejl kan citere JSON-tekst);
// kopiens indhold (JSON, personer) logges aldrig.
import AsyncStorage from '@react-native-async-storage/async-storage';
import { File, Paths } from 'expo-file-system';
import { gyldigKopi, type LokalKopi } from './format';

export const KOPI_FILNAVN = 'daa-laeserkopi.json';
const TMP_FILNAVN = `${KOPI_FILNAVN}.tmp`;
const REDAKTOER_FORSOEG_NOEGLE = 'daa_kopi_redaktoer_forsoeg';

function logFejl(operation: string, fejl: unknown): void {
  if (__DEV__) console.warn(`lokal kopi: ${operation} fejlede`, fejl instanceof Error ? fejl.name : 'UkendtFejl');
}

// Læs, skriv og slet serialiseres her; et fejlet trin må ikke bryde kæden for senere kald.
let kaede: Promise<unknown> = Promise.resolve();
function iKaede<T>(trin: () => Promise<T>): Promise<T> {
  const ny = kaede.then(trin, trin);
  kaede = ny.catch(() => undefined);
  return ny;
}

const kopiFil = () => new File(Paths.cache, KOPI_FILNAVN);
const tmpFil = () => new File(Paths.cache, TMP_FILNAVN);

function fjern(f: File): void {
  if (f.exists) f.delete();
}

function fjernBeggeFiler(operation: string): void {
  for (const f of [kopiFil(), tmpFil()]) {
    try {
      fjern(f);
    } catch (e) {
      logFejl(operation, e);
    }
  }
}

export function skrivKopi(kopi: LokalKopi): Promise<void> {
  return iKaede(async () => {
    try {
      const tmp = tmpFil();
      tmp.create({ overwrite: true });
      // SDK 58: write() er asynkron (writeSync() er den gamle); uden await flytter move() en tom fil.
      await tmp.write(JSON.stringify(kopi));
      await tmp.move(kopiFil(), { overwrite: true });
    } catch (e) {
      logFejl('skrivning', e);
      try {
        fjern(tmpFil());
      } catch (e2) {
        logFejl('oprydning af midlertidig fil', e2);
      }
    }
  });
}

export function sletKopi(): Promise<void> {
  return iKaede(async () => {
    fjernBeggeFiler('sletning');
  });
}

// Læsning, validering og sletning af en ugyldig kopi er ét trin på kæden, så en skrivning ikke kan
// lande mellem læsning og sletning (kæden er tom ved appstart, så første læsning venter ikke).
export function laesKopi(nu: number): Promise<LokalKopi | null> {
  return iKaede(async () => {
    try {
      const f = kopiFil();
      if (!f.exists) return null;
      const start = Date.now();
      const tekst = await f.text();
      const kopi = gyldigKopi(JSON.parse(tekst), nu);
      if (__DEV__) console.log(`lokal kopi: læst ${tekst.length} tegn, læsning+parse ${Date.now() - start} ms`);
      if (kopi == null) fjernBeggeFiler('sletning af ugyldig kopi');
      return kopi;
    } catch (e) {
      logFejl('læsning', e);
      fjernBeggeFiler('sletning af ugyldig kopi');
      return null;
    }
  });
}

export async function laesRedaktoerForsoeg(): Promise<number | null> {
  try {
    const v = await AsyncStorage.getItem(REDAKTOER_FORSOEG_NOEGLE);
    if (v == null || v.trim() === '') return null;
    const n = Number(v);
    return Number.isFinite(n) ? n : null;
  } catch (e) {
    logFejl('læsning af redaktørforsøg', e);
    return null;
  }
}

export async function noterRedaktoerForsoeg(nu: number): Promise<boolean> {
  try {
    await AsyncStorage.setItem(REDAKTOER_FORSOEG_NOEGLE, String(nu));
    return true;
  } catch (e) {
    logFejl('notering af redaktørforsøg', e);
    return false;
  }
}
