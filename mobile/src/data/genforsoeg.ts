// Ét genforsøg af opstartens hentninger (#444 §3) — fx efter at free-tier-basen har været sat på pause, eller en
// enkelt 500 eller et tidsudløb (57014) under belastning. Spejl af web/src/data/genforsoeg.ts.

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
    console.warn(`[loadFromSupabase] ${hvad} fejlede — prøver igen:`, e);
    if (ventMs > 0) await new Promise((r) => setTimeout(r, ventMs));
    return kald();
  }
}
