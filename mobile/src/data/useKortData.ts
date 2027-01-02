import { EMPTY_GEO, KORT_LAG, kortetsVaaben, kortkreds, kredsensGeo, lagFor, type Kortkreds, samlKortSteder, valgteSlaegtersGeo, type AarSpaend, type GeoPoint, type KortLag, type Periode } from '@daa/core';
import { useCallback, useMemo, useState } from 'react';
import { useGeoOnMount } from '../hooks/useGeoOnMount';
import { harRigtigeData, useStore } from '../store/useStore';
import { erSynligtPunkt, kortSteder, stedetsIndholdFraPunkter, stedsnoegle, type KortSted, type StedIndhold } from './kort';
import { filtrerKortPunkter, passerTilKortPeriode, STANDARD_KORTFILTRE, type KortFiltre } from './kortFiltre';
import { personensPunkter } from './kortSoegning';

const INGEN_STEDER: KortSted[] = [];
const INGEN_VAABEN: readonly string[] = [];

export type KortStatus = 'henter' | 'klar' | 'fejl' | 'offline';

export function useKortData(opts?: { filtre?: KortFiltre; fokusPerson?: string | null; kreds?: Kortkreds; slug?: string }): {
  status: KortStatus; steder: KortSted[]; lagtal: Record<KortLag, number>; tomMedAlleLag: boolean;
  indhold: (noegle: string) => StedIndhold | null;
  spaend: AarSpaend[]; antalUdenAar: (periode: Periode) => number;
  genhent: () => void; fokus: { personId: string; navn: string } | null;
  vaaben: readonly string[]; // slægterne, hvis våben står på kortet (slug)
} {
  const { filtre = STANDARD_KORTFILTRE, fokusPerson = null, kreds = 'egne', slug } = opts ?? {};
  // Kun personens egne steder vises som en livsrejse; anernes kort er et almindeligt kort med mange personer.
  const egen = kreds === 'egne' ? fokusPerson : null;
  const { slaegter: valgteSlaegter, linje, lag, visUdenAar } = filtre;
  const fra = filtre.periode?.fra;
  const til = filtre.periode?.til;
  const periode = useMemo(() => fra === undefined || til === undefined ? null : { fra, til }, [fra, til]);
  const source = useStore((s) => s.source);
  const rigtigeData = useStore(harRigtigeData);
  const modelStatus = useStore((s) => s.status);
  const heleGeo = useStore((s) => s.geo);
  const slaegter = useStore((s) => s.slaegter);
  const model = useStore((s) => s.model);
  const aux = useStore((s) => s.aux);
  // På en slægts side den slægt, på det fælles kort de valgte: personernes steder og besiddelserne. Med én synlig slægt deles intet op.
  const geo = useMemo(() => model ? valgteSlaegtersGeo(heleGeo, model, aux?.estateList ?? [], slug ? [slug] : valgteSlaegter, slaegter) : heleGeo,
    [heleGeo, model, aux, slaegter, slug, valgteSlaegter]);
  const geoLoading = useStore((s) => s.geoLoading);
  const geoLoaded = useStore((s) => s.geoLoaded);
  const geoFejl = useStore((s) => s.geoFejl);
  const genhentGeo = useStore((s) => s.genhentGeo);
  const friskFejl = useStore((s) => s.friskFejl);
  const genhentFrisk = useStore((s) => s.genhentFrisk);
  const load = useStore((s) => s.load);
  useGeoOnMount();

  const person = fokusPerson === null ? null : model?.byId[fokusPerson];
  const fokus = useMemo(() => person ? { personId: person.id, navn: person.name } : null, [person]);
  const grundPunkter = useMemo(() => {
    if (fokusPerson === null) return geo.points;
    if (!fokus) return EMPTY_GEO.points;
    // Aner går på tværs af slægter, så de valgte slægter og slægtens egen side begrænser dem ikke.
    if (kreds !== 'egne') return model ? kredsensGeo(heleGeo, kortkreds(model, fokus.personId, kreds), aux?.estateList ?? [], model).points : EMPTY_GEO.points;
    if (!aux) return geo.byPerson[fokus.personId] ?? EMPTY_GEO.points;
    return personensPunkter(fokus.personId, geo, aux);
  }, [geo, heleGeo, model, aux, fokusPerson, fokus, kreds]);
  const spaend = useMemo(() => grundPunkter.flatMap((p) => p.aar), [grundPunkter]);
  // Kun linjen filtrerer her (ikke lagene), så lagtallene ikke ændrer sig, når et lag slås fra.
  const punkterFoerPeriode = useMemo(() => {
    if (!model) return grundPunkter;
    const synlige = grundPunkter.filter((punkt) => erSynligtPunkt(punkt, model));
    return filtrerKortPunkter(synlige, model, { ...STANDARD_KORTFILTRE, linje }, aux);
  }, [grundPunkter, model, aux, linje]);
  const samling = useMemo(
    () => samlKortSteder(punkterFoerPeriode, { lag, periode, visUdenAar }),
    [punkterFoerPeriode, lag, periode, visUdenAar],
  );
  const alleSteder = useMemo(
    () => rigtigeData && model ? kortSteder(samling, egen === null) : INGEN_STEDER,
    [rigtigeData, model, samling, egen],
  );
  // Våbnene står på kortet, når læseren har valgt slægter eller en persons aner; ikke ved Alle slægter.
  const vaaben = useMemo(() => {
    const valg = fokusPerson !== null ? (kreds !== 'egne' && model ? { kreds: kortkreds(model, fokusPerson, kreds) } : null)
      : valgteSlaegter.length > 0 ? { slugs: valgteSlaegter } : null;
    if (!valg || !model) return null;
    return kortetsVaaben([...samling.steder, ...samling.graa].map((s) => s.originaler), model, slaegter, aux?.estateList ?? [], valg);
  }, [fokusPerson, kreds, model, valgteSlaegter, samling, slaegter, aux]);
  const steder = useMemo(() => vaaben ? alleSteder.map((s, i) => ({ ...s, slugs: vaaben.prSted[i] })) : alleSteder, [alleSteder, vaaben]);
  // Kun når kortet er tomt med nogle lag slået fra: er det også tomt med alle lag, er det perioden, ikke lagene, der er skyld.
  const tomMedAlleLag = useMemo(() => {
    if (steder.length > 0 || lag.length >= KORT_LAG.length) return false;
    const alle = samlKortSteder(punkterFoerPeriode, { periode, visUdenAar });
    return alle.steder.length + alle.graa.length === 0;
  }, [steder, lag, punkterFoerPeriode, periode, visUdenAar]);
  const antalUdenAar = useCallback(
    (valg: Periode) => samlKortSteder(punkterFoerPeriode, { lag, periode: valg }).udenAar,
    [punkterFoerPeriode, lag],
  );
  const punkterVedNoegle = useMemo(() => {
    const grupper = new Map<string, GeoPoint[]>();
    for (const punkt of punkterFoerPeriode) {
      if (!lag.includes(lagFor(punkt.kind)) || !passerTilKortPeriode(punkt, { periode, visUdenAar })) continue;
      const noegle = stedsnoegle(punkt);
      const gruppe = grupper.get(noegle);
      if (gruppe) gruppe.push(punkt);
      else grupper.set(noegle, [punkt]);
    }
    return grupper;
  }, [punkterFoerPeriode, lag, periode, visUdenAar]);
  const samletVedNoegle = useMemo(() => new Map([...samling.steder, ...samling.graa].map((s) => [s.noegle, s])), [samling]);
  const stedNavne = useMemo(() => new Map(steder.map((sted) => [sted.noegle, sted.navn])), [steder]);
  const indhold = useMemo(() => {
    const cache = new Map<string, StedIndhold | null>();
    return (noegle: string) => {
      if (!rigtigeData || !model || !aux) return null;
      const punkter = punkterVedNoegle.get(noegle);
      if (!punkter) return null;
      const gemt = cache.get(noegle);
      if (gemt !== undefined) return gemt;
      const resultat = stedetsIndholdFraPunkter(
        punkter, model, aux, periode, stedNavne.get(noegle), samletVedNoegle.get(noegle), egen ?? undefined,
      );
      cache.set(noegle, resultat);
      return resultat;
    };
  }, [rigtigeData, punkterVedNoegle, model, aux, periode, stedNavne, samletVedNoegle, egen]);
  const manglerFriskGeo = source === 'cache' && friskFejl && !geoLoaded;
  const genhent = useCallback(() => {
    void (!rigtigeData ? load() : manglerFriskGeo ? genhentFrisk() : genhentGeo());
  }, [rigtigeData, load, manglerFriskGeo, genhentFrisk, genhentGeo]);

  let status: KortStatus;
  if (source === null && (modelStatus === 'idle' || modelStatus === 'loading')) status = 'henter';
  else if (!rigtigeData) status = 'offline';
  else if (geoFejl || manglerFriskGeo) status = 'fejl';
  else status = geoLoading || !geoLoaded ? 'henter' : 'klar';
  return { status, steder, lagtal: samling.lagtal, tomMedAlleLag, indhold, genhent, fokus, spaend, antalUdenAar, vaaben: vaaben?.slugs ?? INGEN_VAABEN };
}

export function useValgtSted(steder: KortSted[]): [string | null, (n: string | null) => void] {
  const [valgt, vaelg] = useState<string | null>(null);
  if (valgt !== null && !steder.some((sted) => sted.noegle === valgt)) {
    vaelg(null);
    return [null, vaelg];
  }
  return [valgt, vaelg];
}
