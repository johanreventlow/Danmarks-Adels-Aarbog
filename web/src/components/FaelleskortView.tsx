// ---- Det fælles kort (/kort): alle slægter, valgte slægter eller en persons aner ----
// Spor B i spec 2026-12-29-web-og-kort-flere-slaegter. Reglerne bor i @daa/core og er de samme som i appen.
import { Suspense, useMemo, useState, type CSSProperties } from 'react';
import {
  anekreds, boundsOf, EMPTY_GEO, filterByLineage, KORT_LAG, kortAfstand, kortetsVaaben, kortkreds, kredsensGeo, LANDSDEL_MAX_ZOOM, linjerPrSlaegt, punktSlaegter, samlKortSteder, stederPrLandsdel, valgteSlaegtersGeo,
  type Kortkreds, type KortLag, type KortStedSamlet, type Periode,
} from '@daa/core';
import { kanoniskeLinjerPrPerson, synligeLinjer } from '../data/lineage';
import type { Slaegt } from '../data/nav';
import type { EstateItem } from '../data/public';
import type { GeoPoint, LinjeEntry, Model } from '../data/types';
import { useVaabenMaerker } from '../data/useSlaegtsVaaben';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { KortFejl } from './KortFejl';
import { KortFiltre, type FilterNavn } from './KortFiltre';
import { KortViser } from './KortViser';
import type { KortOverblik } from './kortOverblik';
import { GeoMap, MapFallback } from './lazyMaps';
import { ViewHeader } from './primitives';
import { StedFortaelling } from './StedFortaelling';
import { StederIUdsnittet, type Udsnit } from './StederIUdsnittet';

const INGEN: GeoPoint[] = [];
const INGEN_LINJER: LinjeEntry[] = [];
const ALLE_LAG: KortLag[] = [...KORT_LAG];
const OEVRIGE = 'oevrige';
const MAKS_SPOR = 30;
const tekstknap: CSSProperties = { font: 'inherit', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: '6px 0', cursor: 'pointer', textDecoration: 'underline' };

/** Alt, læseren kan vælge. Tilbage genskaber det samlet. */
type Valg = {
  slugs: readonly string[]; person: { id: string; kreds: Kortkreds } | null; linje: string | null;
  lag: KortLag[]; periode: Periode | null; visUdenAar: boolean; alleSlags: boolean; landsdel: string | null;
};
const START: Valg = { slugs: [], person: null, linje: null, lag: ALLE_LAG, periode: null, visUdenAar: true, alleSlags: false, landsdel: null };

const udsnitAf = (steder: readonly KortStedSamlet[]): Udsnit | null => {
  const b = boundsOf(steder.flatMap((s) => s.punkter));
  return b && [b.minLon, b.minLat, b.maxLon, b.maxLat];
};

export function FaelleskortView({ model, slaegter, estates, estatesFejl, meId, geoLoading: henter, geoFejl, onProevGeoIgen, onPickPerson, onPickEstate }: {
  model: Model | null; slaegter: readonly Slaegt[]; estates: readonly EstateItem[] | null; estatesFejl: boolean; meId: string | null;
  geoLoading: boolean; geoFejl: boolean; onProevGeoIgen: () => void; onPickPerson: (id: string) => void; onPickEstate: (id: string) => void;
}) {
  const smal = useSmalSkaerm();
  const [valg, setValg] = useState<Valg>(START);
  const [spor, setSpor] = useState<{ valg: Valg; udsnit: Udsnit | null }[]>([]);
  const [udsnit, setUdsnit] = useState<{ bbox: Udsnit; zoom: number } | null>(null);
  const [flyt, setFlyt] = useState<{ bbox: Udsnit; minZoom?: number; sted?: string } | null>(null);
  const [aaben, setAaben] = useState<FilterNavn | null>(null);
  const { slugs, linje, lag, periode, visUdenAar, alleSlags, landsdel } = valg;
  const person = valg.person && model?.byId[valg.person.id] ? valg.person : null; // kan være væk efter et skift af login

  const gem = () => setSpor((s) => [...s.slice(1 - MAKS_SPOR), { valg, udsnit: udsnit?.bbox ?? null }]);
  const vaelg = (nyt: Partial<Valg>) => { gem(); setValg({ ...valg, ...nyt }); };
  const visSlaegter = (nye: string[]) => vaelg({ slugs: nye, person: null, linje: null, landsdel: null });
  const visPerson = (id: string, kreds: Kortkreds) => vaelg({ person: { id, kreds }, slugs: [], linje: null, landsdel: null });
  const tilbage = () => {
    const sidste = spor[spor.length - 1];
    setSpor(spor.slice(0, -1));
    setValg(sidste.valg);
    setAaben(null);
    if (sidste.udsnit) setFlyt({ bbox: sidste.udsnit });
  };

  const geoKlar = !!model?.geo && model.geo !== EMPTY_GEO;
  const venter = henter || (!geoFejl && !geoKlar) || (!estates && !estatesFejl);
  const kreds = useMemo(() => (model && person ? kortkreds(model, person.id, person.kreds) : null), [model, person]);
  const grund = useMemo(() => {
    if (!model?.geo || venter) return INGEN;
    return (kreds ? kredsensGeo(model.geo, kreds, estates ?? [], model) : valgteSlaegtersGeo(model.geo, model, estates ?? [], slugs, slaegter)).points;
  }, [model, venter, kreds, estates, slugs, slaegter]);
  // Linjer kan vælges i netop én slægt.
  const linjeslaegt = person ? null : slugs.length === 1 ? slaegter.find((s) => s.slug === slugs[0]) : slaegter.length === 1 ? slaegter[0] : null;
  const linjer = useMemo(() => {
    const alle = synligeLinjer(model?.lineage?.list ?? []);
    return !linjeslaegt ? INGEN_LINJER : slaegter.length === 1 ? alle : linjerPrSlaegt([linjeslaegt], alle)[0]?.linjer ?? INGEN_LINJER;
  }, [linjeslaegt, model, slaegter.length]);
  const punkter = useMemo(() => (linje ? filterByLineage(grund, kanoniskeLinjerPrPerson(model?.lineage), linje, { includeNonPerson: true }) : grund), [grund, linje, model]);
  const samling = useMemo(() => samlKortSteder(punkter, { lag, periode, visUdenAar, medBegivenheder: true }), [punkter, lag, periode, visUdenAar]);
  const steder = useMemo(() => [...samling.steder, ...samling.graa], [samling]);
  const spaend = useMemo(() => grund.flatMap((p) => p.aar), [grund]);

  // Alle slægter begynder roligt: tal pr. landsdel, så godserne, og alt tæt på. Har læseren valgt lag, er det dem, overblikket viser.
  const roligt = !person && slugs.length === 0 && !linje;
  const godser = useMemo(() => steder.filter((s) => s.lag.includes('gods')), [steder]);
  const kunGodser = roligt && !alleSlags && landsdel !== OEVRIGE && lag.length === KORT_LAG.length && godser.length > 0 && godser.length < steder.length;
  const paaAfstand = kunGodser ? godser : steder;
  const fordelt = useMemo(() => stederPrLandsdel(paaAfstand), [paaAfstand]);
  // »Andre steder« har intet tal på kortet og kan ligge langt fra hinanden: så tegnes stederne selv på alle afstande.
  const overblik = useMemo<KortOverblik | null>(() => (roligt && landsdel !== OEVRIGE ? {
    kunGodser, landsdele: fordelt.landsdele.map(({ landsdel: { id, navn, lat, lon }, steder: s }) => ({ id, navn, lat, lon, antal: s.length })),
  } : null), [roligt, landsdel, kunGodser, fordelt]);
  const taetPaa = !!udsnit && kortAfstand(udsnit.zoom) === 'alt';
  const viserKunGodser = kunGodser && !taetPaa;
  const listen = viserKunGodser ? godser : steder;
  const landsdele = useMemo(() => {
    const { landsdele: l, oevrige } = stederPrLandsdel(listen);
    return [...l.map(({ landsdel: { id, navn, udland }, steder: s }) => ({ id, navn, udland: !!udland, steder: s })),
      ...(oevrige.length ? [{ id: OEVRIGE, navn: 'Andre steder', udland: true, steder: oevrige }] : [])];
  }, [listen]);
  const valgtLandsdel = landsdele.find((l) => l.id === landsdel);
  const visLandsdel = (id: string) => {
    const l = landsdele.find((x) => x.id === id);
    const bbox = l && udsnitAf(l.steder);
    if (!bbox) return;
    vaelg({ landsdel: id });
    setFlyt({ bbox, minZoom: id === OEVRIGE ? undefined : LANDSDEL_MAX_ZOOM + 0.1 });
  };
  const visDanmark = () => {
    vaelg({ landsdel: null });
    const bbox = udsnitAf(landsdele.filter((l) => l.id !== OEVRIGE).flatMap((l) => l.steder));
    if (bbox) setFlyt({ bbox });
  };
  const visSted = (s: KortStedSamlet) => {
    gem();
    setAaben(null);
    setFlyt({ bbox: [s.lon - 0.03, s.lat - 0.02, s.lon + 0.03, s.lat + 0.02], sted: s.noegle });
  };

  const vaabenvalg = useMemo(() => {
    if (!model || !(kreds ? person?.kreds !== 'egne' : slugs.length > 0)) return null;
    const { slugs: viste, prSted } = kortetsVaaben(steder.map((s) => s.originaler), model, slaegter, estates ?? [], kreds ? { kreds } : { slugs });
    return { viste, stedSlaegter: new Map(steder.map((s, i) => [s.noegle, prSted[i]])) };
  }, [model, kreds, person, slugs, steder, slaegter, estates]);
  const vaaben = useVaabenMaerker(vaabenvalg?.viste, slaegter);

  // Forbindelsen til et sted regnes fra kortets person, ellers fra læseren selv.
  const fra = person?.id ?? (meId && model?.byId[meId] ? meId : null);
  const fraKreds = useMemo(() => (model && fra ? anekreds(model, fra) : null), [model, fra]);
  const slaegterAf = useMemo(() => (model ? punktSlaegter(model, slaegter, estates ?? []) : () => []), [model, slaegter, estates]);

  const navnAf = (id: string) => model?.byId?.[id]?.name ?? null;
  const valgteNavne = slugs.map((slug) => slaegter.find((s) => s.slug === slug)?.navn ?? slug);
  const personNavn = person && (person.id === meId ? 'Dine' : navnAf(person.id));
  const viserTekst = person ? (person.id === meId ? { egne: 'Dine steder', aner: 'Dine aner', familier: 'Dine aner med familier' }[person.kreds]
    : `${personNavn}${{ egne: '', aner: ': aner', familier: ': aner med familier' }[person.kreds]}`)
    : valgteNavne.length ? valgteNavne.join(', ') : 'Alle slægter';
  const ilandsdel = valgtLandsdel?.steder ?? listen;
  const hvad = viserKunGodser ? (ilandsdel.length === 1 ? 'gods' : 'godser') : ilandsdel.length === 1 ? 'sted' : 'steder';
  const tomTekst = steder.length ? undefined : lag.length < KORT_LAG.length ? 'Ingen steder med de valgte lag.' : `Ingen steder kortlagt${periode ? ' i den valgte periode' : ''}.`;
  const landsdelsknap = (l: (typeof landsdele)[number]) => (
    <button key={l.id} type="button" aria-pressed={l.id === landsdel} onClick={() => visLandsdel(l.id)}
      style={{ ...tekstknap, textDecoration: l.id === landsdel ? 'none' : 'underline', color: l.id === landsdel ? T.ink : T.bordeaux }}>{l.navn} ({l.steder.length})</button>
  );
  const raekke: CSSProperties = { display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', columnGap: 14 };
  const hjemlige = landsdele.filter((l) => !l.udland);
  const udland = landsdele.filter((l) => l.udland);
  return (
    <div style={{ padding: '30px clamp(16px, 4vw, 40px) 0' }}>
      <ViewHeader title="Kort" slaegt={null} />
      <div style={{ fontSize: 14, color: T.inkMuted, margin: '4px 0 8px' }}>
        {spor.length > 0 && <><button type="button" onClick={tilbage} style={{ ...tekstknap, textDecoration: 'none' }}>‹ Tilbage</button>{' · '}</>}
        {venter ? 'Indlæser kortlagte steder…' : geoFejl ? <KortFejl tekst={grund.length ? 'Nogle steder kunne ikke hentes.' : undefined} onProevIgen={onProevGeoIgen} /> : (
          <>
            {valgtLandsdel ? `${valgtLandsdel.navn} · ` : ''}{viserTekst} · {periode ? `${periode.fra}–${periode.til} · ` : ''}{ilandsdel.length} {hvad}
            {valgtLandsdel && <>{' · '}<button type="button" onClick={visDanmark} style={tekstknap}>Vis hele Danmark</button></>}
            {viserKunGodser && <>. Kun godser vises på afstand.{' '}<button type="button" onClick={() => vaelg({ alleSlags: true })} style={tekstknap}>Vis alle slags steder</button></>}
          </>
        )}
      </div>
      {estatesFejl && <div style={{ fontSize: 14, color: T.inkMuted, marginBottom: 8 }}>Besiddelserne kunne ikke hentes, så de mangler på kortet.</div>}
      <div style={{ height: smal ? 'max(min(300px, 100vh - 165px), 66vh - 130px)' : 'max(min(300px, 100vh - 165px), 100vh - 320px)' }}>
        {geoFejl && !grund.length ? null : venter || !model ? <MapFallback height="100%" /> : (
          <Suspense fallback={<MapFallback height="100%" />}>
            <GeoMap
              faelles points={punkter} lag={lag} periode={periode} visUdenAar={visUdenAar} fuldSkaerm hjemomraadet
              tilpasMaxZoom={roligt ? LANDSDEL_MAX_ZOOM - 0.1 : undefined}
              pynt={{}} personNavn={navnAf} onVaelgPerson={onPickPerson} onVaelgGods={onPickEstate}
              overblik={overblik} onLandsdel={visLandsdel} vaaben={vaaben} stedSlaegter={vaabenvalg?.stedSlaegter} udsnit={flyt}
              onUdsnit={(bbox, zoom) => setUdsnit({ bbox, zoom })} tomTekst={tomTekst}
              stedTop={(s) => (
                <StedFortaelling sted={s} model={model} slaegter={slaegter} valgte={person ? [] : slugs} slaegterAf={slaegterAf} fra={fra} kreds={fraKreds} erMig={fra === meId} onPerson={onPickPerson} />
              )}
              filtre={
                <KortFiltre
                  aaben={aaben} onAaben={setAaben}
                  viser={{ tekst: viserTekst, aktiv: !roligt, onFjern: person || slugs.length ? () => visSlaegter([]) : undefined, panel: (
                    <KortViser model={model} slaegter={slaegter} steder={steder} valgte={slugs} person={person} mig={meId && model.byId[meId] ? meId : null}
                      onSlaegter={visSlaegter} onPerson={visPerson} onSted={visSted} />
                  ) }}
                  linjer={linjer} linje={linje} onLinje={(l) => vaelg({ linje: l })}
                  spaend={spaend} periode={periode} onPeriode={(p) => setValg((v) => ({ ...v, periode: p }))}
                  udenAar={samling.udenAar} visUdenAar={visUdenAar} onVisUdenAar={(v) => setValg((x) => ({ ...x, visUdenAar: v }))}
                  lag={lag} lagtal={samling.lagtal} onLag={(l) => setValg((v) => ({ ...v, lag: l }))}
                />
              }
              filtreAabne={aaben !== null} onLukFiltre={() => setAaben(null)}
            />
          </Suspense>
        )}
      </div>
      {!venter && steder.length > 0 && (
        <>
          <nav aria-label="Landsdele" style={{ fontSize: 14, color: T.inkMuted, padding: '8px 0 16px' }}>
            {hjemlige.length > 0 && <div style={raekke}>{hjemlige.map(landsdelsknap)}</div>}
            {udland.length > 0 && <div style={raekke}><span>Uden for Danmark:</span>{udland.map(landsdelsknap)}</div>}
          </nav>
          <StederIUdsnittet steder={ilandsdel} udsnit={valgtLandsdel ? null : udsnit?.bbox ?? null} personNavn={navnAf} onPickPerson={onPickPerson} onPickEstate={onPickEstate} />
        </>
      )}
    </div>
  );
}
