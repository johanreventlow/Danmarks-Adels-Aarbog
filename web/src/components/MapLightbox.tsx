// MapLightbox — forstørret, interaktiv udgave af et mini-kort i et fuldskærms-overlay.
// Spejler Lightbox.tsx's overlay-chrome (mørk backdrop, backdrop-klik, Escape, ×-luk), men
// Lightbox er bevidst hårdkodet til <img> og mobile-spejlet, så vi genbruger ikke den — vi
// gengiver mønsteret her og renderer i stedet GeoMap i explorer-mode (zoom/pan).
// Klik på punkterne (decisions 2026-12-22, ændrer bruger-afklaringen 2026-07-05 »ren betragter«): med fokusPersonId og
// onVaelgPerson åbner et klik stedets boks med personens egne begivenheder; et hop til en anden person lukker
// lightboxen først. Uden dem (godssidens minikort) er kortet fortsat en ren betragter.
// Portal til document.body: ExpandableMiniMap kaldes DYBT i indholdstræet, så et fixed-overlay
// ville ellers arve en ancestor-stacking-context (fx TreeViews zIndex:1) og male BAG header/
// sidebar. Portalen hejser overlayet til body-niveau, så backdrop dækker hele viewporten.
import { useEffect, useRef, useState } from 'react';
import { stedEtiket } from '@daa/core';
import { MINI_MAX_ZOOM } from '@daa/map-style';
import { createPortal } from 'react-dom';
import { GeoMap } from './GeoMap';
import { KortGraense } from './KortGraense';
import type { GeoPoint } from '../data/types';
import { T } from '../theme';
import { knapNulstil } from './Lightbox';
import { useModalFokus } from './useModalFokus';

function livsrejsensBegivenheder(points: GeoPoint[]): Map<string, string> {
  const linjer = new Map<string, string>();
  const begivenheder = points.filter((p) => p.kind !== 'estate');
  if (!begivenheder.some((p) => p.detalje?.trim())) return linjer;

  for (const p of begivenheder) {
    const deltagere = p.kind === 'vielse'
      ? (p.partnere?.length === 2 ? [...p.partnere].sort() : p.unionId)
      : p.personId;
    const sted = stedEtiket({ navn: p.navn, detalje: p.detalje?.trim() });
    const noegle = JSON.stringify([p.kind, p.year, deltagere, sted]);
    const type = p.kind.charAt(0).toUpperCase() + p.kind.slice(1);
    const aar = p.year == null ? '' : ` ${p.year}`;
    linjer.set(noegle, `${type}${aar} · ${sted}`);
  }
  return linjer;
}

export type KortKlik = {
  /** Personen, hvis side man står på: klik åbner boksen med dennes begivenheder som tekst. */
  fokusPersonId?: string;
  personNavn?: (personId: string) => string | null;
  /** Hop til en anden person; lightboxen lukkes først. Udeladt = kortet er en ren betragter. */
  onVaelgPerson?: (personId: string) => void;
};

export function MapLightbox({ points, onClose, fokusPersonId, personNavn, onVaelgPerson }: { points: GeoPoint[]; onClose: () => void } & KortKlik) {
  useEffect(() => {
    // En Escape, som stedets boks allerede har brugt til at lukke sig selv (defaultPrevented), lukker ikke lightboxen.
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape' && !e.defaultPrevented) onClose(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [onClose]);
  // Review 37 W8: dialog-semantik og fokus; Esc håndteres af lytteren ovenfor.
  const dialogRef = useRef<HTMLDivElement>(null);
  useModalFokus(dialogRef);

  // Listen vises kun, når mindst én begivenhed har bogens detalje (»X Kirke (koret)«), som kortets punkt ikke viser.
  const begivenheder = livsrejsensBegivenheder(points);

  return createPortal(
    <div
      ref={dialogRef}
      data-testid="map-lightbox-backdrop"
      data-overlay
      data-flade-moerk
      role="dialog" aria-modal="true" aria-label="Forstørret kort"
      onClick={onClose}
      style={{
        position: 'fixed', inset: 0, background: 'rgba(10,8,6,.92)', zIndex: 300,
        display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', padding: 24,
      }}
    >
      <button type="button" onClick={(e) => { e.stopPropagation(); onClose(); }} title="Luk (Esc)" aria-label="Luk kortet"
        style={{ ...knapNulstil, position: 'absolute', top: 18, right: 22, fontSize: 30, lineHeight: 1, color: T.inkOnInverse }}>
        ×
      </button>
      {/* Kort-container fanger sine egne klik (stopPropagation), så pan/zoom-træk ikke bobler op
          og lukker overlayet — kun backdrop-margin + × lukker. */}
      <div
        data-testid="map-lightbox-content"
        data-flade-lys
        onClick={(e) => e.stopPropagation()}
        style={{ width: 'min(1100px, 92vw)', flex: '0 1 82vh', minHeight: 0, borderRadius: 10, overflow: 'hidden', boxShadow: '0 24px 70px rgba(0,0,0,.55)' }}
      >
        {/* Egen grænse: fejler kun det forstørrede kort, bliver dialogen og minikortet stående. */}
        <KortGraense noegle={points}>
        <GeoMap
          points={points} mode="explorer" height="100%" pynt={{}} visTal={false} fuldSkaerm tilpasMaxZoom={MINI_MAX_ZOOM}
          personNavn={personNavn} fokusPersonId={fokusPersonId}
          // Klik kræver både fokus og callback (uden fokus ville boksen vise personerne som links til sig selv).
          onVaelgPerson={fokusPersonId && onVaelgPerson ? (id) => { onClose(); onVaelgPerson(id); } : undefined}
        />
        </KortGraense>
      </div>
      {begivenheder.size > 0 && (
        <ul aria-label="Livsrejsens begivenheder" onClick={(e) => e.stopPropagation()}
          style={{
            width: 'min(1100px, 92vw)', boxSizing: 'border-box', maxHeight: '25vh', overflowY: 'auto',
            flexShrink: 0, margin: '10px 0 0', padding: 0, listStyle: 'none', color: T.inkOnInverse,
            fontFamily: T.sans, fontSize: 14, lineHeight: '22px',
          }}>
          {[...begivenheder].map(([noegle, tekst]) => (
            <li key={noegle}>{tekst}</li>
          ))}
        </ul>
      )}
      <div onClick={(e) => e.stopPropagation()}
        style={{ marginTop: 12, fontFamily: T.mono, fontSize: 11, letterSpacing: '.08em', color: T.inkMutedOnInverse }}>
        Zoom og træk for at udforske
      </div>
    </div>,
    document.body,
  );
}

// ExpandableMiniMap — mini-kort der åbner MapLightbox ved klik. Erstatter de rå <GeoMap mode="mini">
// -kald: en gennemsigtig klik-overlay ovenpå fanger ALLE klik og åbner det forstørrede kort (i stedet
// for at slås med MapLibres interne lag-klik-handlers på mini'en). Hele fladen er klikbar — samme UX
// som billed-thumbnails — med en lille ⤢-badge som affordance.
export function ExpandableMiniMap({ points, fokusPersonId, personNavn, onVaelgPerson }: { points: GeoPoint[] } & KortKlik) {
  const [open, setOpen] = useState(false);
  return (
    <div style={{ position: 'relative' }}>
      <GeoMap points={points} mode="mini" />
      <button
        type="button"
        data-testid="minimap-expand-trigger"
        onClick={() => setOpen(true)}
        title="Forstør kort"
        aria-label="Forstør kortet"
        style={{
          ...knapNulstil, padding: 8, width: '100%', height: '100%',
          position: 'absolute', inset: 0, cursor: 'pointer',
          display: 'flex', alignItems: 'flex-start', justifyContent: 'flex-end',
        }}
      >
        <span style={{
          display: 'inline-flex', alignItems: 'center', gap: 5,
          fontFamily: T.mono, fontSize: 10.5, fontWeight: 600, letterSpacing: '.06em', color: T.ink,
          background: 'rgba(247,244,239,.92)', border: '1px solid rgba(34,31,26,.12)', borderRadius: 7,
          padding: '4px 8px', boxShadow: '0 1px 4px rgba(34,31,26,.12)',
        }}>
          ⤢ Forstør
        </span>
      </button>
      {open && (
        <MapLightbox points={points} onClose={() => setOpen(false)}
          fokusPersonId={fokusPersonId} personNavn={personNavn} onVaelgPerson={onVaelgPerson} />
      )}
    </div>
  );
}
