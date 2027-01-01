import type { ReactNode } from 'react';
import { PanelGraense } from '../components/PanelGraense';
import type { useFortryd } from '../components/useFortryd';
import { T } from '../theme';
import { KraeverStilling } from './KraeverStilling';
import { SenesteAendringer, type AarFor } from './SenesteAendringer';

const Del = ({ titel, children }: { titel: string; children: ReactNode }) => (
  <section aria-label={titel} style={{ flex: '1 1 380px', minWidth: 0 }}>
    <h2 style={{ margin: '0 0 8px', fontFamily: T.serif, fontSize: 20, fontWeight: 600 }}>{titel}</h2>
    <PanelGraense navn={titel}>{children}</PanelGraense>
  </section>
);

/** Redaktionens forside (#552, etape 3). revision tæller op efter hver skrivning og fortrydelse. */
export function Overblik({ revision, aarFor, fortryd }: { revision: number; aarFor: AarFor; fortryd: ReturnType<typeof useFortryd>['fortryd'] }) {
  return (
    <div style={{ padding: '22px 26px 40px', maxWidth: 1180 }}>
      <h1 style={{ margin: '0 0 18px', fontFamily: T.serif, fontSize: 26, fontWeight: 600 }}>Overblik</h1>
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: '32px 48px', alignItems: 'flex-start' }}>
        <Del titel="Kræver din stilling"><KraeverStilling revision={revision} /></Del>
        <Del titel="Seneste ændringer"><SenesteAendringer revision={revision} aarFor={aarFor} fortryd={fortryd} /></Del>
      </div>
    </div>
  );
}
