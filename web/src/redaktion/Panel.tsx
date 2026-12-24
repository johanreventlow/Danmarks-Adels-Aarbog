// Panelet, den samlede sides formularer står i (#552): ved siden af linjerne, og et ark nederst på smalle skærme.
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { useModalFokus } from '../components/useModalFokus';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { KNAP } from './udseende';

// Kvitteringen ligger fast nederst, oven på arket: så meget af skærmens bund (i punkter) dækker den lige nu.
function useKvitteringsHoejde(aktiv: boolean): number {
  const [hoejde, setHoejde] = useState(0);
  useEffect(() => {
    const region = document.querySelector<HTMLElement>('[data-kvittering]');
    if (!aktiv || !region || typeof ResizeObserver === 'undefined') { setHoejde(0); return; }
    const maal = () => setHoejde(region.offsetHeight > 0 ? Math.ceil(window.innerHeight - region.getBoundingClientRect().top) : 0);
    const ser = new ResizeObserver(maal);
    ser.observe(region);
    maal();
    return () => ser.disconnect();
  }, [aktiv]);
  return hoejde;
}

export function Panel({ titel, onLuk, children }: { titel: string; onLuk: () => void; children: ReactNode }) {
  const smal = useSmalSkaerm('(max-width: 767px)');
  const ref = useRef<HTMLDivElement>(null);
  useModalFokus(ref, { onEscape: onLuk, ikkeModal: !smal });
  // På det smalle ark skal knapperne kunne rulles fri af kvitteringen, og det, der har fokus, må ikke ende under den.
  const daekket = useKvitteringsHoejde(smal);
  useEffect(() => {
    const aktiv = document.activeElement;
    if (daekket > 0 && ref.current !== aktiv && ref.current?.contains(aktiv)) aktiv?.scrollIntoView({ block: 'nearest' });
  }, [daekket]);
  return (
    <div ref={ref} role="dialog" aria-label={titel} aria-modal={smal || undefined}
      style={{ background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, padding: '14px 18px', fontSize: 14,
        ...(smal ? { position: 'fixed', left: 0, right: 0, bottom: 0, zIndex: 90, maxHeight: '60vh', overflowY: 'auto', ...(daekket > 0 ? { paddingBottom: daekket + 14, scrollPaddingBottom: daekket + 14 } : {}), borderRadius: '16px 16px 0 0', boxShadow: '0 -10px 30px rgba(0,0,0,.2)' }
          : { marginTop: 26, borderRadius: 12 }) }}>
      <div style={{ display: 'flex', alignItems: 'baseline', justifyContent: 'space-between', gap: 10 }}>
        <h2 style={{ margin: 0, fontFamily: T.serif, fontSize: 20, fontWeight: 600 }}>{titel}</h2>
        <button type="button" aria-label="Luk" onClick={onLuk} style={KNAP}>Luk</button>
      </div>
      {children}
    </div>
  );
}
