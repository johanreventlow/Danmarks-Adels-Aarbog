// ---- Slægtens kort (overbliks-kort) ----
// Fuldskærms-kort over ALLE geo-punkter (personhændelser + godser), filtrerbart pr. linje.
// Udtrukket fra Folgesvend.tsx (review 27 W-K1) — samme komponent, blot flyttet fil.
import { Suspense, useMemo, useState } from 'react';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import type { Model } from '../data/types';
import { kanoniskeLinjerPrPerson, synligeLinjer } from '../data/lineage';
import { EMPTY_GEO, filterByLineage, samlKortSteder, stederIHjemomraadet, KORT_LAG, type KortLag, type Periode } from '@daa/core';
import { ViewHeader } from './primitives';
import { GeoMap, MapFallback } from './lazyMaps';
import { KortFejl } from './KortFejl';
import { KortFiltre, type FilterNavn } from './KortFiltre';
import { StederIUdsnittet, type Udsnit } from './StederIUdsnittet';
import { pathForMode } from '../data/nav';
import { Link } from '../Link';
import type { GeoPoint } from '../data/types';

// Stabil tom liste: et nyt [] pr. gengivelse ville få kortet til at sætte data og zoome ud igen.
const INGEN: GeoPoint[] = [];

export function OverviewMapView({ model, geoLoading: henter, geoFejl = false, onProevGeoIgen, onPickPerson, onPickEstate, slaegtNavn, onFaelleskort }: {
  onFaelleskort?: () => void;
  slaegtNavn?: string; model: Model | null; geoLoading: boolean; geoFejl?: boolean; onProevGeoIgen?: () => void; onPickPerson: (id: string) => void; onPickEstate: (id: string) => void;
}) {
  const smal = useSmalSkaerm(); // på telefon skal der være plads til at rulle forbi kortet til stedlisten
  const [linje, setLinje] = useState<string | null>(null);
  const [aaben, setAaben] = useState<FilterNavn | null>(null);
  const [periode, setPeriode] = useState<Periode | null>(null);
  const [visUdenAar, setVisUdenAar] = useState(true);
  const [visAlle, setVisAlle] = useState(false); // ellers åbner kortet på Danmark, Holsten og Skåne (R38-19)
  const [udsnit, setUdsnit] = useState<Udsnit | null>(null);
  // Stabil tilstandsværdi: GeoMap tilpasser udsnittet, når samlingen skifter, så lag må ikke være et nyt array pr. gengivelse.
  const [lag, setLag] = useState<KortLag[]>([...KORT_LAG]);
  // Før modellen og stederne er landet, er svaret »henter« og ikke »0 steder«.
  const geoLoading = henter || (!geoFejl && (!model?.geo || model.geo === EMPTY_GEO));
  const allPoints = model?.geo?.points ?? INGEN;
  const linjeList = synligeLinjer(model?.lineage?.list ?? []);
  // Listerne huskes (useMemo), så GeoMap kun får nye punkter, når linje, periode eller data skifter — ellers ville
  // hver gengivelse af siden zoome kortet tilbage til alle punkter (review #656).
  const lineage = model?.lineage;
  const linjePunkter = useMemo(
    // Chippens nøgle er kanonisk (én pr. linje på tværs af udgaver); filtret slår op i samme nøglerum.
    () => linje ? filterByLineage(allPoints, kanoniskeLinjerPrPerson(lineage), linje, { includeNonPerson: true }) : allPoints,
    [allPoints, lineage, linje],
  );
  // Samme samling som kortet selv bygger (GeoMap kalder samlKortSteder med de samme argumenter); overskriften tæller
  // steder. Chipsenes tal (`lagtal`: gælder alle lag, så et slukket lag stadig viser, hvad det ville give) og tallet
  // bag »Vis også dem uden årstal« (`udenAar`: personer/godser, uanset om valget er slået til) kommer fra samme kald.
  const samling = useMemo(
    () => samlKortSteder(linjePunkter, { lag, periode, visUdenAar, medBegivenheder: true }),
    [linjePunkter, lag, periode, visUdenAar],
  );
  const { lagtal, udenAar } = samling;
  const antal = samling.steder.length + samling.graa.length;
  const alleSteder = useMemo(() => [...samling.steder, ...samling.graa], [samling]);
  const hjemme = useMemo(() => stederIHjemomraadet(alleSteder).length, [alleSteder]);
  const ude = hjemme ? alleSteder.length - hjemme : 0;
  // Kun når kortet er tomt med nogle lag slået fra: er det også tomt med alle lag, er det perioden, ikke lagene, der er skyld.
  const tomMedAlleLag = useMemo(() => {
    if (antal > 0 || lag.length >= KORT_LAG.length) return false;
    const alle = samlKortSteder(linjePunkter, { periode, visUdenAar });
    return alle.steder.length + alle.graa.length === 0;
  }, [antal, lag, linjePunkter, periode, visUdenAar]);
  const tomTekst = antal > 0 ? undefined
    : lag.length < KORT_LAG.length && !tomMedAlleLag ? 'Ingen steder med de valgte lag.'
      : `Ingen steder kortlagt${periode ? ' i den valgte periode' : ' endnu'}${linje ? ' for denne linje' : ''}.`;
  const spaend = useMemo(() => allPoints.flatMap((p) => p.aar), [allPoints]);
  const periodeTekst = periode ? `${periode.fra}–${periode.til} · ` : '';
  const linjenavn = linjeList.find((l) => l.linje === linje)?.navn;
  const kortlaegning = linje
    ? ` for ${linjenavn ?? 'linje ' + linje}`
    : periode ? '' : ' — flere følger efterhånden som slægtens steder kortlægges';
  return (
    <div style={{ padding: '30px clamp(16px, 4vw, 40px) 0' }}>
    <div>
      <ViewHeader title="Slægtens kort" slaegt={slaegtNavn} />
      <div style={{ fontSize: 14, color: T.inkMuted, marginTop: 4, marginBottom: 12 }}>
        {geoLoading ? 'Indlæser kortlagte steder…'
          : geoFejl ? <KortFejl tekst={allPoints.length ? 'Nogle steder kunne ikke hentes.' : undefined} onProevIgen={onProevGeoIgen} />
          : `${periodeTekst}${antal} ${antal === 1 ? 'sted' : 'steder'} kortlagt${kortlaegning}.`}
        {!geoLoading && ude > 0 && (
          <> {ude} ligger uden for Danmark, Holsten og Skåne.{' '}
            <button type="button" onClick={() => setVisAlle(!visAlle)} style={{ font: 'inherit', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: 0, cursor: 'pointer', textDecoration: 'underline' }}>
              {visAlle ? 'Tilbage til hjemområdet' : 'Vis alle steder'}
            </button></>
        )}
        {onFaelleskort && <>{' '}<Link href={pathForMode('faelleskort')} onNavigate={onFaelleskort} style={{ fontWeight: 600, color: T.bordeaux }}>Se alle slægter på kortet</Link></>}
      </div>
      {/* Fradraget er sidehoved, bjælke og overskrift, så hele kortet er på skærmen; mindstehøjden gælder selve
          kortet og giver plads til at rulle forbi det på en telefon på tværs. */}
      <div style={{ height: smal ? 'max(min(260px, 100vh - 165px), 62vh - 130px)' : 'max(min(300px, 100vh - 165px), 100vh - 296px)', marginBottom: 24 }}>
        {geoFejl && !allPoints.length ? null : geoLoading ? (
          <MapFallback height="100%" />
        ) : (
          <Suspense fallback={<MapFallback height="100%" />}>
            <GeoMap
              points={linjePunkter}
              lag={lag}
              periode={periode}
              visUdenAar={visUdenAar}
              mode="explorer"
              fuldSkaerm
              pynt={{ kartouche: 'Slægtens Kort' }}
              personNavn={(id) => model?.byId?.[id]?.name ?? null}
              onVaelgPerson={onPickPerson}
              onVaelgGods={onPickEstate}
              filtre={
                <KortFiltre
                  aaben={aaben} onAaben={setAaben}
                  linjer={linjeList} linje={linje} onLinje={setLinje}
                  spaend={spaend} periode={periode} onPeriode={setPeriode}
                  udenAar={udenAar} visUdenAar={visUdenAar} onVisUdenAar={setVisUdenAar}
                  lag={lag} lagtal={lagtal} onLag={setLag}
                />
              }
              filtreAabne={aaben !== null}
              onLukFiltre={() => setAaben(null)}
              tomTekst={tomTekst}
              onUdsnit={setUdsnit}
              hjemomraadet={!visAlle}
            />
          </Suspense>
        )}
      </div>
    </div>
    {!geoLoading && (
      <StederIUdsnittet steder={alleSteder} udsnit={udsnit} personNavn={(id) => model?.byId?.[id]?.name ?? null}
        onPickPerson={onPickPerson} onPickEstate={onPickEstate} />
    )}
    </div>
  );
}
