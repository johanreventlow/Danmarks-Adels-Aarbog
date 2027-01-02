// Kortets filtre som tre knapper (linje, periode, lag), der folder ud én ad gangen. Fuldt kontrolleret:
// hvad der er åbent og valgt ejes af forælderen.
import { useEffect, useId, useRef, type CSSProperties, type KeyboardEvent, type ReactNode } from 'react';
import { KORT_LAG, type AarSpaend, type KortLag, type Periode } from '@daa/core';
import { T } from '../theme';
import { kortChipStil } from './kortChipStil';
import { LagVaelger } from './LagVaelger';
import { PeriodeVaelger, harAarstal } from './PeriodeVaelger';

export type FilterNavn = 'viser' | 'linje' | 'periode' | 'lag';

const NAVN: Record<FilterNavn, string> = { viser: 'Viser', linje: 'Linje', periode: 'Periode', lag: 'Lag' };

const fjernStil: CSSProperties = { ...kortChipStil(true), padding: '6px 10px' };

export function KortFiltre({
  aaben, onAaben, linjer, linje, onLinje, spaend, periode, onPeriode, udenAar, visUdenAar, onVisUdenAar,
  lag, lagtal, onLag, viser,
}: {
  /** Det fælles kort: hvem kortet viser. Linjen kan da først vælges, når der er linjer at vælge imellem. */
  viser?: { tekst: string; aktiv: boolean; onFjern?: () => void; panel: ReactNode };
  aaben: FilterNavn | null; onAaben: (navn: FilterNavn | null) => void;
  linjer: { linje: string; navn: string | null }[]; linje: string | null; onLinje: (linje: string | null) => void;
  spaend: AarSpaend[]; periode: Periode | null; onPeriode: (p: Periode | null) => void;
  udenAar: number; visUdenAar: boolean; onVisUdenAar: (vis: boolean) => void;
  lag: readonly KortLag[]; lagtal: Record<KortLag, number>; onLag: (lag: KortLag[]) => void;
}) {
  const id = useId();
  const rod = useRef<HTMLDivElement>(null);
  const knapper = useRef<Partial<Record<FilterNavn, HTMLButtonElement | null>>>({});
  const fokusTilbage = useRef<FilterNavn | null>(null);

  // Tryk uden for filtrene lukker den åbne vælger (kortklik håndteres af GeoMap).
  useEffect(() => {
    if (!aaben) return;
    const udenfor = (e: PointerEvent) => {
      if (!rod.current?.contains(e.target as Node)) onAaben(null);
    };
    document.addEventListener('pointerdown', udenfor);
    return () => document.removeEventListener('pointerdown', udenfor);
  }, [aaben, onAaben]);

  // Efter Escape lukker forælderen vælgeren; så får knappen fokus igen.
  useEffect(() => {
    if (aaben === null && fokusTilbage.current) {
      knapper.current[fokusTilbage.current]?.focus();
      fokusTilbage.current = null;
    }
  }, [aaben]);

  const kanPeriode = harAarstal(spaend);
  // Periodeknappen forsvinder uden årstal; så må vælgeren ikke blive stående åben uden knap.
  useEffect(() => {
    if (aaben === 'periode' && !kanPeriode) onAaben(null);
  }, [aaben, kanPeriode, onAaben]);
  const linjetekst = linje === null ? 'Hele slægten'
    : (linjer.find((l) => l.linje === linje)?.navn ?? `Linje ${linje}`);
  const lagtekst = lag.length === KORT_LAG.length ? 'Lag' : `Lag · ${lag.length} af ${KORT_LAG.length}`;
  const tekst: Record<FilterNavn, string> = {
    viser: viser?.tekst ?? '',
    linje: linjetekst,
    periode: periode ? `${periode.fra}–${periode.til}` : 'Periode',
    lag: lagtekst,
  };
  const aktiv: Record<FilterNavn, boolean> = { viser: !!viser?.aktiv, linje: linje !== null, periode: periode !== null, lag: lag.length !== KORT_LAG.length };

  const knap = (navn: FilterNavn, fjern?: { label: string; naar: () => void }) => (
    <span key={navn} style={{ display: 'inline-flex', gap: 4 }}>
      <button
        type="button" ref={(el) => { knapper.current[navn] = el; }}
        aria-expanded={aaben === navn} aria-controls={`${id}-${navn}`}
        style={kortChipStil(aktiv[navn] || aaben === navn)}
        onClick={() => onAaben(aaben === navn ? null : navn)}
      >
        {tekst[navn]}
      </button>
      {fjern ? <button type="button" aria-label={fjern.label} style={fjernStil} onClick={fjern.naar}>✕</button> : null}
    </span>
  );

  const taster = (e: KeyboardEvent) => {
    if (e.key !== 'Escape' || !aaben) return;
    e.stopPropagation();
    fokusTilbage.current = aaben;
    onAaben(null);
  };

  return (
    // Kun så bred som indholdet (alignSelf/alignItems), ellers æder rækken kortets træk og klik ved siden af knapperne.
    <div
      ref={rod} onKeyDown={taster} data-testid="kort-filtre-rod"
      style={{
        display: 'flex', flexDirection: 'column', alignItems: 'flex-start', alignSelf: 'flex-start', gap: 6,
        maxWidth: '100%', maxHeight: '100%', minHeight: 0, pointerEvents: 'auto',
      }}
    >
      {/* base.css gør knapperne smallere på de mindste telefoner, så de står på én række og ikke dækker stederne. */}
      <div data-kort-chips style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
        {viser ? knap('viser', viser.onFjern ? { label: 'Vis alle slægter', naar: viser.onFjern } : undefined) : null}
        {!viser || linjer.length > 0 ? knap('linje', linje !== null ? { label: 'Fjern linjefilter', naar: () => onLinje(null) } : undefined) : null}
        {kanPeriode ? knap('periode', periode ? {
          label: 'Fjern periodefilter', naar: () => { onPeriode(null); onVisUdenAar(true); },
        } : undefined) : null}
        {knap('lag')}
      </div>
      {aaben && (aaben !== 'periode' || kanPeriode) ? (
        <div
          id={`${id}-${aaben}`} role="dialog" aria-label={NAVN[aaben]}
          style={{
            maxWidth: 320, minHeight: 0, overflowY: 'auto', padding: 10, borderRadius: 10,
            background: T.surfaceRaised, border: `1px solid ${T.line}`, boxShadow: '0 2px 10px rgba(0,0,0,0.18)',
          }}
        >
          {aaben === 'viser' ? viser?.panel : aaben === 'linje' ? (
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
              <button type="button" style={kortChipStil(linje === null)} onClick={() => { onLinje(null); fokusTilbage.current = 'linje'; onAaben(null); }}>
                Hele slægten
              </button>
              {linjer.map((l) => (
                <button
                  key={l.linje} type="button" style={kortChipStil(linje === l.linje)}
                  onClick={() => { onLinje(l.linje); fokusTilbage.current = 'linje'; onAaben(null); }}
                >
                  {l.navn ?? `Linje ${l.linje}`}
                </button>
              ))}
            </div>
          ) : aaben === 'periode' ? (
            <PeriodeVaelger
              spaend={spaend} periode={periode} onPeriode={onPeriode}
              udenAar={udenAar} visUdenAar={visUdenAar} onVisUdenAar={onVisUdenAar}
            />
          ) : (
            <LagVaelger valgte={lag} lagtal={lagtal} onValgte={onLag} />
          )}
        </div>
      ) : null}
    </div>
  );
}
