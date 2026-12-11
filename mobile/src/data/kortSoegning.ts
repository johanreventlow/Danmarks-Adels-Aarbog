import {
  matchNavn, soeg, STANDARD_FILTRE,
  type Geo, type GeoPoint, type GodsRaekke, type Model, type PersonRaekke, type SoegGods,
} from '@daa/core';
import { stedsnoegle, type KortSted } from './kort';
import { passerTilKortPeriode, STANDARD_KORTFILTRE, type KortFiltre } from './kortFiltre';
import type { Aux } from './types';

export type KortSoegeresultat = {
  personer: PersonRaekke[];
  godser: (GodsRaekke & { sted: KortSted | null })[];
  steder: KortSted[];
};

const MAKS_RESULTATER = 8;

// geo gives med separat: mobilens kortdata ligger i storen, ikke på modellen (model.geo er tom i appen).
// Godslisten bygges af kalderen med besiddelserVist.
export function kortSoeg(
  q: string, model: Model, geo: Geo, godser: readonly SoegGods[], steder: KortSted[], linje: string | null,
  periodensFiltre: Pick<KortFiltre, 'periode' | 'visUdenAar'> = STANDARD_KORTFILTRE,
): KortSoegeresultat {
  if (!q.trim()) return { personer: [], godser: [], steder: [] };

  // soeg() søger ikke i godser under et linjefilter; kalderen giver allerede kun linjens godser med.
  const resultat = soeg(model, godser, { ...STANDARD_FILTRE, q, linje: null });
  const personer = linje === null ? resultat.personer : soeg(model, [], { ...STANDARD_FILTRE, q, linje }).personer;
  const stedVedNoegle = new Map(steder.filter((sted) => sted.slags === 'gods').map((sted) => [sted.noegle, sted]));
  return {
    personer: personer.slice(0, MAKS_RESULTATER),
    godser: resultat.godser.slice(0, MAKS_RESULTATER).map((gods) => {
      const punkt = geo.byEstate[gods.id];
      return { ...gods, sted: punkt && passerTilKortPeriode(punkt, periodensFiltre) ? stedVedNoegle.get(stedsnoegle(punkt)) ?? null : null };
    }),
    steder: steder.filter((sted) => sted.slags === 'sted' && matchNavn(sted.navn, q)).slice(0, MAKS_RESULTATER),
  };
}

export function personensPunkter(personId: string, geo: Geo, aux: Aux): GeoPoint[] {
  const punkter = [...(geo.byPerson[personId] ?? [])];
  for (const [estateId, ejere] of Object.entries(aux.ownersByEstate)) {
    if (!ejere.some((ejer) => ejer.personId === personId)) continue;
    const kanoniskId = aux.estateById[estateId]?.id ?? estateId;
    const punkt = geo.byEstate[kanoniskId];
    if (punkt) punkter.push(punkt);
  }

  const set = new Set<string>();
  return punkter.filter(({ kind, personId, estateId, unionId, placeId, year, lat, lon, aar, aarUfuldstaendig, detalje }) => {
    const noegle = JSON.stringify([kind, personId, estateId, unionId, placeId, year, lat, lon, aar, aarUfuldstaendig, detalje?.trim() ? detalje : null]);
    if (set.has(noegle)) return false;
    set.add(noegle);
    return true;
  });
}
