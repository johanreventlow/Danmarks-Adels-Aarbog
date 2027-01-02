// Boksen ved klik på et samlet sted (kort spor 4): personer og godser som knapper med små segl, år og navn.
// Alle navne gengives som React-tekst (aldrig HTML): de kommer fra databasen.
import { useEffect, useRef, type ReactNode } from 'react';
import { kortStedRaekker, lagFor, type KortLag, type KortStedSamlet } from '@daa/core';
import { seglSvg, svgDataUrl } from '@daa/map-style/tegn';
import { T } from '../theme';
import { aarTekst } from './kortAarTekst';

const lille = (lag: KortLag) => (
  <img key={lag} alt="" aria-hidden="true" src={svgDataUrl(seglSvg(lag, 'fuld'))} width={16} height={16} style={{ flexShrink: 0 }} />
);

export function KortStedBoks({ sted, top, iPanel = false, maxHoejde, personNavn, fokusPersonId, onVaelgPerson, onVaelgGods, onLuk, fokusFallback }: {
  sted: KortStedSamlet;
  /** Stedets fortælling på det fælles kort, over rækkerne. */
  top?: ReactNode;
  /** Uden egen ramme og navn: kortets panel har stedet som titel. */
  iPanel?: boolean;
  /** Livsrejsen: fokuspersonens egne begivenheder vises som tekst, og en vielse som »Viet med <ægtefælle>«. */
  fokusPersonId?: string;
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

  const navnFor = (id: string) => personNavn?.(id) || 'Ukendt person';
  const raekker = kortStedRaekker(sted, { fokusPersonId, navn: navnFor });
  const raekke = {
    display: 'flex', alignItems: 'center', gap: 8, width: '100%', minHeight: 36, padding: '4px 6px', border: 'none',
    background: 'transparent', cursor: 'pointer', textAlign: 'left', fontFamily: T.serif, fontSize: 15, color: T.ink,
  } as const;
  const navneknap = {
    border: 'none', background: 'transparent', cursor: 'pointer', padding: 0, minHeight: 28, textAlign: 'left',
    fontFamily: T.serif, fontSize: 15, color: T.ink, display: 'inline',
  } as const;
  const stedLinjer = (steder: string[]) => steder.map((etiket) => (
    <span key={etiket} style={{ display: 'block', fontSize: 12.5, color: T.inkMuted }}>{etiket}</span>
  ));
  return (
    <div
      role="dialog"
      aria-label={sted.navn}
      // Escape lukker kun, når fokus er i boksen (kortets egen ramme lytter for sig); aldrig fra andre overlays.
      // preventDefault, så en omsluttende lightbox (window-lytter) ikke lukker med: første Escape lukker boksen.
      onKeyDown={(e) => { if (e.key === 'Escape') { e.preventDefault(); onLuk(); } }}
      style={iPanel ? undefined : {
        background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 10, padding: '10px 12px',
        boxShadow: '0 4px 16px rgba(34,31,26,.18)', width: 260, maxHeight: maxHoejde, overflowY: 'auto', boxSizing: 'border-box',
      }}
    >
      <div style={{ display: 'flex', alignItems: 'flex-start', gap: 8 }}>
        <div style={{ flex: 1, minWidth: 0 }}>
          {!iPanel && <div style={{ fontFamily: T.serif, fontSize: 17, fontWeight: 600, lineHeight: 1.1 }}>{sted.navn}</div>}
          {sted.ogsaa.length > 0 && (
            <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 2 }}>{`også: ${sted.ogsaa.join(', ')}`}</div>
          )}
        </div>
        <button
          ref={lukRef} type="button" aria-label="Luk" onClick={onLuk} className={iPanel ? 'ks-link' : undefined}
          style={iPanel ? undefined : { border: 'none', background: 'transparent', cursor: 'pointer', fontSize: 20, lineHeight: 1, color: T.inkMuted, minWidth: 32, minHeight: 32 }}
        >{iPanel ? 'Luk stedet' : '×'}</button>
      </div>
      {top}
      {iPanel && <h3>Her skete</h3>}
      <div style={{ marginTop: 6 }}>
        {raekker.map((r) => {
          if (r.art === 'person') {
            return (
              <button key={r.noegle} type="button" style={raekke} onClick={() => onVaelgPerson?.(r.id)}>
                <span style={{ display: 'flex', gap: 2 }}>{r.lag.map(lille)}</span>
                <span style={{ flex: 1, minWidth: 0 }}>
                  {navnFor(r.id)}
                  {stedLinjer(r.steder)}
                </span>
                <span style={{ fontSize: 12.5, color: T.inkMuted }}>{aarTekst(r.fra, r.til)}</span>
              </button>
            );
          }
          if (r.art === 'gods') {
            return (
              <button key={r.noegle} type="button" style={raekke} onClick={() => onVaelgGods?.(r.id)}>
                <span style={{ display: 'flex' }}>{lille('gods')}</span>
                <span style={{ flex: 1, minWidth: 0 }}>{r.navn}</span>
              </button>
            );
          }
          if (r.art === 'begivenhed') {
            // Fødsel og død har årstallet i teksten; de øvrige viser det i højre kolonne.
            const aar = r.kind === 'fødsel' || r.kind === 'død' ? '' : aarTekst(r.fra, r.til);
            return (
              <div key={r.noegle} style={{ ...raekke, cursor: 'default' }}>
                <span style={{ display: 'flex', gap: 2 }}>{lille(lagFor(r.kind))}</span>
                <span style={{ flex: 1, minWidth: 0 }}>
                  {r.tekst}
                  {stedLinjer(r.steder)}
                </span>
                <span style={{ fontSize: 12.5, color: T.inkMuted }}>{aar}</span>
              </div>
            );
          }
          // Vielse: én række, men to links; beholder med knapper (ikke én knap med indlejrede knapper).
          const aar = aarTekst(r.fra, r.til);
          const navne = r.partnere.map((p) => p.navn);
          const etiket = r.fokus
            ? `Vielse${aar ? ` ${aar}` : ''}${navne.length ? `: gift med ${navne.join(' og ')}` : ''}`
            : `Vielse${aar ? ` ${aar}` : ''}${navne.length ? `: ${navne.join(' og ')}` : ''}`;
          const indhold = (
            <>
              <span style={{ display: 'flex' }}>{lille('vielse')}</span>
              <span style={{ flex: 1, minWidth: 0 }}>
                {(r.fokus || r.partnere.length === 0) && (
                  <span style={{ display: 'block' }}>{r.partnere.length ? 'Viet med' : 'Viet'}</span>
                )}
                {r.partnere.map((p, i) => (
                  <div key={p.id}>
                    {!r.fokus && i > 0 && <span>og </span>}
                    <button type="button" style={navneknap} onClick={() => onVaelgPerson?.(p.id)}>{p.navn}</button>
                  </div>
                ))}
                {stedLinjer(r.steder)}
              </span>
              <span style={{ fontSize: 12.5, color: T.inkMuted }}>{aar}</span>
            </>
          );
          // Uden synlige ægtefæller (skjult) er der intet at gruppere: almindelig række som begivenhedsrækkerne.
          return r.partnere.length === 0
            ? <div key={r.noegle} style={{ ...raekke, cursor: 'default' }}>{indhold}</div>
            : <div key={r.noegle} role="group" aria-label={etiket} style={{ ...raekke, cursor: 'default' }}>{indhold}</div>;
        })}
      </div>
    </div>
  );
}
