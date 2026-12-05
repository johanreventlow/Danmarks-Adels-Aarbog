import type { GeoPoint } from '@daa/core';
import { useCallback, useMemo, useState } from 'react';
import { useGeoOnMount } from '../hooks/useGeoOnMount';
import { useStore } from '../store/useStore';
import { grupperKortSteder, stedetsIndholdFraPunkter, stedsnoegle, type KortSted, type StedIndhold } from './kort';

export type KortStatus = 'henter' | 'klar' | 'fejl' | 'offline';

export function useKortData(): { status: KortStatus; steder: KortSted[];
  indhold: (noegle: string) => StedIndhold | null; genhent: () => void } {
  const source = useStore((s) => s.source);
  const modelStatus = useStore((s) => s.status);
  const points = useStore((s) => s.geo.points);
  const model = useStore((s) => s.model);
  const aux = useStore((s) => s.aux);
  const geoLoading = useStore((s) => s.geoLoading);
  const geoLoaded = useStore((s) => s.geoLoaded);
  const geoFejl = useStore((s) => s.geoFejl);
  const genhentGeo = useStore((s) => s.genhentGeo);
  useGeoOnMount();

  const steder = useMemo(() => source === 'live' && model ? grupperKortSteder(points, model) : [], [source, points, model]);
  const punkterVedNoegle = useMemo(() => {
    const grupper = new Map<string, GeoPoint[]>();
    for (const punkt of points) {
      const noegle = stedsnoegle(punkt);
      const gruppe = grupper.get(noegle);
      if (gruppe) gruppe.push(punkt);
      else grupper.set(noegle, [punkt]);
    }
    return grupper;
  }, [points]);
  const indhold = useMemo(() => {
    const cache = new Map<string, StedIndhold | null>();
    return (noegle: string) => {
      if (source !== 'live' || !model || !aux) return null;
      const punkter = punkterVedNoegle.get(noegle);
      if (!punkter) return null;
      const gemt = cache.get(noegle);
      if (gemt !== undefined) return gemt;
      const resultat = stedetsIndholdFraPunkter(punkter, model, aux);
      cache.set(noegle, resultat);
      return resultat;
    };
  }, [source, punkterVedNoegle, model, aux]);
  const genhent = useCallback(() => { void genhentGeo(); }, [genhentGeo]);

  let status: KortStatus;
  if (source === null && (modelStatus === 'idle' || modelStatus === 'loading')) status = 'henter';
  else if (source !== 'live') status = 'offline';
  else if (geoFejl) status = 'fejl';
  else status = geoLoading || !geoLoaded ? 'henter' : 'klar';
  return { status, steder, indhold, genhent };
}

export function useValgtSted(steder: KortSted[]): [string | null, (n: string | null) => void] {
  const [valgt, vaelg] = useState<string | null>(null);
  if (valgt !== null && !steder.some((sted) => sted.noegle === valgt)) {
    vaelg(null);
    return [null, vaelg];
  }
  return [valgt, vaelg];
}
