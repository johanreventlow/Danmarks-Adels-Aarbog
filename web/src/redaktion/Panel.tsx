// Panelet, den samlede sides formularer står i (#552): ved siden af linjerne, og et ark nederst på smalle skærme.
import { useRef, type ReactNode } from 'react';
import { useModalFokus } from '../components/useModalFokus';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { KNAP } from './udseende';

export function Panel({ titel, onLuk, children }: { titel: string; onLuk: () => void; children: ReactNode }) {
  const smal = useSmalSkaerm('(max-width: 767px)');
  const ref = useRef<HTMLDivElement>(null);
  useModalFokus(ref, { onEscape: onLuk, ikkeModal: !smal });
  return (
    <div ref={ref} role="dialog" aria-label={titel} aria-modal={smal || undefined}
      style={{ background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, padding: '14px 18px', fontSize: 14,
        ...(smal ? { position: 'fixed', left: 0, right: 0, bottom: 0, zIndex: 90, maxHeight: '60vh', overflowY: 'auto', borderRadius: '16px 16px 0 0', boxShadow: '0 -10px 30px rgba(0,0,0,.2)' }
          : { marginTop: 26, borderRadius: 12 }) }}>
      <div style={{ display: 'flex', alignItems: 'baseline', justifyContent: 'space-between', gap: 10 }}>
        <h2 style={{ margin: 0, fontFamily: T.serif, fontSize: 20, fontWeight: 600 }}>{titel}</h2>
        <button type="button" aria-label="Luk" onClick={onLuk} style={KNAP}>Luk</button>
      </div>
      {children}
    </div>
  );
}
