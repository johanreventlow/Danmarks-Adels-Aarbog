import { useId, useRef, type CSSProperties, type ReactNode, type RefObject } from 'react';
import { createPortal } from 'react-dom';
import { T } from '../../theme';
import { useModalFokus } from '../useModalFokus';

export const dialogFelt: CSSProperties = {
  width: '100%', fontSize: 14, color: T.ink, background: '#fff',
  border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px',
};

export const dialogLabel: CSSProperties = {
  display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, margin: '10px 0 4px',
};

export function Dialog({ titel, onLuk, bred, dryRunTekst, startFokus, oeverst, beskrevetAf, children }: {
  titel: string;
  onLuk: () => void;
  bred?: boolean;
  dryRunTekst?: string;
  /** Element, der får fokus ved åbning (ellers første fokuserbare). */
  startFokus?: RefObject<HTMLElement | null>;
  /** Vises i en portal over alle andre overlays (bekræftelse, ugemt-dialog, fejldialog). */
  oeverst?: boolean;
  /** id'er (mellemrumsadskilt) på de elementer, der beskriver dialogen (aria-describedby). */
  beskrevetAf?: string;
  children: ReactNode;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const titelId = useId();
  useModalFokus(ref, { onEscape: onLuk, startFokus });
  const indhold = (
    <div onClick={(e) => {
        // React-hændelser bobler gennem portalen til overlayet under, hvis onClose.
        if (oeverst) e.stopPropagation();
        if (e.target === e.currentTarget) onLuk();
      }}
      style={{ position: 'fixed', inset: 0, background: 'rgba(34,27,22,.55)', display: 'flex',
        alignItems: 'center', justifyContent: 'center', zIndex: oeverst ? 200 : 97, padding: 24 }}>
      <div ref={ref} role="dialog" aria-modal="true" aria-labelledby={titelId} aria-describedby={beskrevetAf}
        style={{ width: bred ? 720 : 440, maxWidth: '100%', maxHeight: '86vh', overflowY: 'auto',
          background: T.surfaceRaised, borderRadius: 16, border: `1px solid ${T.line}`,
          boxShadow: '0 24px 60px rgba(0,0,0,.3)', padding: '18px 22px' }}>
        <h2 id={titelId} style={{ margin: 0, fontFamily: T.serif, fontSize: 21, fontWeight: 600 }}>{titel}</h2>
        {children}
        {dryRunTekst ? (
          <div role="status" style={{ fontSize: 13, marginTop: 12 }}>
            <strong>Øvetilstand · dette ville blive sendt</strong>
            <pre style={{ whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{dryRunTekst}</pre>
          </div>
        ) : null}
      </div>
    </div>
  );
  return oeverst ? createPortal(indhold, document.body) : indhold;
}
