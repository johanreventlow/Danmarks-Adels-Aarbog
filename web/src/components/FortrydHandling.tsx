// »Fortryd« på én gemt ændring (#552): knappen, valget ved en konflikt, eller hvorfor den ikke kan fortrydes. Fælles for
// postens historik og »Seneste ændringer«.
import type { CSSProperties } from 'react';
import { fortrydValg, type HistorikSaet } from '@daa/core';
import { T } from '../theme';
import { oversaetFejl } from '../data/redaktionWrite';

export const linkKnap: CSSProperties = { fontSize: 12, fontWeight: 600, cursor: 'pointer', border: 0, background: 'transparent', padding: 0 };

export function FortrydHandling({ s, optaget, busy, konflikt, onFortryd, onAnnuller }: {
  s: HistorikSaet;
  optaget: boolean; // en anden fortrydelse er i gang
  busy: boolean; // netop denne er i gang
  konflikt: boolean;
  onFortryd: (force: boolean) => void;
  onAnnuller: () => void;
}) {
  const valg = fortrydValg(s);
  if (valg.slags === 'ingen') {
    return valg.tekst ? <div style={{ fontSize: 11, color: T.inkMuted, marginTop: 5 }}>{oversaetFejl(valg.tekst)}</div> : null;
  }
  if (konflikt) {
    return (
      <div style={{ marginTop: 7, padding: '8px 10px', background: T.surfaceSunken, border: '1px solid rgba(34,31,26,.15)', borderRadius: 8 }}>
        <div style={{ fontSize: 12.5, color: T.ink, marginBottom: 6 }}>
          Nyere ændring rører samme data — fortrydes der alligevel, overskrives den.
        </div>
        <button type="button" disabled={optaget} onClick={() => onFortryd(true)} style={{ ...linkKnap, color: T.bordeaux, marginRight: 14 }}>
          Fortryd alligevel
        </button>
        <button type="button" disabled={optaget} onClick={onAnnuller} style={{ ...linkKnap, color: T.inkMuted }}>
          Annullér
        </button>
      </div>
    );
  }
  return (
    <button type="button" disabled={optaget} onClick={() => onFortryd(false)}
      style={{ ...linkKnap, display: 'inline-block', marginTop: 5, color: T.bordeaux, cursor: optaget ? 'wait' : 'pointer', opacity: busy ? 0.5 : 1 }}>
      Fortryd
    </button>
  );
}
