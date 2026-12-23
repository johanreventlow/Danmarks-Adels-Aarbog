// Hvilken af to udgavers personer der lægges ind under den anden ved »Bekræft samme«. Delt af web og mobil, så reglen
// ikke kan være forskellig (R39-03).
/** Retning for et nyt samme_som-link. Den ÆLDRE udgaves person foldes ind (alias) i den nyere
 *  (kanonisk), så den nyeste udgaves profil forbliver synlig — uanset hvilken udgave redaktøren
 *  arbejder fra (projektejerens regel 2026-11-15). Kan udgaven ikke afgøres for begge, eller er
 *  den ens, gælder redaktørens side som før: a er alias. `red_samme_som` kan stadig vælge retning
 *  efter data, når serveren har et entydigt grundlag. */
export function sammeSomRetning(
  aId: string, bId: string, udgaveAar: (id: string) => number | null,
): { aliasId: string; objektId: string } {
  const ya = udgaveAar(aId), yb = udgaveAar(bId);
  if (ya != null && yb != null && yb < ya) return { aliasId: bId, objektId: aId };
  return { aliasId: aId, objektId: bId };
}

/** Udgavens årstal pr. person, den nyeste, hvis personen står i flere; `null` = ukendt. Ægtefæller uden eget nummer skal
 *  først have deres udgave fra partneren (`udledKilderForAegtefaeller`). */
export function udgaveAarOpslag(
  personer: ReadonlyArray<{ id: string | number; sourceIds: readonly number[] }>,
  kilder: ReadonlyArray<{ id: number; aar?: number | null }>,
): (id: string) => number | null {
  const aarByKilde = new Map(kilder.map((k) => [k.id, k.aar ?? null]));
  const m = new Map<string, number | null>();
  for (const p of personer) {
    const aar = p.sourceIds.map((id) => aarByKilde.get(id)).filter((x): x is number => x != null);
    m.set(String(p.id), aar.length ? Math.max(...aar) : null);
  }
  return (id) => m.get(id) ?? null;
}
