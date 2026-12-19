// Lager for den lokale kopi: én fil i cache-mappen, skrevet atomisk (tmp-fil + move over målet).
// Kopien er en ren accelerator: ingen fejl herfra må vælte appen, så alt sluges (null/false-agtigt),
// og kopiens indhold logges aldrig.
import AsyncStorage from '@react-native-async-storage/async-storage';
import { File, Paths } from 'expo-file-system';
import { gyldigKopi, type LokalKopi } from './format';

export const KOPI_FILNAVN = 'daa-laeserkopi.json';
const TMP_FILNAVN = `${KOPI_FILNAVN}.tmp`;
const REDAKTOER_FORSOEG_NOEGLE = 'daa_kopi_redaktoer_forsoeg';

// Skriv/slet serialiseres her; et fejlet trin må ikke bryde kæden for senere kald.
let kaede: Promise<unknown> = Promise.resolve();
function iKaede(trin: () => Promise<void>): Promise<void> {
  const ny = kaede.then(trin, trin);
  kaede = ny.catch(() => undefined);
  return ny.catch(() => undefined);
}

const kopiFil = () => new File(Paths.cache, KOPI_FILNAVN);
const tmpFil = () => new File(Paths.cache, TMP_FILNAVN);

function fjern(f: File): void {
  if (f.exists) f.delete();
}

export function skrivKopi(kopi: LokalKopi): Promise<void> {
  return iKaede(async () => {
    const tmp = tmpFil();
    try {
      tmp.create({ overwrite: true });
      tmp.write(JSON.stringify(kopi));
      await tmp.move(kopiFil(), { overwrite: true });
    } catch {
      try {
        fjern(tmpFil());
      } catch {
        // tmp-filen kan ikke fjernes; næste skrivning overskriver den alligevel
      }
    }
  });
}

export function sletKopi(): Promise<void> {
  return iKaede(async () => {
    for (const f of [kopiFil(), tmpFil()]) {
      try {
        fjern(f);
      } catch {
        // kan ikke slettes; ignoreres
      }
    }
  });
}

export async function laesKopi(nu: number): Promise<LokalKopi | null> {
  // Afvent ventende skrivninger/sletninger, så vi læser det seneste resultat.
  await kaede;
  let kopi: LokalKopi | null = null;
  try {
    const f = kopiFil();
    if (!f.exists) return null;
    kopi = gyldigKopi(JSON.parse(await f.text()), nu);
  } catch {
    kopi = null;
  }
  if (kopi == null) await sletKopi();
  return kopi;
}

export async function laesRedaktoerForsoeg(): Promise<number | null> {
  try {
    const v = await AsyncStorage.getItem(REDAKTOER_FORSOEG_NOEGLE);
    if (v == null) return null;
    const n = Number(v);
    return Number.isFinite(n) ? n : null;
  } catch {
    return null;
  }
}

export async function noterRedaktoerForsoeg(nu: number): Promise<void> {
  try {
    await AsyncStorage.setItem(REDAKTOER_FORSOEG_NOEGLE, String(nu));
  } catch {
    // tidsstemplet er kun en drosling; ignoreres
  }
}
