// Hvilken af to udgavers personer der lægges ind under den anden ved »Bekræft samme«. Delt af web og mobil, så reglen
// ikke kan være forskellig (R39-03).
/** Retning for et nyt samme_som-link. Har kun den ene sin egen post i sin bog, står den forrest (kanonisk), og den, der
 *  kun er nævnt, foldes ind (alias), også når den står i en nyere bog (projektejerens regel 2027-01-01, R39-20).
 *  Ellers foldes den ÆLDRE udgaves person ind i den nyere, uanset hvilken udgave redaktøren
 *  arbejder fra (projektejerens regel 2026-11-15). Kan udgaven ikke afgøres for begge, eller er
 *  den ens, gælder redaktørens side som før: a er alias. `red_samme_som` kan stadig vælge retning
 *  efter data, når serveren har et entydigt grundlag. */
export function sammeSomRetning(
  aId: string, bId: string, udgaveAar: (id: string) => number | null, harEgenPost: (id: string) => boolean,
): { aliasId: string; objektId: string } {
  const pa = harEgenPost(aId), pb = harEgenPost(bId);
  if (pa !== pb) return pa ? { aliasId: bId, objektId: aId } : { aliasId: aId, objektId: bId };
  const ya = udgaveAar(aId), yb = udgaveAar(bId);
  if (ya != null && yb != null && yb < ya) return { aliasId: bId, objektId: aId };
  return { aliasId: aId, objektId: bId };
}

/** Har personen sin egen post i en bog? En ægtefælle, der kun er nævnt i en andens post, har ingen bogreference. */
export function egenPostOpslag(personer: ReadonlyArray<{ id: string; bogReferencer: readonly unknown[] }>): (id: string) => boolean {
  const ids = new Set(personer.filter((p) => p.bogReferencer.length > 0).map((p) => p.id));
  return (id) => ids.has(id);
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

// Databasens afvisninger af »Samme person« og »Ikke samme person« i almindeligt sprog. Delt af web og mobil (rest fra R39-03).
// Mønstrene følger RAISE-teksterne i enforce_samme_som_invariants og red_samme_som (schema.sql); testen læser dem derfra.
const SAMME_SOM_FEJL: ReadonlyArray<readonly [RegExp, string]> = [
  [/samme_som: person \d+ er allerede alias/, 'Personen er allerede lagt ind under en anden person. Fjern den kobling først, hvis den er forkert.'],
  [/samme_som: person \d+ er allerede kanonisk/, 'Andre poster er allerede lagt ind under denne person. Fjern de koblinger først, eller læg den anden person ind under denne.'],
  [/samme_som: parret \(\d+,\d+\) er markeret ikke_samme_som/, 'De to er markeret som forskellige personer. Fortryd den afvisning først.'],
  [/samme_som: \d+ og \d+ er parter i samme union/, 'De to står som ægtefæller i den samme familie. Ret familien først.'],
  [/samme_som: kan ikke linke en person til sig selv/, 'En person kan ikke kobles til sig selv.'],
  [/ikke_samme_som: kan ikke afvise en person mod sig selv/, 'En person kan ikke afvises mod sig selv.'],
  [/IDENTITY_COMPONENT_CONTRADICTION: samme_som/, 'De to er allerede markeret som forskellige personer, eventuelt gennem en anden post. Fortryd den afvisning først.'],
  [/IDENTITY_COMPONENT_CONTRADICTION: ikke_samme_som/, 'De to er allerede koblet som samme person, eventuelt gennem en anden post. Fjern den kobling først.'],
];
export function sammeSomFejlTekst(besked: string): string | null {
  return SAMME_SOM_FEJL.find(([m]) => m.test(besked))?.[1] ?? null;
}
