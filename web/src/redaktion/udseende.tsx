// Fælles småting for den samlede side: mærker, tekster og sektioner.
import type { CSSProperties, ReactNode } from 'react';
import { PanelGraense } from '../components/PanelGraense';
import { T } from '../theme';

export const NOTE: CSSProperties = { fontFamily: T.sans, fontSize: 12.5, lineHeight: 1.4, color: T.inkMuted };
export const LINK: CSSProperties = { display: 'inline-block', marginTop: 6, fontSize: 12.5, fontWeight: 600, color: T.bordeaux };
/** En knap midt i en sætning. */
export const LINKKNAP: CSSProperties = { ...LINK, border: 0, background: 'none', padding: 0, fontFamily: 'inherit', cursor: 'pointer' };
export const LISTE: CSSProperties = { listStyle: 'none', margin: 0, padding: 0 };
export const RAEKKE: CSSProperties = { display: 'flex', flexWrap: 'wrap', gap: '4px 12px', padding: '8px 0', borderBottom: `1px solid ${T.line}` };
export const KNAP: CSSProperties = { border: `1px solid ${T.bordeaux}`, borderRadius: 7, background: 'transparent', color: T.bordeaux, fontFamily: 'inherit', fontSize: 13, fontWeight: 600, padding: '4px 11px', cursor: 'pointer' };

export function Maerke({ children, staerk = false }: { children: ReactNode; staerk?: boolean }) {
  return (
    <span style={{ fontFamily: T.sans, fontSize: 11.5, fontWeight: 600, lineHeight: 1.3, borderRadius: 5, padding: '2px 7px', whiteSpace: 'nowrap',
      color: staerk ? T.bordeaux : T.inkMuted, background: staerk ? T.bordeauxTint : T.surfaceSunken }}>{children}</span>
  );
}

// `anker`: overskriften er målet for »Se historik« og får fokus.
export function Sektion({ titel, anker = false, children }: { titel: string; anker?: boolean; children: ReactNode }) {
  return (
    <section aria-label={titel} style={{ marginTop: 26 }}>
      <h2 {...(anker ? { id: 'historik' } : {})} tabIndex={-1} style={{ margin: '0 0 8px', fontFamily: T.mono, fontSize: 11, fontWeight: 600, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk }}>{titel}</h2>
      <PanelGraense navn={titel}>{children}</PanelGraense>
    </section>
  );
}
