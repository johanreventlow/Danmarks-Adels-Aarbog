// Let genhentning af slægtens og linjernes våben (forside, slægtsside, personsidens linjemærker). Læsermodellen hentes
// kun ved kold start (~10 s i prod), så en ændring i redaktionen (»Våben for«, »Sæt som mærke«, nyt billede) ses ellers
// først, når appen lukkes helt og åbnes igen. Her hentes kun våbenlaget — samme tabeller og samme opbygning som ved
// opstart (load.ts + buildAux), så reglen i @daa/core's vaabenOversigt får præcis de data, web's fetchVaabenGrundlag
// giver den.
// Selve hentningen bor i load.ts (hentVaabenLag), ved siden af opstartens; denne fil er ren, så storen kan importere
// den uden at trække Supabase-klienten og medielaget med.
import type { Aux } from './types';

const PREFIX = 'coat_of_arms:';

export type VaabenLag = Pick<Aux, 'vaaben' | 'vaabenKoblinger' | 'slaegtIdBySlug'> & {
  // Kun nøglerne »coat_of_arms:<id>«; erstatter samtlige våbennøgler i aux.mediaByObjekt.
  vaabenMedier: Aux['mediaByObjekt'];
  mediaById: Aux['mediaById'];
};

// Lægger et genhentet våbenlag ind i aux. Øvrige objektbilleder (gods, linjer) og personernes medier røres ikke.
export function medVaabenLag(aux: Aux, lag: VaabenLag): Aux {
  const andre = Object.fromEntries(Object.entries(aux.mediaByObjekt).filter(([k]) => !k.startsWith(PREFIX)));
  return {
    ...aux,
    vaaben: lag.vaaben,
    vaabenKoblinger: lag.vaabenKoblinger,
    slaegtIdBySlug: lag.slaegtIdBySlug,
    mediaByObjekt: { ...andre, ...lag.vaabenMedier },
    mediaById: { ...aux.mediaById, ...lag.mediaById },
  };
}
