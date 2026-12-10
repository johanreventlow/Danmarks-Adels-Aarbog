// ---- Slægtens kort (overbliks-kort) ----
// Fuldskærms-kort over ALLE geo-punkter (personhændelser + godser), filtrerbart pr. linje.
// Udtrukket fra Folgesvend.tsx (review 27 W-K1) — samme komponent, blot flyttet fil.
import { Suspense, useMemo, useState, type CSSProperties } from 'react';
import { T } from '../theme';
import type { Model } from '../data/types';
import { kanoniskeLinjerPrPerson, synligeLinjer } from '../data/lineage';
import { filterByLineage, periodeStatus, type Periode } from '@daa/core';
import { ViewHeader } from './primitives';
import { GeoMap, MapFallback } from './lazyMaps';
import { PeriodeVaelger } from './PeriodeVaelger';
import type { GeoPoint } from '../data/types';

// Stabil tom liste: et nyt [] pr. gengivelse ville få kortet til at sætte data og zoome ud igen.
const INGEN: GeoPoint[] = [];

export function OverviewMapView({ model, geoLoading, onPickPerson, onPickEstate }: {
  model: Model | null; geoLoading: boolean; onPickPerson: (id: string) => void; onPickEstate: (id: string) => void;
}) {
  const [linje, setLinje] = useState<string | null>(null);
  const [periode, setPeriode] = useState<Periode | null>(null);
  const [visUdenAar, setVisUdenAar] = useState(true);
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
  const points = useMemo(
    () => periode ? linjePunkter.filter((p) => periodeStatus(p, periode) === 'inde') : linjePunkter,
    [linjePunkter, periode],
  );
  const udenAar = useMemo(() => periode
    ? linjePunkter.filter((p) => periodeStatus(p, periode) === 'uden-aar')
    : linjePunkter.filter((p) => p.aarUfuldstaendig || !p.aar.some(({ fra, til }) => fra != null || til != null)),
  [linjePunkter, periode]);
  const daempede = periode && visUdenAar ? udenAar : INGEN;
  const spaend = useMemo(() => allPoints.flatMap((p) => p.aar), [allPoints]);
  const antal = points.length + daempede.length;
  const periodeTekst = periode ? `${periode.fra}–${periode.til} · ` : '';
  const linjenavn = linjeList.find((l) => l.linje === linje)?.navn;
  const kortlaegning = linje
    ? ` for ${linjenavn ?? 'linje ' + linje}`
    : periode ? '' : ' — flere følger efterhånden som slægtens steder kortlægges';
  const chip = (active: boolean): CSSProperties => ({
    fontSize: 12.5, fontWeight: 600, minHeight: 44, padding: '6px 12px', borderRadius: 999, cursor: 'pointer',
    border: '1px solid ' + (active ? T.bordeaux : T.line),
    background: active ? T.bordeauxTint : T.surfaceSunken, color: active ? T.bordeaux : T.inkMuted,
  });
  return (
    <div style={{ padding: '30px 40px 0', height: 'calc(100vh - 60px)', display: 'flex', flexDirection: 'column' }}>
      <ViewHeader title="Slægtens kort" />
      <div style={{ fontSize: 14, color: T.inkMuted, marginTop: 4, marginBottom: 12 }}>
        {geoLoading ? 'Indlæser kortlagte steder…'
          : `${periodeTekst}${antal} ${antal === 1 ? 'sted' : 'steder'} kortlagt${kortlaegning}.`}
      </div>
      <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'flex-end', gap: 16, marginBottom: 16 }}>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
          <button onClick={() => setLinje(null)} style={chip(linje === null)}>Hele slægten</button>
          {linjeList.map((l) => (
            <button key={l.linje} onClick={() => setLinje(l.linje)} style={chip(linje === l.linje)}>
              {l.navn ?? `Linje ${l.linje}`}
            </button>
          ))}
        </div>
        <PeriodeVaelger
          spaend={spaend}
          periode={periode} onPeriode={setPeriode}
          udenAar={udenAar.length} visUdenAar={visUdenAar} onVisUdenAar={setVisUdenAar}
        />
      </div>
      <div style={{ flex: 1, minHeight: 0, paddingBottom: 24 }}>
        {geoLoading ? (
          <MapFallback height="100%" />
        ) : antal ? (
          <Suspense fallback={<MapFallback height="100%" />}>
            <GeoMap
              points={linjePunkter}
              periode={periode}
              visUdenAar={visUdenAar}
              mode="explorer"
              pynt={{ kartouche: 'Slægtens Kort' }}
              // Midlertidigt: åbner første person/gods; boksen med alle personer kommer i spor 4, del 2.
              onStedPress={(s) => {
                const p = s.punkter.find((q) => q.personId || q.estateId);
                if (p?.personId) onPickPerson(p.personId); else if (p?.estateId) onPickEstate(p.estateId);
              }}
            />
          </Suspense>
        ) : <div style={{ color: T.inkMuted }}>Ingen steder kortlagt{periode ? ' i den valgte periode' : ' endnu'}{linje ? ' for denne linje' : ''}.</div>}
      </div>
    </div>
  );
}
