import { EMPTY_GEO, periodeStatus, type AarSpaend, type GeoPoint, type Periode } from '@daa/core';
import { useCallback, useMemo, useState } from 'react';
import { useGeoOnMount } from '../hooks/useGeoOnMount';
import { useStore } from '../store/useStore';
import { grupperKortSteder, stedetsIndholdFraPunkter, stedsnoegle, type KortSted, type StedIndhold } from './kort';
import { filtrerKortPunkter, STANDARD_KORTFILTRE, type KortFiltre } from './kortFiltre';
import { personensPunkter } from './kortSoegning';

const INGEN_STEDER: KortSted[] = [];

export type KortStatus = 'henter' | 'klar' | 'fejl' | 'offline';

export function useKortData(opts?: { filtre?: KortFiltre; fokusPerson?: string | null }): {
  status: KortStatus; steder: KortSted[]; indhold: (noegle: string) => StedIndhold | null;
  spaend: AarSpaend[]; antalUdenAar: (periode: Periode) => number;
  genhent: () => void; fokus: { personId: string; navn: string } | null;
} {
  const { filtre = STANDARD_KORTFILTRE, fokusPerson = null } = opts ?? {};
  const { linje, besiddelser, personer, visUdenAar } = filtre;
  const fra = filtre.periode?.fra;
  const til = filtre.periode?.til;
  const periode = useMemo(() => fra === undefined || til === undefined ? null : { fra, til }, [fra, til]);
  const source = useStore((s) => s.source);
  const modelStatus = useStore((s) => s.status);
  const geo = useStore((s) => s.geo);
  const model = useStore((s) => s.model);
  const aux = useStore((s) => s.aux);
  const geoLoading = useStore((s) => s.geoLoading);
  const geoLoaded = useStore((s) => s.geoLoaded);
  const geoFejl = useStore((s) => s.geoFejl);
  const genhentGeo = useStore((s) => s.genhentGeo);
  useGeoOnMount();

  const person = fokusPerson === null ? null : model?.byId[fokusPerson];
  const fokus = useMemo(() => person ? { personId: person.id, navn: person.name } : null, [person]);
  const grundPunkter = useMemo(() => {
    if (fokusPerson === null) return geo.points;
    if (!fokus) return EMPTY_GEO.points;
    if (!aux) return geo.byPerson[fokus.personId] ?? EMPTY_GEO.points;
    return personensPunkter(fokus.personId, geo, aux);
  }, [geo, aux, fokusPerson, fokus]);
  const spaend = useMemo(() => grundPunkter.flatMap((p) => p.aar), [grundPunkter]);
  const punkterFoerPeriode = useMemo(
    () => model ? filtrerKortPunkter(grundPunkter, model, { ...STANDARD_KORTFILTRE, linje, besiddelser, personer }, aux) : grundPunkter,
    [grundPunkter, model, aux, linje, besiddelser, personer],
  );
  const points = useMemo(
    () => model ? filtrerKortPunkter(punkterFoerPeriode, model, { ...STANDARD_KORTFILTRE, periode, visUdenAar }) : punkterFoerPeriode,
    [punkterFoerPeriode, model, periode, visUdenAar],
  );
  const antalUdenAar = useCallback((valg: Periode) => punkterFoerPeriode.filter(
    (punkt) => periodeStatus(punkt, valg) === 'uden-aar',
  ).length, [punkterFoerPeriode]);
  const steder = useMemo(() => source === 'live' && model ? grupperKortSteder(points, model, periode) : INGEN_STEDER, [source, points, model, periode]);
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
      const resultat = stedetsIndholdFraPunkter(punkter, model, aux, periode);
      cache.set(noegle, resultat);
      return resultat;
    };
  }, [source, punkterVedNoegle, model, aux, periode]);
  const genhent = useCallback(() => { void genhentGeo(); }, [genhentGeo]);

  let status: KortStatus;
  if (source === null && (modelStatus === 'idle' || modelStatus === 'loading')) status = 'henter';
  else if (source !== 'live') status = 'offline';
  else if (geoFejl) status = 'fejl';
  else status = geoLoading || !geoLoaded ? 'henter' : 'klar';
  return { status, steder, indhold, genhent, fokus, spaend, antalUdenAar };
}

export function useValgtSted(steder: KortSted[]): [string | null, (n: string | null) => void] {
  const [valgt, vaelg] = useState<string | null>(null);
  if (valgt !== null && !steder.some((sted) => sted.noegle === valgt)) {
    vaelg(null);
    return [null, vaelg];
  }
  return [valgt, vaelg];
}
