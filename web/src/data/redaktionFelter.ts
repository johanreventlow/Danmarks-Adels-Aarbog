// Redaktionens feltetiketter (#552). Delt mellem Redaktion.tsx (kortene) og aendringTekst.ts (kvitteringerne),
// så en oplysning hedder det samme på kortet og i kvitteringen.
export const FELT_DEFS: [string, string][] = [
  ['navn', 'Navn'], ['foedenavn', 'Fødenavn'], ['foedt', 'Født'], ['doed', 'Død'], ['titel', 'Titel/rang'],
  ['daab', 'Dåb'], ['begravelse', 'Begravelse'], ['floruit', 'Floruit'], ['naturalisering', 'Naturalisation'],
  ['overhoved', 'Overhoved (linje/gren)'],
];
// #558: sjældnere oplysninger, som kun vises, når personen har dem (ingen tomme kort for alle), og som kan tilføjes
// via »+ Tilføj anden oplysning«. Dekoration kan forekomme flere gange (én orden pr. faktum) → MANGE_FELT.
export const EKSTRA_FELT_DEFS: [string, string][] = [
  ['dekoration', 'Orden/dekoration'], ['tilnavn', 'Tilnavn'], ['adling', 'Adling'],
  ['klosterindgang', 'Klosterindgang'], ['doedsaarsag', 'Dødsårsag'],
  ['slaegtsnavn', 'Slægtsnavn, også for efterkommerne i mandslinjen'], ['slaegtsnavn_personligt', 'Slægtsnavn, kun for personen'],
];

const ETIKETTER = new Map<string, string>([...FELT_DEFS, ...EKSTRA_FELT_DEFS]);

/** Redaktionens etiket for et felt (»Død«); ukendte felter gives uændret videre. */
export function feltEtiket(felt: string): string {
  return ETIKETTER.get(felt) ?? felt;
}

// #775: faktatyper, hvor et sted giver mening (»Skift sted« på personsidens kort). Ikke titel, erhverv, navn m.fl.
export const FAKTATYPER_MED_STED: ReadonlySet<string> = new Set(['fødsel', 'dåb', 'død', 'begravelse', 'vielse', 'ægteskab', 'bopæl']);
