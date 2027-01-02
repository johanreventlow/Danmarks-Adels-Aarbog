// ---- Besiddelser (gods, gård, len, stamhus …; hed »Godser« før fase 7a) ----
// Listen over slægtens besiddelser og den enkelte besiddelses side med ejerrækken (fase 7b, tegningen »Gods · Clausholm«).
import { Suspense, useEffect, useMemo, useState, type CSSProperties } from 'react';
import { T } from '../theme';
import { Link } from '../Link';
import { personPath, estatePath, slaegtPath } from '../data/nav';
import { withUrl } from '../data/media';
import type { EstateInfo, EstateItem, HoererUnder } from '../data/public';
import type { Ejerraekke, EjerRaekke } from '../data/ejerraekke';
import type { Geo } from '../data/types';
import { compareDanish, EMPTY_GEO, estatePoints, periodeVisning, estateArtEtiket, MAJORAT_SLAGS, type EstateSlags } from '@daa/core';
import { NarrativRenderer } from './NarrativRenderer';
import { Lightbox } from './Lightbox';
import { ViewHeader, MediaThumb } from './primitives';
import { GeoMap, ExpandableMiniMap, MapFallback } from './lazyMaps';
import { KortFejl } from './KortFejl';
import { Tilstand, tilstandSekundaer } from './Tilstand';
import { useSmalSkaerm } from '../useSmalSkaerm';

export type EjereTilstand = { status: 'henter' } | { status: 'fejl' } | { status: 'ok'; raekke: Ejerraekke };

const etiket: CSSProperties = { margin: 0, fontFamily: T.mono, fontSize: 11, lineHeight: '14px', fontWeight: 500, letterSpacing: '0.16em', textTransform: 'uppercase' };

export function EstatesView({ estates, hoererUnder = [], estatesFejl, onRetryEstates, estateId, estate, info, ejere, onRetryEjere, slaegt, geo, geoLoading, geoFejl = false, onBehovGeo, onProevGeoIgen, onOpen, onPickOwner, besiddelserHref, onBesiddelser, slaegtensKortHref, onSlaegtensKort }: {
  estates: EstateItem[] | null; hoererUnder?: HoererUnder[]; estatesFejl: boolean; onRetryEstates: () => void;
  estateId: string | null; estate: EstateItem | null; info: EstateInfo | null;
  ejere: EjereTilstand; onRetryEjere: () => void;
  slaegt: { slug: string; navn: string } | null; // null: besiddelsen hører ikke under nogen slægt
  geo?: Geo; geoLoading: boolean; onOpen: (id: string) => void; onPickOwner: (id: string) => void;
  geoFejl?: boolean; onProevGeoIgen?: () => void;
  onBehovGeo?: () => void; // listen bruger ikke stederne; de hentes, når »Kort« vælges
  besiddelserHref: string; onBesiddelser: () => void;
  // Indgang til oversigtskortet (personernes steder og besiddelserne).
  slaegtensKortHref?: string; onSlaegtensKort?: () => void;
}) {
  const [viewMode, setViewMode] = useState<'liste' | 'kort'>('liste');
  useEffect(() => { if (viewMode === 'kort') onBehovGeo?.(); }, [viewMode, onBehovGeo]);
  // Stabil reference: et nyt array pr. gengivelse ville få kortet til at bygge samlingen igen, lukke boksen og zoome ud.
  const points = useMemo(() => (geo ? estatePoints(geo) : []), [geo]);
  const iOrden = useMemo(() => [...estates ?? []].sort((x, y) => compareDanish(x.navn, y.navn)), [estates]);
  if (estateId) {
    if (estatesFejl) return <HentFejl helSide onRetry={onRetryEstates} />;
    if (!estates) return <p style={{ padding: '40px clamp(16px, 4vw, 40px)', margin: 0, fontFamily: T.sans, color: T.inkMuted }}>Henter besiddelsen …</p>;
    if (!estate) {
      return (
        <div style={{ padding: '40px clamp(16px, 4vw, 40px)' }}>
          <Tilstand helSide etiket="Findes ikke" titel="Besiddelsen findes ikke her"
            handlinger={<Link href={besiddelserHref} onNavigate={onBesiddelser} style={{ ...tilstandSekundaer }}>Alle slægtens besiddelser</Link>}>
            Linket peger på en besiddelse, der ikke findes her, eller som er fjernet.
          </Tilstand>
        </div>
      );
    }
    return <BesiddelseSide estate={estate} estates={estates} hoererUnder={hoererUnder} onOpen={onOpen} info={info} ejere={ejere} onRetryEjere={onRetryEjere} slaegt={slaegt} geo={geo} geoLoading={geoLoading}
      onPickOwner={onPickOwner} besiddelserHref={besiddelserHref} onBesiddelser={onBesiddelser} slaegtensKortHref={slaegtensKortHref} onSlaegtensKort={onSlaegtensKort} />;
  }
  return (
    <div style={{ padding: '30px clamp(16px, 4vw, 40px) 50px', height: viewMode === 'kort' ? 'calc(100vh - 60px)' : undefined, display: 'flex', flexDirection: 'column' }}>
      <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'flex-start', justifyContent: 'space-between', gap: 12 }}>
        <ViewHeader title="Besiddelser" slaegt={slaegt?.navn} />
        <div role="group" aria-label="Visning" style={{ display: 'flex', gap: 2, background: T.surfaceSunken, borderRadius: 8, padding: 2, flex: 'none' }}>
          {(['liste', 'kort'] as const).map((m) => (
            <button key={m} type="button" aria-pressed={viewMode === m} onClick={() => setViewMode(m)} style={{
              border: 'none', cursor: 'pointer', fontSize: 12.5, fontWeight: 600, padding: '6px 12px', borderRadius: 6,
              background: viewMode === m ? T.surfaceRaised : 'transparent', color: viewMode === m ? T.bordeaux : T.inkMuted,
            }}>{m === 'liste' ? 'Liste' : 'Kort'}</button>
          ))}
        </div>
      </div>
      <div style={{ fontSize: 14, color: T.inkMuted, marginTop: 4, marginBottom: 20 }}>
        Godser, gårde, len og stamhuse, slægten har ejet. Vælg en for ejerrækken gennem tiden.
        {slaegtensKortHref && <> <Link href={slaegtensKortHref} onNavigate={onSlaegtensKort} style={{ color: T.bordeaux, fontWeight: 600 }}>Slægtens kort med personernes steder</Link></>}
      </div>
      {estatesFejl ? <HentFejl onRetry={onRetryEstates} /> : !estates ? <div style={{ color: T.inkMuted }}>Henter…</div> : !estates.length ? <div style={{ color: T.inkMuted }}>Ingen besiddelser registreret.</div> : viewMode === 'kort' ? (
        geoFejl && !points.length ? <KortFejl onProevIgen={onProevGeoIgen} /> : geoLoading || !geo || geo === EMPTY_GEO ? (
          <div style={{ flex: 1, minHeight: 0 }}><MapFallback height="100%" /></div>
        ) : points.length ? (
          <div style={{ flex: 1, minHeight: 0 }}>
            <Suspense fallback={<MapFallback height="100%" />}>
              <GeoMap points={points} mode="explorer" onVaelgGods={onOpen} />
            </Suspense>
          </div>
        ) : <div style={{ color: T.inkMuted }}>Ingen besiddelser er kortlagt endnu.</div>
      ) : (
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill,minmax(220px,1fr))', gap: 12 }}>
          {iOrden.map((e) => (
            <Link key={e.id} href={estatePath(e.id)} onNavigate={() => onOpen(e.id)} style={{ background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 13, padding: 15, boxShadow: '0 1px 2px rgba(34,31,26,.03)', display: 'block' }}>
              <span aria-hidden="true" style={{ width: 36, height: 36, borderRadius: 8, background: T.surfaceSunken, display: 'flex', alignItems: 'center', justifyContent: 'center', fontFamily: T.serif, fontSize: 17, color: T.bordeaux }}>⌂</span>
              <div style={{ fontFamily: T.serif, fontSize: 20, fontWeight: 600, lineHeight: 1.05, marginTop: 11 }}>{e.navn}</div>
              {estateArtEtiket(e.slags) && <div style={{ fontFamily: T.mono, fontSize: 10.5, letterSpacing: '0.12em', textTransform: 'uppercase', color: T.goldInk, marginTop: 4 }}>{estateArtEtiket(e.slags)}</div>}
              <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 3 }}>{e.ownerCount ? `${e.ownerCount} ${e.ownerCount === 1 ? 'ejer' : 'ejere'} i Aarbogen` : 'Ingen ejere registreret'}</div>
            </Link>
          ))}
        </div>
      )}
    </div>
  );
}

function HentFejl({ onRetry, helSide = false }: { onRetry: () => void; helSide?: boolean }) {
  return (
    <div style={{ padding: '40px clamp(16px, 4vw, 40px)' }}>
      <Tilstand fejl helSide={helSide} etiket="Fejl" titel="Besiddelserne kunne ikke hentes"
        handlinger={<button type="button" onClick={onRetry} style={tilstandSekundaer}>Prøv igen</button>}>
        Forbindelsen til arkivet svigtede et øjeblik. Prøv igen om lidt.
      </Tilstand>
    </div>
  );
}

function BesiddelseSide({ estate, estates, hoererUnder, onOpen, info, ejere, onRetryEjere, slaegt, geo, geoLoading, onPickOwner, besiddelserHref, onBesiddelser, slaegtensKortHref, onSlaegtensKort }: {
  estate: EstateItem; estates: EstateItem[]; hoererUnder: HoererUnder[]; onOpen: (id: string) => void;
  info: EstateInfo | null; ejere: EjereTilstand; onRetryEjere: () => void;
  slaegt: { slug: string; navn: string } | null; geo?: Geo; geoLoading: boolean; onPickOwner: (id: string) => void;
  besiddelserHref: string; onBesiddelser: () => void; slaegtensKortHref?: string; onSlaegtensKort?: () => void;
}) {
  const smal = useSmalSkaerm();
  const [lightbox, setLightbox] = useState<number | null>(null);
  const billeder = withUrl(info?.media ?? []);
  const point = geo?.byEstate[estate.id];
  // Sidefeltet kun med billede eller kort; ellers står linket til slægtens kort under ejerrækken, så højre side ikke står tom.
  const harSidefelt = billeder.length > 0 || geoLoading || !!point;
  const kortLink = slaegtensKortHref && <Link href={slaegtensKortHref} onNavigate={onSlaegtensKort} style={{ fontSize: 14, fontWeight: 600, color: T.bordeaux }}>Alle slægtens besiddelser på kortet</Link>;
  return (
    <div style={{ maxWidth: 1240, margin: '0 auto', padding: smal ? '20px 16px 48px' : '24px 24px 64px', display: 'flex', flexDirection: 'column', gap: 28, fontFamily: T.sans, color: T.ink }}>
      <nav aria-label="Brødkrumme" style={{ fontFamily: T.mono, fontSize: 12, lineHeight: '16px', color: T.inkMuted }}>
        <Link href="/" style={{ color: T.bordeaux, textDecoration: 'underline' }}>Aarbogen</Link> / {slaegt && <><Link href={slaegtPath(slaegt.slug)} style={{ color: T.bordeaux, textDecoration: 'underline' }}>{slaegt.navn}</Link> / <Link href={besiddelserHref} onNavigate={onBesiddelser} style={{ color: T.bordeaux, textDecoration: 'underline' }}>Besiddelser</Link> / </>}<span aria-current="page">{estate.navn}</span>
      </nav>
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: smal ? 28 : 40, alignItems: 'flex-start' }}>
        <article style={{ flex: '999 1 600px', minWidth: 0, display: 'flex', flexDirection: 'column', gap: 28 }}>
          <header style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
            <p style={{ ...etiket, color: T.goldInk }}>{[estateArtEtiket(estate.slags) ?? 'Besiddelse', info?.sted].filter(Boolean).join(' · ')}</p>
            <h1 style={{ margin: 0, fontFamily: T.serif, fontSize: smal ? 40 : 56, fontWeight: 500, lineHeight: 1 }}>{estate.navn}</h1>
            <TilhoererLinje estate={estate} estates={estates} hoererUnder={hoererUnder} onOpen={onOpen} />
            {info?.narrativ && (
              <div style={{ maxWidth: '36em', fontFamily: T.serif, fontSize: 17, lineHeight: 1.6, color: T.inkSecondary }}>
                <NarrativRenderer tekst={info.narrativ} onPickPerson={onPickOwner} linkColor={T.bordeaux} inactiveColor={T.inkMuted} />
              </div>
            )}
          </header>

          <section aria-labelledby="ejerraekken" style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <h2 id="ejerraekken" style={{ margin: 0, fontFamily: T.serif, fontSize: 28, fontWeight: 600 }}>Ejerrækken</h2>
            {ejere.status === 'henter' ? <p style={{ margin: 0, color: T.inkMuted }}>Henter ejerrækken …</p>
              : ejere.status === 'fejl' ? (
                <div role="alert" style={{ border: `1px solid ${T.bordeaux}`, borderRadius: 14, padding: 20, background: T.surfaceRaised, display: 'flex', flexDirection: 'column', gap: 10, alignItems: 'flex-start' }}>
                  <p style={{ margin: 0, fontFamily: T.serif, fontSize: 20, fontWeight: 600, color: T.bordeaux }}>Ejerrækken kunne ikke hentes</p>
                  <p style={{ margin: 0, fontSize: 14, color: T.inkSecondary }}>Forbindelsen til arkivet svigtede et øjeblik.</p>
                  <button type="button" onClick={onRetryEjere} style={tilstandSekundaer}>Prøv igen</button>
                </div>
              ) : ejere.raekke.raekker.length === 0 ? (
                <p style={{ margin: 0, fontSize: 15, color: T.inkSecondary }}>Der er ikke registreret ejere af {estate.navn}.</p>
              ) : (
                <>
                  <EjerListe raekker={ejere.raekke.raekker} smal={smal} onPickOwner={onPickOwner} />
                  <p style={{ margin: 0, fontSize: 13, lineHeight: '19px', color: T.inkMuted, maxWidth: '52em' }}>
                    Ejerne er de personer, der er registreret som ejere, i rækkefølge efter periodens første årstal; ejere uden årstal står efter dødsåret eller det seneste år, de nævnes, og sidst hvis ingen af dem kendes.
                    Perioderne står, som bogen skriver dem.
                  </p>
                </>
              )}
          </section>
          <p style={{ margin: 0, display: 'flex', flexWrap: 'wrap', gap: '4px 12px', alignItems: 'baseline' }}>
            <span aria-hidden="true" style={{ fontFamily: T.serif, fontSize: 18, fontWeight: 600, color: T.bordeaux }}>§</span>
            <span style={{ fontSize: 14, fontWeight: 600 }}>Danmarks Adels Aarbog</span>
            <span style={{ fontFamily: T.mono, fontSize: 12, lineHeight: '16px', color: T.inkMuted }}>ejerperioder fra personernes stamtavleposter</span>
          </p>
          {!harSidefelt && kortLink}
        </article>

        {harSidefelt && (
          <aside aria-label="Billeder og kort" style={{ flex: '1 1 320px', minWidth: 0, display: 'flex', flexDirection: 'column', gap: 14 }}>
            {billeder.length > 0 && (
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 10 }}>
                {billeder.map((m, i) => (
                  <MediaThumb key={m.id} loading={i === 0 ? 'eager' : 'lazy'} m={m} w={i === 0 ? '100%' : 96} h={i === 0 ? 240 : 72} radius={14} onClick={() => setLightbox(i)} />
                ))}
              </div>
            )}
            {geoLoading ? <MapFallback height={200} /> : point && (
              <Suspense fallback={<MapFallback />}>
                <ExpandableMiniMap points={[point]} />
              </Suspense>
            )}
            {kortLink}
          </aside>
        )}
      </div>
      {lightbox != null && <Lightbox items={billeder} index={lightbox} onClose={() => setLightbox(null)} onNavigate={setLightbox} />}
    </div>
  );
}

// »Hørte under <majorat> (<periode>)« på en gård og »Omfattede: <gårde>« på et majorat; linjen udelades, når der intet er.
function TilhoererLinje({ estate, estates, hoererUnder, onOpen }: { estate: EstateItem; estates: EstateItem[]; hoererUnder: HoererUnder[]; onOpen: (id: string) => void }) {
  const navnFor = (id: string) => estates.find((e) => e.id === id)?.navn ?? null;
  const link = (id: string, navn: string) => <Link key={id} href={estatePath(id)} onNavigate={() => onOpen(id)} style={{ color: T.bordeaux, fontWeight: 600 }}>{navn}</Link>;
  const stil: CSSProperties = { margin: 0, fontSize: 15, lineHeight: '22px', color: T.inkSecondary };
  const erMajorat = MAJORAT_SLAGS.has(estate.slags as EstateSlags);
  if (erMajorat) {
    const gaarde = hoererUnder.filter((h) => h.majorat === estate.id).map((h) => ({ id: h.gaard, navn: navnFor(h.gaard) })).filter((g): g is { id: string; navn: string } => g.navn !== null);
    const unikke = gaarde.filter((g, i) => gaarde.findIndex((x) => x.id === g.id) === i);
    if (!unikke.length) return null;
    return <p style={stil}>Omfattede: {unikke.map((g, i) => <span key={g.id}>{i > 0 && ', '}{link(g.id, g.navn)}</span>)}</p>;
  }
  const under = hoererUnder.filter((h) => h.gaard === estate.id).map((h) => ({ ...h, navn: navnFor(h.majorat) })).filter((h) => h.navn !== null);
  if (!under.length) return null;
  return <p style={stil}>{under.map((h, i) => <span key={`${h.majorat}|${h.periode}`}>{i > 0 && ' · '}Hørte under {link(h.majorat, h.navn as string)}{h.periode ? ` ${h.periode.startsWith('(') ? h.periode : `(${h.periode})`}` : ''}</span>)}</p>;
}

function EjerListe({ raekker, smal, onPickOwner }: { raekker: EjerRaekke[]; smal: boolean; onPickOwner: (id: string) => void }) {
  return (
    <ol style={{ listStyle: 'none', margin: 0, padding: 0, display: 'flex', flexDirection: 'column', borderBottom: `1px solid ${T.line}` }}>
      {raekker.map((r, i) => (
        <li key={`${r.personId}|${r.periode}|${i}`} style={{ display: 'grid', gridTemplateColumns: smal ? 'minmax(0, 1fr)' : '170px minmax(0, 1fr)', gap: smal ? 2 : 20, padding: '14px 0', borderTop: `1px solid ${T.line}` }}>
          <span style={{ fontFamily: T.mono, fontSize: 13, lineHeight: '22px', color: r.periode ? T.inkSecondary : T.inkMuted }}>{periodeVisning(r)}</span>
          <span style={{ display: 'flex', flexDirection: 'column', gap: 2, minWidth: 0 }}>
            <Link href={personPath(r.personId)} onNavigate={() => onPickOwner(r.personId)} style={{ fontFamily: T.serif, fontSize: 21, fontWeight: 600, lineHeight: '26px', color: T.bordeaux }}>{r.navn}</Link>
            {(r.years || r.linje) && <span style={{ fontSize: 13.5, color: T.inkMuted }}>{[r.years, r.linje].filter(Boolean).join(' · ')}</span>}
          </span>
        </li>
      ))}
    </ol>
  );
}
