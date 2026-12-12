// Boksen ved klik på et samlet sted (kort spor 4): personer og godser som knapper med små segl, år og navn.
// Alle navne gengives som React-tekst (aldrig HTML): de kommer fra databasen.
import { useEffect, useRef } from 'react';
import { lagFor, stedEtiket, type KortLag, type KortStedSamlet } from '@daa/core';
import { seglSvg, svgDataUrl } from '@daa/map-style/tegn';
import type { GeoPoint } from '../data/types';
import { T } from '../theme';

type PersonRaekke = { id: string; lag: KortLag[]; fra: number | null; til: number | null };
type GodsRaekke = { id: string; navn: string };

function aarSpaend(punkter: GeoPoint[]): { fra: number | null; til: number | null } {
  const fra = punkter.flatMap((p) => p.aar.map((a) => a.fra)).filter((v): v is number => v != null);
  const til = punkter.flatMap((p) => p.aar.map((a) => a.til)).filter((v): v is number => v != null);
  const lo = fra.length ? Math.min(...fra) : til.length ? Math.min(...til) : null;
  const hi = til.length ? Math.max(...til) : fra.length ? Math.max(...fra) : null;
  return { fra: lo, til: hi };
}

function aarTekst(fra: number | null, til: number | null): string {
  if (fra == null) return '';
  return til == null || til === fra ? String(fra) : `${fra}–${til}`;
}

export function kortStedDeltagere(sted: KortStedSamlet): { personer: PersonRaekke[]; godser: GodsRaekke[] } {
  const prPerson = new Map<string, GeoPoint[]>();
  const godser = new Map<string, string>();
  for (const p of sted.punkter) {
    if (p.estateId) {
      if (!godser.has(p.estateId)) godser.set(p.estateId, p.navn);
      continue;
    }
    const ider = p.kind === 'vielse' && p.partnere && p.partnere.length > 0 ? p.partnere : p.personId ? [p.personId] : [];
    for (const id of ider) prPerson.set(id, [...(prPerson.get(id) ?? []), p]);
  }
  const personer = [...prPerson].map(([id, punkter]): PersonRaekke => {
    const lag = [...new Set(punkter.map((p) => lagFor(p.kind)))];
    return { id, lag, ...aarSpaend(punkter) };
  });
  return { personer, godser: [...godser].map(([id, navn]) => ({ id, navn })) };
}

const lille = (lag: KortLag) => (
  <img key={lag} alt="" aria-hidden="true" src={svgDataUrl(seglSvg(lag, 'fuld'))} width={16} height={16} style={{ flexShrink: 0 }} />
);

export function KortStedBoks({ sted, maxHoejde, personNavn, onVaelgPerson, onVaelgGods, onLuk, fokusFallback }: {
  sted: KortStedSamlet;
  /** Pixelhøjde, boksen højst fylder; derover ruller den. */
  maxHoejde?: number;
  personNavn?: (personId: string) => string | null;
  onVaelgPerson?: (personId: string) => void;
  onVaelgGods?: (estateId: string) => void;
  onLuk: () => void;
  /** Hvor fokus lander ved luk, hvis elementet, der havde fokus før åbningen, ikke længere findes (fx kortets canvas). */
  fokusFallback?: () => HTMLElement | null;
}) {
  const lukRef = useRef<HTMLButtonElement>(null);
  const fallbackRef = useRef(fokusFallback);
  useEffect(() => { fallbackRef.current = fokusFallback; });
  // Fokus: flyt til ×-knappen ved åbning; giv det tilbage ved luk (kun hvis fokus ikke allerede er gået et andet sted hen).
  useEffect(() => {
    const foer = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    lukRef.current?.focus();
    return () => {
      const aktiv = document.activeElement;
      if (aktiv && aktiv !== document.body) return;
      const mal = foer && foer.isConnected && foer !== document.body ? foer : fallbackRef.current?.();
      mal?.focus();
    };
  }, []);

  const { personer, godser } = kortStedDeltagere(sted);
  const navnFor = (id: string) => personNavn?.(id) || 'Ukendt person';
  const stedEtiketter = (id: string) => [...new Set(sted.begivenheder
    ?.filter((p) => p.personId === id || p.partnere?.includes(id))
    .map(stedEtiket))];
  const sorteret = [...personer]
    .map((p) => ({ ...p, navn: navnFor(p.id), steder: stedEtiketter(p.id) }))
    .sort((a, b) => (a.fra ?? Infinity) - (b.fra ?? Infinity) || a.navn.localeCompare(b.navn, 'da'));
  const raekke = {
    display: 'flex', alignItems: 'center', gap: 8, width: '100%', minHeight: 36, padding: '4px 6px', border: 'none',
    background: 'transparent', cursor: 'pointer', textAlign: 'left', fontFamily: T.serif, fontSize: 15, color: T.ink,
  } as const;
  return (
    <div
      role="dialog"
      aria-label={sted.navn}
      // Escape lukker kun, når fokus er i boksen (kortets egen ramme lytter for sig); aldrig fra andre overlays.
      onKeyDown={(e) => { if (e.key === 'Escape') onLuk(); }}
      style={{
        background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 10, padding: '10px 12px',
        boxShadow: '0 4px 16px rgba(34,31,26,.18)', width: 260, maxHeight: maxHoejde, overflowY: 'auto', boxSizing: 'border-box',
      }}
    >
      <div style={{ display: 'flex', alignItems: 'flex-start', gap: 8 }}>
        <div style={{ flex: 1, minWidth: 0 }}>
          <div style={{ fontFamily: T.serif, fontSize: 17, fontWeight: 600, lineHeight: 1.2 }}>{sted.navn}</div>
          {sted.ogsaa.length > 0 && (
            <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 2 }}>{`også: ${sted.ogsaa.join(', ')}`}</div>
          )}
        </div>
        <button
          ref={lukRef} type="button" aria-label="Luk" onClick={onLuk}
          style={{ border: 'none', background: 'transparent', cursor: 'pointer', fontSize: 20, lineHeight: 1, color: T.inkMuted, minWidth: 32, minHeight: 32 }}
        >×</button>
      </div>
      <div style={{ marginTop: 6 }}>
        {sorteret.map((p) => (
          <button key={'p' + p.id} type="button" style={raekke} onClick={() => onVaelgPerson?.(p.id)}>
            <span style={{ display: 'flex', gap: 2 }}>{p.lag.map(lille)}</span>
            <span style={{ flex: 1, minWidth: 0 }}>
              {p.navn}
              {p.steder.map((etiket) => (
                <span key={etiket} style={{ display: 'block', fontSize: 12.5, color: T.inkMuted }}>{etiket}</span>
              ))}
            </span>
            <span style={{ fontSize: 12.5, color: T.inkMuted }}>{aarTekst(p.fra, p.til)}</span>
          </button>
        ))}
        {godser.map((g) => (
          <button key={'g' + g.id} type="button" style={raekke} onClick={() => onVaelgGods?.(g.id)}>
            <span style={{ display: 'flex' }}>{lille('gods')}</span>
            <span style={{ flex: 1, minWidth: 0 }}>{g.navn}</span>
          </button>
        ))}
      </div>
    </div>
  );
}
