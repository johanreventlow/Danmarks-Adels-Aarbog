import { kanoniskLinje, kanoniskeLinjer, KORT_LAG, lagFor, periodeStatus, type KortLag, type Periode, type GeoPoint, type Model } from '@daa/core';
import type { Aux } from './types';

// slaegter: de valgte slægters slug på det fælles kort; tom = alle. De afgrænser geodata i useKortData, ikke punkterne her.
export type KortFiltre = { slaegter: string[]; linje: string | null; lag: KortLag[]; periode: Periode | null; visUdenAar: boolean };
export const STANDARD_KORTFILTRE: KortFiltre = { slaegter: [], linje: null, lag: [...KORT_LAG], periode: null, visUdenAar: true };
export type GodsEjere = Pick<Aux, 'ownersByEstate' | 'estateById'>;

export function filtreAktive(f: KortFiltre): number {
  return Number(f.slaegter.length > 0) + Number(f.linje !== null) + Number(f.lag.length < KORT_LAG.length) + Number(f.periode !== null);
}

// En synlig person hører til linjen, når en af personens kanoniske linjer er linjens kanoniske nøgle.
function personHoererTilLinjen(model: Model, linje: string, id: string | null | undefined): boolean {
  return !!id && !!model.byId[id] && kanoniskeLinjer(model.lineage, id).some((key) => key === linje);
}

// Et gods hører til linjen, når mindst én synlig ejer hører til den (projektejeren 5/12, valg A).
export function godsHoererTilLinjen(ejerIds: readonly string[], model: Model, linje: string): boolean {
  const kanonisk = kanoniskLinje(model.lineage, linje);
  return ejerIds.some((id) => personHoererTilLinjen(model, kanonisk, id));
}

// Ejere pr. kanonisk gods-id: sammenlagte gods-id'er samles under det overlevende gods.
function ejereVedGods(ejere: GodsEjere): Map<string, string[]> {
  const kort = new Map<string, string[]>();
  for (const [estateId, raekker] of Object.entries(ejere.ownersByEstate)) {
    const kanoniskId = ejere.estateById[estateId]?.id ?? estateId;
    kort.set(kanoniskId, [...(kort.get(kanoniskId) ?? []), ...raekker.map(({ personId }) => personId)]);
  }
  return kort;
}

export function passerTilKortPeriode(punkt: GeoPoint, { periode, visUdenAar }: Pick<KortFiltre, 'periode' | 'visUdenAar'>): boolean {
  if (!periode) return true;
  const status = periodeStatus(punkt, periode);
  return status === 'inde' || (status === 'uden-aar' && visUdenAar);
}

export function filtrerKortPunkter(
  points: GeoPoint[], model: Model, f: KortFiltre, ejere: GodsEjere | null = null,
): GeoPoint[] {
  if (filtreAktive(f) === 0) return points;

  const linje = f.linje === null ? null : kanoniskLinje(model.lineage, f.linje);
  const godsEjere = linje !== null && ejere ? ejereVedGods(ejere) : null;

  return points.filter((punkt) => {
    if (!passerTilKortPeriode(punkt, f)) return false;
    if (!f.lag.includes(lagFor(punkt.kind))) return false;
    if (punkt.kind === 'estate') {
      if (linje === null) return true;
      const ejerIds = punkt.estateId ? godsEjere?.get(punkt.estateId) ?? [] : [];
      return ejerIds.some((id) => personHoererTilLinjen(model, linje, id));
    }
    if (linje === null) return true;
    if (punkt.kind !== 'vielse') return personHoererTilLinjen(model, linje, punkt.personId);
    const union = punkt.unionId ? model.indexes.unionById[punkt.unionId] : undefined;
    return personHoererTilLinjen(model, linje, union?.p1) || personHoererTilLinjen(model, linje, union?.p2);
  });
}
