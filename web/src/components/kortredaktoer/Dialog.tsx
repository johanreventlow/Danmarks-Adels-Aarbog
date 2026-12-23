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

/** Feltgruppe uden egen ramme: låser dialogens felter, mens den gemmer. */
export const dialogFeltgruppe: CSSProperties = { border: 0, padding: 0, margin: 0, minWidth: 0 };

/** Øvetilstandens svar: sætningen på dansk og det tekniske kald (RPC-navn, JSON) hver for sig. */
export type DryRunTekst = { saetning: string; teknisk: string };

/** RPC-navn og argumenter står aldrig i selve teksten, kun foldet sammen under »Teknisk«. */
export function TekniskFold({ tekst }: { tekst: string }) {
  if (!tekst.trim()) return null;
  return (
    <details style={{ marginTop: 6 }}>
      <summary style={{ fontSize: 12, color: T.inkMuted, cursor: 'pointer' }}>Teknisk</summary>
      <pre style={{ whiteSpace: 'pre-wrap', overflowWrap: 'anywhere', fontFamily: T.mono, fontSize: 11.5 }}>{tekst}</pre>
    </details>
  );
}

/** Listen kunne ikke hentes igen efter en ændring. »Hent igen« på siden ligger bag dialogen, så den gentages her. */
export function ForaeldetListe({ onHentIgen }: { onHentIgen?: () => void }) {
  if (!onHentIgen) return null;
  return (
    <div role="alert" style={{ fontSize: 13, color: T.danger, marginTop: 10 }}>
      Listen over steder kunne ikke hentes igen, så intet kan gemmes, før den er hentet.{' '}
      <button type="button" onClick={(e) => {
        // Knappen forsvinder, når listen er hentet; fokus skal blive i dialogen.
        e.currentTarget.closest<HTMLElement>('[role="dialog"]')?.focus();
        onHentIgen();
      }}>Hent igen</button>
    </div>
  );
}

export function Dialog({ titel, onLuk, bred, dryRunTekst, startFokus, oeverst, beskrevetAf, children }: {
  titel: string;
  onLuk: () => void;
  bred?: boolean;
  /** Øvetilstand: et almindeligt dansk udsagn om, hvad der ville ske, og det tekniske kald foldet sammen (#552). */
  dryRunTekst?: DryRunTekst | null;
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
      <div ref={ref} role="dialog" tabIndex={-1} aria-modal="true" aria-labelledby={titelId} aria-describedby={beskrevetAf}
        style={{ outline: 'none', width: bred ? 720 : 440, maxWidth: '100%', maxHeight: '86vh', overflowY: 'auto',
          background: T.surfaceRaised, borderRadius: 16, border: `1px solid ${T.line}`,
          boxShadow: '0 24px 60px rgba(0,0,0,.3)', padding: '18px 22px' }}>
        <h2 id={titelId} style={{ margin: 0, fontFamily: T.serif, fontSize: 21, fontWeight: 600 }}>{titel}</h2>
        {children}
        {dryRunTekst ? (
          <div role="status" style={{ fontSize: 13, marginTop: 12 }}>
            <strong>Øvetilstand · dette ville blive sendt</strong>
            <p style={{ margin: '6px 0 0' }}>{dryRunTekst.saetning}</p>
            <TekniskFold tekst={dryRunTekst.teknisk} />
          </div>
        ) : null}
      </div>
    </div>
  );
  return oeverst ? createPortal(indhold, document.body) : indhold;
}
