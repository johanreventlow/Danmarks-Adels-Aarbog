import { kanoniskLinje, kanoniskeLinjer, type GeoPoint, type Model } from '@daa/core';

export type KortFiltre = { linje: string | null; besiddelser: boolean; personer: boolean };
export const STANDARD_KORTFILTRE: KortFiltre = { linje: null, besiddelser: true, personer: true };

export function filtreAktive(f: KortFiltre): number {
  return Number(f.linje !== null) + Number(!f.besiddelser) + Number(!f.personer);
}

export function filtrerKortPunkter(points: GeoPoint[], model: Model, f: KortFiltre): GeoPoint[] {
  if (filtreAktive(f) === 0) return points;

  const linje = f.linje === null ? null : kanoniskLinje(model.lineage, f.linje);
  const hoererTilLinjen = (id: string | null | undefined) =>
    !!id && !!model.byId[id] && kanoniskeLinjer(model.lineage, id).some((key) => key === linje);

  return points.filter((punkt) => {
    if (punkt.kind === 'estate') return f.besiddelser;
    if (!f.personer) return false;
    if (linje === null) return true;
    if (punkt.kind !== 'vielse') return hoererTilLinjen(punkt.personId);
    const union = punkt.unionId ? model.indexes.unionById[punkt.unionId] : undefined;
    return hoererTilLinjen(union?.p1) || hoererTilLinjen(union?.p2);
  });
}
