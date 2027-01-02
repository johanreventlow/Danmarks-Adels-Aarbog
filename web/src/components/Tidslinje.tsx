import { aartierFordeling, flytPeriode, type AarSpaend, type Periode } from '@daa/core';
import { useMemo, useRef, type PointerEvent } from 'react';
import { T } from '../theme';

const SOEJLER = 48;
const GREB = 24;

/**
 * Tidslinjen: en søjle pr. årti efter, hvor meget der er, og to håndtag; trækket tager det nærmeste. Årsvalget og århundrederne under
 * den gør det samme for tastatur og skærmlæser, så tegningen er skjult for dem.
 */
export function Tidslinje({ spaend, fra, til, onPeriode }: { spaend: AarSpaend[]; fra: number; til: number; onPeriode: (p: Periode) => void }) {
  const fordeling = useMemo(() => aartierFordeling(spaend), [spaend]);
  const traek = useRef<'fra' | 'til' | null>(null);
  if (fordeling.length < 2) return null;
  const foerst = fordeling[0][0];
  const laengde = fordeling.length * 10;
  const hoejest = Math.max(...fordeling.map(([, antal]) => antal));
  const andel = (aar: number) => Math.min(1, Math.max(0, (aar - foerst) / laengde));
  const greb = [andel(fra), andel(til + 1)];
  const flyt = (e: PointerEvent<HTMLDivElement>, begynder = false) => {
    const r = e.currentTarget.getBoundingClientRect();
    const x = r.width ? Math.min(1, Math.max(0, (e.clientX - r.left) / r.width)) : 0;
    if (begynder) traek.current = Math.abs(x - greb[0]) < Math.abs(x - greb[1]) || x < greb[0] ? 'fra' : 'til';
    if (!traek.current) return;
    const ny = flytPeriode({ fra, til }, traek.current, foerst + Math.round((x * laengde) / 10) * 10);
    if (ny.fra !== fra || ny.til !== til) onPeriode(ny);
  };
  return (
    <div data-testid="tidslinje" aria-hidden="true" style={{ position: 'relative', height: SOEJLER + GREB, margin: `4px ${GREB / 2}px 6px`, cursor: 'ew-resize', touchAction: 'none' }}
      onPointerDown={(e) => { e.currentTarget.setPointerCapture?.(e.pointerId); flyt(e, true); }} onPointerMove={(e) => flyt(e)}
      onPointerUp={() => { traek.current = null; }} onPointerCancel={() => { traek.current = null; }}>
      <div style={{ height: SOEJLER, display: 'flex', alignItems: 'flex-end', gap: 1, borderBottom: `1px solid ${T.lineStrong}` }}>
        {fordeling.map(([aarti, antal]) => (
          <div key={aarti} style={{ flex: 1, height: antal ? Math.max(2, (antal / hoejest) * SOEJLER) : 0, background: aarti + 9 >= fra && aarti <= til ? T.bordeaux : T.lineStrong, opacity: .7 }} />
        ))}
      </div>
      {greb.map((x, i) => (
        <div key={i} style={{ position: 'absolute', top: SOEJLER - GREB / 2, left: `calc(${x * 100}% - ${GREB / 2}px)`, width: GREB, height: GREB, boxSizing: 'border-box',
          borderRadius: '50%', background: T.surfaceRaised, border: `3px solid ${T.bordeaux}` }} />
      ))}
    </div>
  );
}
