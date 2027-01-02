// ---- Det fælles kort (/kort): alle slægter, valgte slægter eller en persons aner ----
// Spor B i spec 2026-12-29-web-og-kort-flere-slaegter. Reglerne bor i @daa/core og er de samme som i appen.
import { Suspense, useEffect, useMemo, useRef, useState } from 'react';
import {
  anekreds, boundsOf, EMPTY_GEO, filterByLineage, KORT_LAG, kortAfstand, kortetsVaaben, kortkreds, kortStedTalTekst, kredsensGeo, LANDSDEL_MAX_ZOOM, linjerPrSlaegt, punktSlaegter, samlKortSteder, stederPrLandsdel, valgteSlaegtersGeo,
  type Kortkreds, type KortLag, type KortStedSamlet, type Periode,
} from '@daa/core';
import { kanoniskeLinjerPrPerson, synligeLinjer } from '../data/lineage';
import { kortSti, laesKortAdresse } from '../data/kortAdresse';
import { useErForfar } from '../data/migRolle';
import type { Slaegt } from '../data/nav';
import type { EstateItem } from '../data/public';
import type { GeoPoint, LinjeEntry, Model } from '../data/types';
import { useVaabenMaerker } from '../data/useSlaegtsVaaben';
import { navigate, useVedNavigation } from '../router';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { KortFejl } from './KortFejl';
import { KortFiltre, type FilterNavn } from './KortFiltre';
import { antalOplysninger, BedstBelyste, HerMoedes, INaerheden, PanelListe, PersonerPaaKortet, SlaegterPaaKortet, stedTekst } from './KortPanelLister';
import { KORT_SMAL, kortBund, KortSide } from './KortSide';
import { KortStedBoks } from './KortStedBoks';
import { KortViser } from './KortViser';
import type { KortOverblik, LoeftetSted } from './kortOverblik';
import { GeoMap, MapFallback } from './lazyMaps';
import { harAarstal, PeriodeVaelger } from './PeriodeVaelger';
import { StedFortaelling } from './StedFortaelling';
import { StederIUdsnittet, type Udsnit } from './StederIUdsnittet';

const INGEN: GeoPoint[] = [];
const INGEN_STEDER: KortStedSamlet[] = [];
const INGEN_ESTATES: EstateItem[] = [];
const INGEN_LINJER: LinjeEntry[] = [];
const ALLE_LAG: KortLag[] = [...KORT_LAG];
const OEVRIGE = 'oevrige';
const SKRIV_MS = 400; // så tit må et træk i tidslinjen skrive i historikken; Safari afviser over 100 på et halvt minut
const TELEFONSTART: Udsnit = [8, 54.5, 12.8, 57.8]; // uden Bornholm, så landsdelenes tal ikke dækker hinanden
const KREDSE: [Kortkreds, string][] = [['egne', 'Egne steder'], ['aner', 'Aner'], ['familier', 'Med familier']];

/** Alt, læseren kan vælge. Tilbage genskaber det samlet. */
type Valg = {
  slugs: readonly string[]; person: { id: string; kreds: Kortkreds } | null; linje: string | null;
  lag: KortLag[]; periode: Periode | null; visUdenAar: boolean; alleSlags: boolean; landsdel: string | null;
  sted: string | null; // nøglen på det sted, panelet fortæller om
};
const START: Valg = { slugs: [], person: null, linje: null, lag: ALLE_LAG, periode: null, visUdenAar: true, alleSlags: false, landsdel: null, sted: null };

/** Historikindgangens eget: hele valget, det viste udsnit og antal valg før dette. Det følger aldrig med i et link. */
type Indgang = { kort?: Valg; kortUdsnit?: Udsnit; kortSpor?: number; navIndeks?: number } | null;
const indgang = () => window.history.state as Indgang;
const huskUdsnit = (kortUdsnit: Udsnit) => window.history.replaceState({ ...window.history.state, kortUdsnit }, '');
// Uændrede dele beholder deres reference, ellers ville kortet tilpasse sig igen ved hvert valg.
const laesValg = (gammelt: Valg = START): Valg => {
  const nyt = { ...START, ...(indgang()?.kort ?? laesKortAdresse(window.location.search)) };
  return Object.fromEntries(Object.entries(nyt).map(([k, v]) => {
    const g = gammelt[k as keyof Valg];
    return [k, JSON.stringify(g) === JSON.stringify(v) ? g : v];
  })) as Valg;
};

const udsnitAf = (steder: readonly KortStedSamlet[]): Udsnit | null => {
  const b = boundsOf(steder.flatMap((s) => s.punkter));
  return b && [b.minLon, b.minLat, b.maxLon, b.maxLat];
};

export function FaelleskortView({ model, slaegter, estates, estatesFejl, meId, geoLoading: henter, geoFejl, onProevGeoIgen, onPickPerson, onPickEstate }: {
  model: Model | null; slaegter: readonly Slaegt[]; estates: readonly EstateItem[] | null; estatesFejl: boolean; meId: string | null;
  geoLoading: boolean; geoFejl: boolean; onProevGeoIgen: () => void; onPickPerson: (id: string) => void; onPickEstate: (id: string) => void;
}) {
  const smal = useSmalSkaerm(KORT_SMAL);
  const erForfar = useErForfar();
  const [valg, setValg] = useState<Valg>(laesValg);
  const [udsnit, setUdsnit] = useState<{ bbox: Udsnit; zoom: number } | null>(null);
  const [flyt, setFlyt] = useState<{ bbox: Udsnit; minZoom?: number; genskab?: boolean } | null>(null);
  const [aaben, setAaben] = useState<FilterNavn | null>(null);
  const { linje, lag, periode, visUdenAar, alleSlags, landsdel } = valg;
  const slugs = useMemo(() => valg.slugs.filter((slug) => slaegter.some((s) => s.slug === slug)), [valg.slugs, slaegter]); // et link kan nævne en ukendt slægt
  const person = useMemo(() => {
    const id = valg.person && (model?.canonicalIdById?.[valg.person.id] ?? valg.person.id);
    return id && model?.byId[id] ? { id, kreds: valg.person!.kreds } : null; // kan være væk efter et skift af login
  }, [valg.person, model]);

  // Hvert valg er en indgang i browserens historik; små ændringer retter den aktuelle.
  const hjemsted = useRef(window.location.pathname);
  const venterPaaSkriv = useRef<ReturnType<typeof setTimeout>>(undefined);
  const hjem = useRef(indgang()?.kortUdsnit ?? null); // kommer læseren tilbage til siden, vises det udsnit, de forlod
  const skrevet = useRef(0);
  const vist = useRef(indgang()?.navIndeks);
  const ret = (v: Valg) => {
    clearTimeout(venterPaaSkriv.current);
    skrevet.current = Date.now();
    navigate(kortSti(v, meId), { replace: true, state: { ...window.history.state, kort: v } });
  };
  const vaelg = (nyt: Partial<Valg>) => {
    const v = { ...valg, slugs, person, sted: null, ...nyt };
    ret(valg); // en justering, der venter
    navigate(kortSti(v, meId), { state: { kort: v, kortSpor: (indgang()?.kortSpor ?? 0) + 1 } });
    if (udsnit) huskUdsnit(udsnit.bbox); // et valg, der ikke flytter kortet, skal også kunne genskabes
  };
  const juster = (nyt: Partial<Valg>) => {
    const v = { ...valg, ...nyt };
    setValg(v);
    clearTimeout(venterPaaSkriv.current);
    // Den første skrives straks: et årstal gælder, når feltet forlades, og det kan være med et klik væk fra siden.
    const vent = skrevet.current + SKRIV_MS - Date.now();
    if (vent <= 0) ret(v);
    else venterPaaSkriv.current = setTimeout(() => ret(v), vent);
  };
  useVedNavigation(() => {
    clearTimeout(venterPaaSkriv.current);
    if (window.location.pathname !== hjemsted.current) return;
    setValg(laesValg);
    const nu = indgang();
    if (nu?.navIndeks === vist.current) return;
    vist.current = nu?.navIndeks;
    if (!nu?.kortUdsnit) return;
    setAaben(null);
    setFlyt({ bbox: nu.kortUdsnit, genskab: true });
  });
  useEffect(() => () => clearTimeout(venterPaaSkriv.current), []);
  const husk = (bbox: Udsnit, zoom: number) => {
    setUdsnit({ bbox, zoom });
    if (window.location.pathname !== hjemsted.current || (hjem.current && venter)) return;
    if (hjem.current) { setFlyt({ bbox: hjem.current, genskab: true }); hjem.current = null; }
    else huskUdsnit(bbox);
  };
  // »Dine aner« står aldrig i adressen, heller ikke når linket kom udefra, eller »Det er mig« blev valgt bagefter.
  useEffect(() => {
    if (person && person.id === meId && new URLSearchParams(window.location.search).has('person')) ret({ ...valg, person });
  });
  const visSlaegter = (nye: string[]) => vaelg({ slugs: nye, person: null, linje: null, landsdel: null });
  const visPerson = (id: string, kreds: Kortkreds) => vaelg({ person: { id, kreds }, slugs: [], linje: null, landsdel: null });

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
  // Uden steder tilpasser kortet sig ikke og melder intet, så det gemte udsnit sættes her.
  useEffect(() => {
    if (venter || steder.length || !hjem.current) return;
    setFlyt({ bbox: hjem.current, genskab: true });
    hjem.current = null;
  }, [venter, steder]);
  const spaend = useMemo(() => grund.flatMap((p) => p.aar), [grund]);

  // Alle slægter begynder roligt: tal pr. landsdel, så godserne, og alt tæt på. Har læseren valgt lag, er det dem, overblikket viser.
  const roligt = !person && slugs.length === 0 && !linje;
  const godser = useMemo(() => steder.filter((s) => s.lag.includes('gods')), [steder]);
  const kunGodser = roligt && !alleSlags && landsdel !== OEVRIGE && lag.length === KORT_LAG.length && godser.length > 0 && godser.length < steder.length;
  const paaAfstand = kunGodser ? godser : steder;
  const fordelt = useMemo(() => stederPrLandsdel(paaAfstand), [paaAfstand]);
  // »Andre steder« har intet tal på kortet og kan ligge langt fra hinanden: så tegnes stederne selv på alle afstande.
  const overblik = useMemo<KortOverblik | null>(() => {
    if (!roligt || landsdel === OEVRIGE) return null;
    const her = fordelt.landsdele.find((l) => l.landsdel.id === landsdel);
    return { kunGodser, valgt: her?.landsdel.id ?? null, steder: her ? new Set(her.steder.map((s) => s.noegle)) : null,
      landsdele: fordelt.landsdele.map(({ landsdel: { id, navn, udland, lat, lon }, steder: s }) => ({ id, navn, udland: !!udland, lat, lon, antal: s.length })) };
  }, [roligt, landsdel, kunGodser, fordelt]);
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
  // Søgningen finder også steder uden for valget; så begynder kortet forfra med alle slægter, så stedet er der.
  const soegesteder = useMemo(() => (aaben === 'viser' && model?.geo ? samlKortSteder(valgteSlaegtersGeo(model.geo, model, estates ?? [], [], slaegter).points, { lag: [...KORT_LAG], periode: null, visUdenAar: true, medBegivenheder: true }) : null), [aaben, model, estates, slaegter]);
  const visSted = (s: KortStedSamlet, flytKortet = false) => {
    vaelg(steder.some((x) => x.noegle === s.noegle) ? { sted: s.noegle } : { ...START, alleSlags: true, sted: s.noegle });
    setAaben(null);
    if (flytKortet) setFlyt({ bbox: [s.lon - 0.03, s.lat - 0.02, s.lon + 0.03, s.lat + 0.02] });
  };
  const sted = (valg.sted && steder.find((s) => s.noegle === valg.sted)) || null;

  const vaabenvalg = useMemo(() => {
    if (!model || !(kreds ? person?.kreds !== 'egne' : slugs.length > 0)) return null;
    const { slugs: viste, prSted } = kortetsVaaben(steder.map((s) => s.originaler), model, slaegter, estates ?? [], kreds ? { kreds } : { slugs });
    return { viste, stedSlaegter: new Map(steder.map((s, i) => [s.noegle, prSted[i]])) };
  }, [model, kreds, person, slugs, steder, slaegter, estates]);
  const vaaben = useVaabenMaerker(vaabenvalg?.viste, slaegter);

  // Flest oplysninger først, også i panelets lister.
  const ejertal = useMemo(() => new Map((estates ?? INGEN_ESTATES).map((e) => [e.id, e.ejerIds?.length ?? 0])), [estates]);
  const ilandsdel = valgtLandsdel?.steder ?? listen;
  const efterVaegt = useMemo(() => ilandsdel.map((s) => ({ s, n: antalOplysninger(s, ejertal) })).sort((a, b) => b.n - a.n).map((x) => x.s), [ilandsdel, ejertal]);
  const moeder = useMemo(() => (slugs.length > 1 && vaabenvalg ? efterVaegt.filter((s) => (vaabenvalg.stedSlaegter.get(s.noegle)?.length ?? 0) > 1).slice(0, smal ? 6 : 10) : INGEN_STEDER), [slugs, vaabenvalg, efterVaegt, smal]);
  // Med navn på kortet: dér, hvor de valgte slægter mødes, og i en valgt landsdel de bedst belyste godser.
  const loeftede = useMemo<LoeftetSted[]>(() => {
    const tydelige = new Set(samling.steder); // ikke de dæmpede uden for perioden
    const valgte = moeder.length ? moeder.filter((s) => tydelige.has(s)) : overblik?.valgt ? efterVaegt.filter((s) => s.lag.includes('gods') && tydelige.has(s)).slice(0, smal ? 2 : 4) : INGEN_STEDER;
    return valgte.map((s) => ({ noegle: s.noegle, navn: s.navn, lat: s.lat, lon: s.lon, omtrentlig: s.omtrentlig === 'alle', vaaben: moeder.length ? vaaben.filter((v) => vaabenvalg!.stedSlaegter.get(s.noegle)!.includes(v.slug)) : [] }));
  }, [moeder, overblik, efterVaegt, samling, smal, vaaben, vaabenvalg]);

  // Forbindelsen til et sted regnes fra kortets person, ellers fra læseren selv.
  const fra = person?.id ?? (meId && model?.byId[meId] ? meId : null);
  const fraKreds = useMemo(() => (model && fra ? anekreds(model, fra) : null), [model, fra]);
  const slaegterAf = useMemo(() => (model ? punktSlaegter(model, slaegter, estates ?? []) : () => []), [model, slaegter, estates]);

  const navnAf = (id: string) => model?.byId?.[id]?.name ?? null;
  const valgteNavne = slugs.map((slug) => slaegter.find((s) => s.slug === slug)?.navn ?? slug);
  const personNavn = person && (person.id === meId ? 'Dine' : navnAf(person.id));
  const viserTekst = person ? (person.id === meId ? `${erForfar ? 'Din forfars' : 'Dine'} ${{ egne: 'steder', aner: 'aner', familier: 'aner med familier' }[person.kreds]}`
    : `${personNavn}${{ egne: '', aner: ': aner', familier: ': aner med familier' }[person.kreds]}`)
    : valgteNavne.length ? valgteNavne.join(', ').replace(/, ([^,]*)$/, ' og $1') : 'Alle slægter';
  const hvad = viserKunGodser ? (ilandsdel.length === 1 ? 'gods' : 'godser') : ilandsdel.length === 1 ? 'sted' : 'steder';
  const tomTekst = steder.length ? undefined : lag.length < KORT_LAG.length ? 'Ingen steder med de valgte lag.' : `Ingen steder kortlagt${periode ? ' i den valgte periode' : ''}.`;
  const aendret = !roligt || lag.length < KORT_LAG.length || !!periode || !visUdenAar || alleSlags || !!landsdel;
  const landsdelsraekker = (l: typeof landsdele) => l.map(({ id, navn, steder: s }) => ({ id, navn, tekst: stedTekst(s.length, viserKunGodser), valgt: id === landsdel, onTryk: () => visLandsdel(id) }));
  const harPeriode = harAarstal(spaend);
  const periodevaelger = harPeriode && (!smal || aaben === 'periode') ? <PeriodeVaelger spaend={spaend} periode={periode} onPeriode={(p) => juster({ periode: p })} /> : null;
  const noget = !venter && !!model;
  return (
    <KortSide
      navn="Kort" smal={smal} aabn={sted}
      titel={sted?.navn ?? valgtLandsdel?.navn ?? viserTekst}
      tekst={venter ? 'Indlæser kortlagte steder…' : sted ? [kortStedTalTekst(sted.antalPr), sted.omtrentlig === 'alle' && 'Omtrentlig placering'].filter(Boolean).join(' · ') : `${valgtLandsdel && !roligt ? `${viserTekst} · ` : ''}${periode ? `${periode.fra}–${periode.til} · ` : ''}${ilandsdel.length} ${hvad}`}
      kort={geoFejl && !grund.length ? null : !noget ? <MapFallback height="100%" /> : (
        <Suspense fallback={<MapFallback height="100%" />}>
          <GeoMap
            faelles points={punkter} lag={lag} periode={periode} visUdenAar={visUdenAar} hjemomraadet
            tilpasMaxZoom={roligt ? LANDSDEL_MAX_ZOOM - 0.1 : undefined}
            start={smal && roligt ? TELEFONSTART : null} personNavn={navnAf} onVaelgPerson={onPickPerson} onVaelgGods={onPickEstate}
            overblik={overblik} loeftede={loeftede} onLandsdel={visLandsdel} vaaben={vaaben} stedSlaegter={vaabenvalg?.stedSlaegter} udsnit={flyt}
            onUdsnit={husk} tomTekst={tomTekst}
            hele={{ bund: periodevaelger, bundHoejde: kortBund(smal, harPeriode), valgt: sted, onSted: (s) => visSted(s) }}
            filtre={
              <KortFiltre
                aaben={aaben} onAaben={setAaben} onTilbage={indgang()?.kortSpor ? () => window.history.back() : undefined} onNulstil={aendret ? () => vaelg(START) : undefined}
                viser={{ tekst: viserTekst, aktiv: !roligt, panel: (
                  <KortViser model={model} slaegter={slaegter} steder={soegesteder ? [...soegesteder.steder, ...soegesteder.graa] : []} valgte={slugs} person={person} mig={meId && model.byId[meId] ? meId : null}
                    onSlaegter={(nye) => { visSlaegter(nye); if (!nye.length) setAaben(null); }} onPerson={(id, k) => { visPerson(id, k); setAaben(null); }} onSted={(s) => visSted(s, true)} />
                ) }}
                linjer={linjer} linje={linje} onLinje={(l) => vaelg({ linje: l })}
                periodepille={smal && harPeriode} periode={periode}
                udenAar={samling.udenAar} visUdenAar={visUdenAar} onVisUdenAar={(v) => juster({ visUdenAar: v })}
                lag={lag} lagtal={samling.lagtal} onLag={(l) => juster({ lag: l })} kunGodser={viserKunGodser}
                besked={viserKunGodser && <>Kun godser vises her. <button type="button" className="ks-link" onClick={() => vaelg({ alleSlags: true })}>Vis også begivenheder</button></>}
              />
            }
            filtreAabne={aaben !== null} onLukFiltre={() => setAaben(null)}
          />
        </Suspense>
      )}
    >
      {geoFejl && <KortFejl tekst={grund.length ? 'Nogle steder kunne ikke hentes.' : undefined} onProevIgen={onProevGeoIgen} />}
      {estatesFejl && <p>Besiddelserne kunne ikke hentes, så de mangler på kortet.</p>}
      {noget && sted && (
        <KortStedBoks key={sted.noegle} iPanel sted={sted} personNavn={navnAf} onVaelgPerson={onPickPerson} onVaelgGods={onPickEstate} onLuk={() => juster({ sted: null })}
          top={<StedFortaelling sted={sted} model={model} slaegter={slaegter} valgte={person ? [] : slugs} slaegterAf={slaegterAf} fra={fra} kreds={fraKreds} erMig={!erForfar && fra === meId} onPerson={onPickPerson} />} />
      )}
      {noget && sted && (
        <>
          {slaegter.length > 1 && <SlaegterPaaKortet titel="Slægter knyttet til stedet" steder={[sted]} slaegter={slaegter} slaegterAf={slaegterAf} valgte={[]} kunGodser={false} onSlaegt={(slug) => visSlaegter([slug])} />}
          <INaerheden sted={sted} steder={steder} onSted={(s) => visSted(s)} />
        </>
      )}
      {noget && !sted && (
        <>
          {valgtLandsdel && <button type="button" className="ks-link" onClick={visDanmark}>Vis hele Danmark</button>}
          {person && (
            <div className="ks-tre" role="group" aria-label="Hvis steder">
              {KREDSE.map(([k, tekst]) => <button key={k} type="button" aria-pressed={person.kreds === k} onClick={() => visPerson(person.id, k)}>{tekst}</button>)}
            </div>
          )}
          {slugs.length > 1 && vaabenvalg && <HerMoedes steder={moeder} slaegterAf={slaegterAf} stedSlaegter={vaabenvalg.stedSlaegter} slaegter={slaegter} onSted={(s) => visSted(s)} />}
          {kreds ? person?.kreds !== 'egne' && <PersonerPaaKortet steder={ilandsdel} model={model} kreds={kreds} aner={fraKreds} estates={estates ?? INGEN_ESTATES} erMig={!erForfar && person?.id === meId} onPerson={onPickPerson} />
            : slaegter.length > 1 && <SlaegterPaaKortet steder={ilandsdel} slaegter={slaegter} slaegterAf={slaegterAf} valgte={slugs} kunGodser={viserKunGodser} onSlaegt={(slug) => visSlaegter([slug])} />}
          {person?.kreds !== 'egne' && <BedstBelyste steder={efterVaegt} ejere={ejertal} onSted={(s) => visSted(s)} />}
          {!valgtLandsdel && <PanelListe titel="Landsdele" raekker={landsdelsraekker(landsdele.filter((l) => !l.udland))} />}
          {!valgtLandsdel && <PanelListe titel="Uden for Danmark" raekker={landsdelsraekker(landsdele.filter((l) => l.udland))} />}
          <StederIUdsnittet steder={ilandsdel} udsnit={valgtLandsdel ? null : udsnit?.bbox ?? null} personNavn={navnAf} onPickPerson={onPickPerson} onPickEstate={onPickEstate} />
        </>
      )}
    </KortSide>
  );
}
