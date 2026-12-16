// ---- Slægtens kort (overbliks-kort) ----
// Fuldskærms-kort over ALLE geo-punkter (personhændelser + godser), filtrerbart pr. linje.
// Udtrukket fra Folgesvend.tsx (review 27 W-K1) — samme komponent, blot flyttet fil.
import { Suspense, useMemo, useState } from 'react';
import { T } from '../theme';
import type { Model } from '../data/types';
import { kanoniskeLinjerPrPerson, synligeLinjer } from '../data/lineage';
import { filterByLineage, samlKortSteder, KORT_LAG, type KortLag, type Periode } from '@daa/core';
import { LagVaelger } from './LagVaelger';
import { ViewHeader } from './primitives';
import { GeoMap, MapFallback } from './lazyMaps';
import { PeriodeVaelger } from './PeriodeVaelger';
import { kortChipStil } from './kortChipStil';
import type { GeoPoint } from '../data/types';

// Stabil tom liste: et nyt [] pr. gengivelse ville få kortet til at sætte data og zoome ud igen.
const INGEN: GeoPoint[] = [];

export function OverviewMapView({ model, geoLoading, onPickPerson, onPickEstate }: {
  model: Model | null; geoLoading: boolean; onPickPerson: (id: string) => void; onPickEstate: (id: string) => void;
}) {
  const [linje, setLinje] = useState<string | null>(null);
  const [periode, setPeriode] = useState<Periode | null>(null);
  const [visUdenAar, setVisUdenAar] = useState(true);
  // Stabil tilstandsværdi: GeoMap tilpasser udsnittet, når samlingen skifter, så lag må ikke være et nyt array pr. gengivelse.
  const [lag, setLag] = useState<KortLag[]>([...KORT_LAG]);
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
    () => samlKortSteder(linjePunkter, { lag, periode, visUdenAar }),
    [linjePunkter, lag, periode, visUdenAar],
  );
  const { lagtal, udenAar } = samling;
  const antal = samling.steder.length + samling.graa.length;
  // Kun når kortet er tomt med nogle lag slået fra: er det også tomt med alle lag, er det perioden, ikke lagene, der er skyld.
  const tomMedAlleLag = useMemo(() => {
    if (antal > 0 || lag.length >= KORT_LAG.length) return false;
    const alle = samlKortSteder(linjePunkter, { periode, visUdenAar });
    return alle.steder.length + alle.graa.length === 0;
  }, [antal, lag, linjePunkter, periode, visUdenAar]);
  const spaend = useMemo(() => allPoints.flatMap((p) => p.aar), [allPoints]);
  const periodeTekst = periode ? `${periode.fra}–${periode.til} · ` : '';
  const linjenavn = linjeList.find((l) => l.linje === linje)?.navn;
  const kortlaegning = linje
    ? ` for ${linjenavn ?? 'linje ' + linje}`
    : periode ? '' : ' — flere følger efterhånden som slægtens steder kortlægges';
  return (
    <div style={{ padding: '30px 40px 0', height: 'calc(100vh - 60px)', display: 'flex', flexDirection: 'column' }}>
      <ViewHeader title="Slægtens kort" />
      <div style={{ fontSize: 14, color: T.inkMuted, marginTop: 4, marginBottom: 12 }}>
        {geoLoading ? 'Indlæser kortlagte steder…'
          : `${periodeTekst}${antal} ${antal === 1 ? 'sted' : 'steder'} kortlagt${kortlaegning}.`}
      </div>
      <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'flex-end', gap: 16, marginBottom: 16 }}>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
          <button onClick={() => setLinje(null)} style={kortChipStil(linje === null)}>Hele slægten</button>
          {linjeList.map((l) => (
            <button key={l.linje} onClick={() => setLinje(l.linje)} style={kortChipStil(linje === l.linje)}>
              {l.navn ?? `Linje ${l.linje}`}
            </button>
          ))}
        </div>
        <LagVaelger valgte={lag} lagtal={lagtal} onValgte={setLag} />
        <PeriodeVaelger
          spaend={spaend}
          periode={periode} onPeriode={setPeriode}
          udenAar={udenAar} visUdenAar={visUdenAar} onVisUdenAar={setVisUdenAar}
        />
      </div>
      <div style={{ flex: 1, minHeight: 0, paddingBottom: 24 }}>
        {geoLoading ? (
          <MapFallback height="100%" />
        ) : antal ? (
          <Suspense fallback={<MapFallback height="100%" />}>
            <GeoMap
              points={linjePunkter}
              lag={lag}
              periode={periode}
              visUdenAar={visUdenAar}
              mode="explorer"
              pynt={{ kartouche: 'Slægtens Kort' }}
              personNavn={(id) => model?.byId[id]?.name ?? null}
              onVaelgPerson={onPickPerson}
              onVaelgGods={onPickEstate}
            />
          </Suspense>
        ) : lag.length < KORT_LAG.length && !tomMedAlleLag ? (
          <div style={{ color: T.inkMuted }}>Ingen steder med de valgte lag.</div>
        ) : <div style={{ color: T.inkMuted }}>Ingen steder kortlagt{periode ? ' i den valgte periode' : ' endnu'}{linje ? ' for denne linje' : ''}.</div>}
      </div>
    </div>
  );
}
