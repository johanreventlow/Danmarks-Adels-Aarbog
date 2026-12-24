// Ét genforsøg af opstartens hentninger (review 37 Y2, #444 §3) — fx efter at free-tier-basen har været sat på
// pause, eller en enkelt 500 eller et tidsudløb (57014) under belastning.
import { getAll } from '@daa/core';

// Fejl, der gentager sig uanset hvad: tabel/kolonne findes ikke, eller rettigheden mangler.
const VARIGE_KODER = new Set(['42P01', '42703', 'PGRST205', 'PGRST204', '42501']);

export const kanGaaOver = (e: unknown): boolean => !VARIGE_KODER.has((e as { code?: string } | null)?.code ?? '');

// Fejler genforsøget også, afvises kaldet, og kalderen afgør, hvad der så sker.
export async function medGenforsoeg<T>(
  hvad: string,
  ventMs: number,
  kald: () => Promise<T>,
  proevIgen: (e: unknown) => boolean = () => true,
): Promise<T> {
  try {
    return await kald();
  } catch (e) {
    if (!proevIgen(e)) throw e;
    console.warn(`[loadModel] ${hvad} fejlede — prøver igen:`, e);
    if (ventMs > 0) await new Promise((r) => setTimeout(r, ventMs));
    return kald();
  }
}

// getAll til opstartens tolerante kald: ét genforsøg efter 500 ms, hvis fejlen kan gå over (#444 §3).
export const getAllMedGenforsoeg = <T,>(hvad: string, makeQuery: Parameters<typeof getAll<T>>[0]) =>
  medGenforsoeg(hvad, 500, () => getAll<T>(makeQuery), kanGaaOver);

// Tilbagefaldet for et tolerant kald: advar, giv en tom liste og husk, at modellen er ufuldstændig (#444 §3). Kun fejl, der kan gå over, huskes:
// mangler tabellen eller rettigheden, ville beskeden stå der altid.
export function tolerant() {
  let ufuldstaendig = false;
  return {
    erUfuldstaendig: () => ufuldstaendig,
    tomtVedFejl: <T,>(besked: string) => (e: unknown): T[] => {
      console.warn(besked, e);
      if (kanGaaOver(e)) ufuldstaendig = true;
      return [];
    },
  };
}
